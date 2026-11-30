#requires -Version 7.4
BeforeAll { $script:ScriptFolder = $PSScriptRoot -replace '(?<=[\\/])tests(?=[\\/]skills[\\/][^\\/]+[\\/]scripts$)', '.apm' }

Describe 'Update-AiSdlc' {
    BeforeAll {
        $script:Source = Join-Path -Path $script:ScriptFolder -ChildPath 'Update-AiSdlc.ps1'

        function apm { }

        function New-ConsumerRepo {
            param([int]$GatesExit = 0, [string]$Ref = 'v1.0.0')
            $root = Join-Path ([System.IO.Path]::GetTempPath()) ('update-aisdlc-' + [guid]::NewGuid().ToString('n'))
            $hooks = Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts'
            $gates = Join-Path $root '.claude' 'skills' 'ai-sdlc-gates' 'scripts'
            New-Item -ItemType Directory -Path $hooks, $gates -Force | Out-Null
            git -C $root init --quiet
            git -C $root config user.email probe@example.invalid
            git -C $root config user.name probe
            Copy-Item -LiteralPath $script:Source, (Join-Path $script:ScriptFolder 'WindowsLongPaths.ps1'), (Join-Path $script:ScriptFolder 'AiSdlcSetup.ps1') -Destination $hooks
            Set-Content -LiteralPath (Join-Path $root 'apm.yml') -Value @"
name: consumer
dependencies:
  apm:
    - git: https://github.com/contoso/AI.SDLC
      path: core
      ref: $Ref
    - git: https://github.com/contoso/other-skills
      path: skills/review
      ref: v0.3.1
    - git: https://github.com/contoso/AI.SDLC
      path: packs/bicep
      ref: $Ref   # the templates
"@
            Set-Content -LiteralPath (Join-Path $root 'AGENTS.md') -Value '# AGENTS'
            Set-Content -LiteralPath (Join-Path $gates 'Sync-AgentsFile.ps1') -Value "Add-Content -LiteralPath '$root/AGENTS.md' -Value 'synced'; exit 0"
            Set-Content -LiteralPath (Join-Path $gates 'Invoke-LocalGates.ps1') -Value "exit $GatesExit"
            git -C $root add -A
            git -C $root commit --quiet -m init --no-verify
            return $root
        }

        function Invoke-Update {
            param([string]$Root, [hashtable]$Extra = @{})
            & (Join-Path $Root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts' 'Update-AiSdlc.ps1') -RepoRoot $Root @Extra *>&1 | Out-String
        }
    }

    BeforeEach {
        $global:UpdateAiSdlcTest = @{ ApmCalls = [System.Collections.Generic.List[string]]::new(); ApmExit = 0; AuditExit = 0 }
        Mock apm {
            $global:UpdateAiSdlcTest.ApmCalls.Add((($args -join ' ') -replace ' -o .*$', ''))
            if ($args[0] -eq 'audit' -and $global:UpdateAiSdlcTest.AuditReport) {
                Set-Content -LiteralPath $args[([array]::IndexOf($args, '-o') + 1)] -Value $global:UpdateAiSdlcTest.AuditReport
            }
            $global:LASTEXITCODE = if ($args[0] -eq 'audit') { $global:UpdateAiSdlcTest.AuditExit } else { $global:UpdateAiSdlcTest.ApmExit }
        }
        Mock Get-ItemProperty { [pscustomobject]@{ LongPathsEnabled = 1 } }
        Mock Start-Process { }
        Mock Set-ItemProperty { }
    }

    It 'switches long paths on before the install when they are off' -Skip:(-not $IsWindows) {
        $global:UpdateAiSdlcTest.LongPathReads = 0
        Mock Get-ItemProperty { $global:UpdateAiSdlcTest.LongPathReads++; [pscustomobject]@{ LongPathsEnabled = [int]($global:UpdateAiSdlcTest.LongPathReads -gt 1) } }
        $root = New-ConsumerRepo
        Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true } | Out-Null

        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $Verb -eq 'RunAs' }
        $global:UpdateAiSdlcTest.ApmCalls | Should -Be @('install', 'audit --ci --no-fail-fast --format json')
    }

    It 'stops before the install when long paths stay off' -Skip:(-not $IsWindows) {
        Mock Get-ItemProperty { [pscustomobject]@{ LongPathsEnabled = 0 } }
        Mock Start-Process { throw 'The operation was canceled by the user.' }
        $root = New-ConsumerRepo
        { & (Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts' 'Update-AiSdlc.ps1') -RepoRoot $root -Ref v1.2.0 *> $null } | Should -Throw '*long paths are off*'
        $global:UpdateAiSdlcTest.ApmCalls | Should -HaveCount 0
    }

    AfterAll {
        Remove-Variable -Name UpdateAiSdlcTest -Scope Global -ErrorAction SilentlyContinue
        Get-ChildItem ([System.IO.Path]::GetTempPath()) -Filter 'update-aisdlc-*' -Directory -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'sets the AI.SDLC refs in apm.yml to the new tag, installs, syncs AGENTS.md and stages the result' {
        $root = New-ConsumerRepo
        $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0' }

        $LASTEXITCODE | Should -Be 0 -Because $out
        $global:UpdateAiSdlcTest.ApmCalls | Should -Be @('install', 'audit --ci --no-fail-fast --format json')
        $refs = @(Select-String -LiteralPath (Join-Path $root 'apm.yml') -Pattern '^\s+ref:\s*(\S+)' | ForEach-Object { $_.Matches[0].Groups[1].Value })
        $refs | Should -Be @('v1.2.0', 'v0.3.1', 'v1.2.0')
        Get-Content (Join-Path $root 'AGENTS.md') -Raw | Should -Match 'synced'
        $staged = @(git -C $root diff --cached --name-only)
        $staged | Should -Contain 'apm.yml'
        $staged | Should -Contain 'AGENTS.md'
    }

    It 'leaves .mcp.json with the placeholders when AISDLC_SONAR_MCP_TOKEN and AISDLC_SONAR_ORG are set, and brings the variables back' -Tag '84' {
        $saved = @{ Mcp = $env:AISDLC_SONAR_MCP_TOKEN; Org = $env:AISDLC_SONAR_ORG; Sonar = $env:SONAR_TOKEN }
        try {
            $env:AISDLC_SONAR_MCP_TOKEN = 'fake-sonar-token-84'
            $env:AISDLC_SONAR_ORG = 'fake-org-84'
            $env:SONAR_TOKEN = 'fake-sonar-token-84'
            $root = New-ConsumerRepo
            $global:UpdateAiSdlcTest.McpRoot = $root
            # Like apm: a variable that is set goes into the file as its value, a variable that is not set stays a placeholder.
            Mock apm {
                $global:UpdateAiSdlcTest.ApmCalls.Add(($args -join ' '))
                if ($args[0] -eq 'install') {
                    $token = if ($env:AISDLC_SONAR_MCP_TOKEN) { $env:AISDLC_SONAR_MCP_TOKEN } else { '${AISDLC_SONAR_MCP_TOKEN}' }
                    $org = if ($env:AISDLC_SONAR_ORG) { $env:AISDLC_SONAR_ORG } else { '${AISDLC_SONAR_ORG}' }
                    Set-Content -LiteralPath (Join-Path $global:UpdateAiSdlcTest.McpRoot '.mcp.json') -Value "{ `"mcpServers`": { `"sonarqube`": { `"headers`": { `"Authorization`": `"Bearer $token`", `"SONARQUBE_ORG`": `"$org`" } } } }"
                }
                $global:LASTEXITCODE = 0
            }

            $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true }

            $mcp = Get-Content -LiteralPath (Join-Path $root '.mcp.json') -Raw
            $mcp | Should -Match ([regex]::Escape('Bearer ${AISDLC_SONAR_MCP_TOKEN}')) -Because $out
            $mcp | Should -Match ([regex]::Escape('${AISDLC_SONAR_ORG}'))
            $mcp | Should -Not -Match 'fake-sonar-token-84'
            $mcp | Should -Not -Match 'fake-org-84'
            $env:AISDLC_SONAR_MCP_TOKEN | Should -Be 'fake-sonar-token-84'
            $env:AISDLC_SONAR_ORG | Should -Be 'fake-org-84'
            $env:SONAR_TOKEN | Should -Be 'fake-sonar-token-84'
            $out | Should -Not -Match 'fake-sonar-token-84'
        }
        finally {
            $env:AISDLC_SONAR_MCP_TOKEN = $saved.Mcp
            $env:AISDLC_SONAR_ORG = $saved.Org
            $env:SONAR_TOKEN = $saved.Sonar
        }
    }

    Context 'the MCP file and the docs index of the new version' {
        BeforeAll {
            function Set-McpOnInstall {
                param([string]$Root)
                $global:UpdateAiSdlcTest.McpRoot = $Root
                Mock apm {
                    $global:UpdateAiSdlcTest.ApmCalls.Add(($args -join ' '))
                    if ($args[0] -eq 'install') {
                        Set-Content -LiteralPath (Join-Path $global:UpdateAiSdlcTest.McpRoot '.mcp.json') -Value '{ "mcpServers": { "new-server": { "url": "https://example.invalid/mcp" } } }'
                    }
                    $global:LASTEXITCODE = 0
                }
            }

            function Set-TokenCheck {
                param([string]$Root, [int]$Exit)
                $folder = Join-Path $Root '.claude' 'skills' 'sonarcloud-mcp' 'scripts'
                New-Item -ItemType Directory -Path $folder -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $folder 'Check-McpToken.ps1') -Value "param([string]`$RepoRoot) exit $Exit"
            }

            function Set-DocsIndexer {
                param([string]$Root, [int]$Exit = 0)
                $gates = Join-Path $Root '.claude' 'skills' 'ai-sdlc-gates' 'scripts'
                Copy-Item -LiteralPath (Join-Path $script:ScriptFolder '..' '..' 'ai-sdlc-gates' 'scripts' 'AiSdlcConfig.psm1') -Destination $gates
                Set-Content -LiteralPath (Join-Path $Root 'aisdlc.json') -Value '{ "paths": { "docsRoots": ["docs", "docs-functional"] } }'
                $write = if ($Exit -eq 0) { "New-Item -ItemType Directory -Path '$Root/docs' -Force | Out-Null; Set-Content -LiteralPath '$Root/docs/index.md' -Value '# Index (rebuilt)'; " } else { '' }
                Set-Content -LiteralPath (Join-Path $gates 'Build-DocsIndex.ps1') -Value "param([string]`$RepoRoot) $write exit $Exit"
            }
        }

        It 'stages a new .mcp.json only after the token check, and a tracked one without it' -Tag '85' {
            $root = New-ConsumerRepo
            Set-McpOnInstall -Root $root

            $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true }

            $LASTEXITCODE | Should -Be 0 -Because $out
            @(git -C $root diff --cached --name-only) | Should -Not -Contain '.mcp.json'
            $out | Should -Match 'not staged'
        }

        It 'stages .mcp.json after an update that adds an MCP server' -Tag '85' {
            $root = New-ConsumerRepo
            Set-Content -LiteralPath (Join-Path $root '.mcp.json') -Value '{ "mcpServers": {} }'
            git -C $root add .mcp.json
            git -C $root commit --quiet -m mcp --no-verify
            Set-McpOnInstall -Root $root

            $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true }

            $LASTEXITCODE | Should -Be 0 -Because $out
            @(git -C $root diff --cached --name-only) | Should -Contain '.mcp.json'
        }

        It 'runs the token check of the sonarcloud pack before it stages .mcp.json' -Tag '85' {
            $root = New-ConsumerRepo
            Set-McpOnInstall -Root $root
            Set-TokenCheck -Root $root -Exit 0

            $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true }

            $LASTEXITCODE | Should -Be 0 -Because $out
            @(git -C $root diff --cached --name-only) | Should -Contain '.mcp.json'
        }

        It 'stops, and stages neither .mcp.json nor the docs index, when .mcp.json holds a written-out token' -Tag '85' {
            $root = New-ConsumerRepo
            Set-McpOnInstall -Root $root
            Set-TokenCheck -Root $root -Exit 1
            Set-DocsIndexer -Root $root

            { & (Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts' 'Update-AiSdlc.ps1') -RepoRoot $root -Ref v1.2.0 -NoGates *> $null } | Should -Throw '*Check-McpToken.ps1 -Fix*'

            $staged = @(git -C $root diff --cached --name-only)
            $staged | Should -Not -Contain '.mcp.json'
            $staged | Should -Not -Contain 'docs/index.md'
        }

        It 'leaves a .mcp.json that git ignores out of the commit' -Tag '85' {
            $root = New-ConsumerRepo
            Set-Content -LiteralPath (Join-Path $root '.gitignore') -Value '.mcp.json'
            Set-McpOnInstall -Root $root

            $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true }

            $LASTEXITCODE | Should -Be 0 -Because $out
            @(git -C $root diff --cached --name-only) | Should -Not -Contain '.mcp.json'
        }

        It 'rebuilds the index of each doc layer with the new version and stages it' -Tag '85' {
            $root = New-ConsumerRepo
            Set-DocsIndexer -Root $root

            $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true }

            $LASTEXITCODE | Should -Be 0 -Because $out
            Get-Content -LiteralPath (Join-Path $root 'docs' 'index.md') -Raw | Should -Match 'rebuilt'
            @(git -C $root diff --cached --name-only) | Should -Contain 'docs/index.md'
        }

        It 'updates a repository with no doc layer without an error' -Tag '85' {
            $root = New-ConsumerRepo
            Set-DocsIndexer -Root $root -Exit 2

            $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true }

            $LASTEXITCODE | Should -Be 0 -Because $out
            @(git -C $root diff --cached --name-only) | Should -Not -Contain 'docs/index.md'
        }
    }

    It 'writes the allow rules of the installed packages and stages .claude/settings.json' {
        $root = New-ConsumerRepo
        $gates = Join-Path $root '.claude' 'skills' 'ai-sdlc-gates' 'scripts'
        Set-Content -LiteralPath (Join-Path $gates 'Sync-AllowRules.ps1') -Value "Set-Content -LiteralPath '$root/.claude/settings.json' -Value '{ ""permissions"": { ""allow"": [ ""Bash(git status *)"" ] } }'; exit 0"
        $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0' }

        $LASTEXITCODE | Should -Be 0 -Because $out
        Get-Content (Join-Path $root '.claude' 'settings.json') -Raw | Should -Match 'git status'
        @(git -C $root diff --cached --name-only) | Should -Contain '.claude/settings.json'
    }

    It 'keeps the ref of a dependency from another source, and the comment after a moved ref' {
        $root = New-ConsumerRepo
        Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true } | Out-Null

        $text = Get-Content (Join-Path $root 'apm.yml') -Raw
        $text | Should -Match '(?s)other-skills\s+path: skills/review\s+ref: v0\.3\.1'
        $text | Should -Match 'ref: v1\.2\.0   # the templates'
    }

    It 'takes the AI.SDLC source from the dependency with path: core, wherever it is in the list' {
        $root = New-ConsumerRepo
        Set-Content -LiteralPath (Join-Path $root 'apm.yml') -Value @"
name: consumer
dependencies:
  apm:
    - git: https://github.com/contoso/other-skills
      path: skills/review
      ref: v0.3.1
    - git: https://github.com/contoso/AI.SDLC
      path: core
      ref: v1.0.0
"@
        Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true } | Out-Null

        $refs = @(Select-String -LiteralPath (Join-Path $root 'apm.yml') -Pattern '^\s+ref:\s*(\S+)' | ForEach-Object { $_.Matches[0].Groups[1].Value })
        $refs | Should -Be @('v0.3.1', 'v1.2.0')
    }

    It 'stops and changes nothing when no dependency has path: core' {
        $root = New-ConsumerRepo
        Set-Content -LiteralPath (Join-Path $root 'apm.yml') -Value "dependencies:`n  apm:`n    - git: https://github.com/contoso/other-skills`n      path: skills/review`n      ref: v0.3.1"

        { & (Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts' 'Update-AiSdlc.ps1') -RepoRoot $root -Ref v1.2.0 *> $null } | Should -Throw '*path: core*'
        Get-Content (Join-Path $root 'apm.yml') -Raw | Should -Match 'ref: v0\.3\.1'
        $global:UpdateAiSdlcTest.ApmCalls | Should -HaveCount 0
    }

    It 'fails and stages nothing when apm audit --ci finds drift after the install' {
        $global:UpdateAiSdlcTest.AuditExit = 1
        $root = New-ConsumerRepo

        { & (Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts' 'Update-AiSdlc.ps1') -RepoRoot $root -Ref v1.2.0 *> $null } | Should -Throw '*apm audit --ci failed*'
        $global:UpdateAiSdlcTest.ApmCalls | Should -Be @('install', 'audit --ci --no-fail-fast --format json')
        @(git -C $root diff --cached --name-only) | Should -HaveCount 0
    }

    Context 'apm audit findings under .claude/worktrees (#113)' {
        BeforeAll {
            function Get-AuditReport {
                param([string]$Check = 'content-integrity', [string[]]$Details)
                @{ passed = $false; checks = @(@{ name = $Check; passed = $false; message = 'failed'; details = $Details }); summary = @{ total = 1; passed = 0; failed = 1 } } | ConvertTo-Json -Depth 5
            }
        }

        It 'goes on with a warning that names the worktree when the only failed check is content-integrity in worktrees' {
            $global:UpdateAiSdlcTest.AuditExit = 1
            $global:UpdateAiSdlcTest.AuditReport = Get-AuditReport -Details @('unicode: .claude/worktrees/old-story/node_modules/pkg/README.md', 'unicode: .claude/worktrees/old-story/node_modules/pkg/b.md', 'unicode: .claude/worktrees/other/x.md')
            $root = New-ConsumerRepo

            $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true }

            $LASTEXITCODE | Should -Be 0 -Because $out
            $out | Should -Match 'so the update goes on: \.claude/worktrees/old-story, \.claude/worktrees/other\.'
            @(git -C $root diff --cached --name-only) | Should -Contain 'apm.yml'
        }

        It 'still stops when a content-integrity finding lies outside worktrees' {
            $global:UpdateAiSdlcTest.AuditExit = 1
            $global:UpdateAiSdlcTest.AuditReport = Get-AuditReport -Details @('unicode: .claude/worktrees/old/x.md', 'unicode: .claude/skills/a/SKILL.md')
            $root = New-ConsumerRepo

            { & (Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts' 'Update-AiSdlc.ps1') -RepoRoot $root -Ref v1.2.0 *> $null } | Should -Throw '*apm audit --ci failed*'
            @(git -C $root diff --cached --name-only) | Should -HaveCount 0
        }

        It 'still stops when another check failed, even with findings only in worktrees' {
            $global:UpdateAiSdlcTest.AuditExit = 1
            $global:UpdateAiSdlcTest.AuditReport = Get-AuditReport -Check 'deployed-files-present' -Details @('.claude/worktrees/old/x.md')
            $root = New-ConsumerRepo

            { & (Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts' 'Update-AiSdlc.ps1') -RepoRoot $root -Ref v1.2.0 *> $null } | Should -Throw '*apm audit --ci failed*'
            @(git -C $root diff --cached --name-only) | Should -HaveCount 0
        }
    }

    It 'does nothing when the repository is already on the tag' {
        $root = New-ConsumerRepo -Ref 'v1.2.0'
        $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0' }

        $out | Should -Match 'Already on v1\.2\.0'
        $global:UpdateAiSdlcTest.ApmCalls | Should -HaveCount 0
    }

    It 'stops before it changes a file when apm is not on the PATH, and names the fix' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'apm' }
        $root = New-ConsumerRepo
        $before = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' } |
            ForEach-Object { '{0} {1}' -f [IO.Path]::GetRelativePath($root, $_.FullName), (Get-FileHash -LiteralPath $_.FullName).Hash })

        { & (Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts' 'Update-AiSdlc.ps1') -RepoRoot $root -Ref v1.2.0 *> $null } |
            Should -Throw '*pwsh .claude/skills/ai-sdlc-gates/scripts/Install-Apm.ps1 -AddToPath*'
        $after = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' } |
            ForEach-Object { '{0} {1}' -f [IO.Path]::GetRelativePath($root, $_.FullName), (Get-FileHash -LiteralPath $_.FullName).Hash })
        $after | Should -Be $before
        @(git -C $root status --porcelain) | Should -HaveCount 0
        $global:UpdateAiSdlcTest.ApmCalls | Should -HaveCount 0
    }

    It 'fails with the likely causes when apm install fails' {
        $global:UpdateAiSdlcTest.ApmExit = 5
        $root = New-ConsumerRepo
        { & (Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts' 'Update-AiSdlc.ps1') -RepoRoot $root -Ref v1.2.0 *> $null } | Should -Throw '*apm install failed with exit code 5*long paths*'
    }

    It 'exits 1 and says so when a blocking gate fails on the new version' {
        $root = New-ConsumerRepo -GatesExit 1
        $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0' }

        $LASTEXITCODE | Should -Be 1
        $out | Should -Match 'blocking gate failed'
    }

    It 'skips the gates with -NoGates' {
        $root = New-ConsumerRepo -GatesExit 1
        Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true } | Out-Null
        $LASTEXITCODE | Should -Be 0
    }

    It 'lists the lines of the repository that still use a retired skill name, and changes none of them' {
        $root = New-ConsumerRepo
        Copy-Item -LiteralPath (Join-Path $script:ScriptFolder 'Find-RetiredSkillNames.ps1') -Destination (Join-Path $root '.claude' 'skills' 'ai-sdlc-hooks' 'scripts')
        Set-Content -LiteralPath (Join-Path $root '.claude' 'skills' 'ai-sdlc-gates' 'sync-manifest.json') -Value '{ "retired": { "old-skill": "new-skill" }, "packages": {} }'
        Set-Content -LiteralPath (Join-Path $root 'CLAUDE.md') -Value "Build every change with the ``old-skill`` skill."
        git -C $root add -A

        $out = Invoke-Update -Root $root -Extra @{ Ref = 'v1.2.0'; NoGates = $true }

        $LASTEXITCODE | Should -Be 0 -Because $out
        $out | Should -Match 'CLAUDE\.md:1  old-skill -> new-skill'
        Get-Content -LiteralPath (Join-Path $root 'CLAUDE.md') -Raw | Should -Match 'old-skill'
    }
}
