#requires -Version 7.4

Describe 'Check-PackageVersion' {
    BeforeAll {
        $script:Tool = Join-Path $PSScriptRoot 'Check-PackageVersion.ps1'
        Import-Module (Join-Path $PSScriptRoot '..' 'core' 'tests' 'skills' 'ai-sdlc-gates' 'scripts' 'DocToolTestHarness.psm1') -Force

        function New-Repo {
            param([string]$Changelog = "# Changelog`n`n## v2.0.0 - 2026-10-20`n`nThis release raises X, because it is a complete overhaul.`n`nStory: #1.`n`n## v1.5.0 - 2026-10-19`n", [hashtable]$Versions = @{ core = '"2.0.0"'; 'packs/github-issues' = '"2.0.0"' })
            $root = Join-Path ([System.IO.Path]::GetTempPath()) ('package-version-' + [guid]::NewGuid().ToString('n'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            if ($null -ne $Changelog) { Set-Content -LiteralPath (Join-Path $root 'CHANGELOG.md') -Value $Changelog }
            foreach ($package in $Versions.Keys) {
                $folder = Join-Path $root $package
                New-Item -ItemType Directory -Path $folder -Force | Out-Null
                $lines = @("name: ai-sdlc-$(Split-Path $package -Leaf)")
                if ($Versions[$package]) { $lines += "version: $($Versions[$package])" }
                $lines += 'description: A package.'
                Set-Content -LiteralPath (Join-Path $folder 'apm.yml') -Value $lines
            }
            return $root
        }

        function Set-Lock {
            param([string]$Root, [hashtable]$Locked)
            $lines = @("lockfile_version: '1'", 'apm_version: 0.31.0', 'dependencies:')
            foreach ($package in $Locked.Keys) {
                $lines += "- repo_url: _local/$(Split-Path $package -Leaf)"
                $lines += "  name: ai-sdlc-$(Split-Path $package -Leaf)"
                if ($Locked[$package]) { $lines += "  version: $($Locked[$package])" }
                $lines += '  deployed_file_hashes:'
                $lines += "    .claude/skills/$(Split-Path $package -Leaf)/SKILL.md: sha256:00"
                $lines += '  source: local'
                $lines += "  local_path: ./$package"
            }
            $lines += '- repo_url: example.org/other'
            $lines += '  version: 9.9.9'
            $lines += 'mcp_servers: []'
            Set-Content -LiteralPath (Join-Path $Root 'apm.lock.yaml') -Value $lines
            return $Root
        }

        function Invoke-Gate {
            param([string]$Root)
            $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments @('-RepoRoot', $Root)
            [pscustomobject]@{ Code = $run.ExitCode; Output = $run.Output }
        }
    }

    AfterAll {
        Get-ChildItem ([System.IO.Path]::GetTempPath()) -Filter 'package-version-*' -Directory -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'passes when every apm.yml names the version of the newest CHANGELOG heading' {
        $r = Invoke-Gate (New-Repo)
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match '2 package\(s\) at 2\.0\.0'
    }

    It 'reads a version without quotes too' {
        $r = Invoke-Gate (New-Repo -Versions @{ core = '2.0.0'; 'packs/github-issues' = "'2.0.0'" })
        $r.Code | Should -Be 0 -Because $r.Output
    }

    It 'fails on an apm.yml whose version differs, names it, and says how to fix it' {
        $r = Invoke-Gate (New-Repo -Versions @{ core = '"2.0.0"'; 'packs/github-issues' = '"1.5.0"' })
        $r.Code | Should -Be 1
        $r.Output | Should -Match 'packs/github-issues/apm\.yml: version 1\.5\.0'
        $r.Output | Should -Match '(?m)^FIX: '
        $r.Output | Should -Not -Match '  core/apm\.yml'
    }

    It 'fails on an apm.yml with no version' {
        $r = Invoke-Gate (New-Repo -Versions @{ core = '"2.0.0"'; 'packs/github-issues' = '' })
        $r.Code | Should -Be 1
        $r.Output | Should -Match 'packs/github-issues/apm\.yml: no version'
    }

    It 'takes the first heading as the newest, also for a release candidate' {
        $r = Invoke-Gate (New-Repo -Changelog "# Changelog`n`n## v3.0.0-rc.1 - 2026-11-01`n`nThis release raises X, because it is a complete overhaul.`n`n## v2.0.0 - 2026-10-20`n" -Versions @{ core = '"3.0.0-rc.1"' })
        $r.Code | Should -Be 0 -Because $r.Output
    }

    It 'fails when the newest entry does not say why its version moved, and says how to fix it' -Tag '#142' {
        $r = Invoke-Gate (New-Repo -Changelog "# Changelog`n`n## v2.0.0 - 2026-10-20`n`nStory: #1.`n`n## v1.5.0 - 2026-10-19`n")
        $r.Code | Should -Be 1
        $r.Output | Should -Match 'entry of v2\.0\.0 has no line such as'
        $r.Output | Should -Match '(?m)^FIX: Add one line'
    }

    It 'leaves the choice of the part to review, so any part passes' -Tag '#142' {
        $r = Invoke-Gate (New-Repo -Changelog "# Changelog`n`n## v2.0.0 - 2026-10-20`n`nThis release raises Y, because it adds a skill.`n`n## v1.5.0 - 2026-10-19`n")
        $r.Code | Should -Be 0 -Because $r.Output
    }

    It 'fails on a reason line without a reason' -Tag '#142' {
        $r = Invoke-Gate (New-Repo -Changelog "# Changelog`n`n## v2.0.0 - 2026-10-20`n`nThis release raises X.`n`n## v1.5.0 - 2026-10-19`n")
        $r.Code | Should -Be 1
    }

    It 'checks only the newest entry, so an older entry needs no reason line' -Tag '#142' {
        $r = Invoke-Gate (New-Repo -Changelog "# Changelog`n`n## v2.0.1 - 2026-10-21`n`nThis release raises Z, because it fixes a gate.`n`n## v2.0.0 - 2026-10-20`n`nStory: #1.`n" -Versions @{ core = '"2.0.1"' })
        $r.Code | Should -Be 0 -Because $r.Output
    }

    It 'ends the newest entry at the next heading, so a reason line in an older entry does not count' -Tag '#142' {
        $r = Invoke-Gate (New-Repo -Changelog "# Changelog`n`n## v2.0.0 - 2026-10-20`n`n## v1.5.0 - 2026-10-19`n`nThis release raises Y, because of a test.`n")
        $r.Code | Should -Be 1
        $r.Output | Should -Match 'entry of v2\.0\.0 has no line such as'
    }

    It 'needs the reason line when the entry has no heading after it, also when the heading is the last line' -Tag '#142' {
        (Invoke-Gate (New-Repo -Changelog "# Changelog`n`n## v2.0.0 - 2026-10-20`n`nThis release raises Z, because it is the first.`n")).Code | Should -Be 0
        (Invoke-Gate (New-Repo -Changelog "# Changelog`n`n## v2.0.0 - 2026-10-20")).Code | Should -Be 1
    }

    It 'needs no match between two release candidates of one version' -Tag '#142' {
        $r = Invoke-Gate (New-Repo -Changelog "# Changelog`n`n## v3.0.0-rc.2 - 2026-11-02`n`nThis release raises X, because it is a complete overhaul.`n`n## v3.0.0-rc.1 - 2026-11-01`n" -Versions @{ core = '"3.0.0-rc.2"' })
        $r.Code | Should -Be 0 -Because $r.Output
    }

    It 'passes when apm.lock.yaml records the version of each local apm.yml, and skips a remote package' {
        $r = Invoke-Gate (Set-Lock -Root (New-Repo) -Locked @{ core = '2.0.0'; 'packs/github-issues' = "'2.0.0'" })
        $r.Code | Should -Be 0 -Because $r.Output
    }

    It 'fails on a local package whose version in apm.lock.yaml is stale, and says to run apm install again' {
        $r = Invoke-Gate (Set-Lock -Root (New-Repo) -Locked @{ core = '2.0.0'; 'packs/github-issues' = '1.5.0' })
        $r.Code | Should -Be 1
        $r.Output | Should -Match 'apm\.lock\.yaml: \./packs/github-issues has version 1\.5\.0, packs/github-issues/apm\.yml says 2\.0\.0'
        $r.Output | Should -Not -Match '\./core has'
        $r.Output | Should -Match '(?m)^FIX: Run apm install again'
    }

    It 'skips the lock check with a clear line when there is no apm.lock.yaml' {
        $r = Invoke-Gate (New-Repo)
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match 'Lock check skipped: there is no apm\.lock\.yaml'
    }

    It 'says nothing about a skipped lock check when apm.lock.yaml is there' {
        $r = Invoke-Gate (Set-Lock -Root (New-Repo) -Locked @{ core = '2.0.0'; 'packs/github-issues' = '2.0.0' })
        $r.Output | Should -Not -Match 'Lock check skipped'
    }

    It 'fails on a local package with no version in apm.lock.yaml' {
        $r = Invoke-Gate (Set-Lock -Root (New-Repo) -Locked @{ core = ''; 'packs/github-issues' = '2.0.0' })
        $r.Code | Should -Be 1
        $r.Output | Should -Match '\./core has no version'
    }

    It 'cannot check without a version heading in CHANGELOG.md, and says how to fix it (exit 2)' -Tag '#46' {
        $r = Invoke-Gate (New-Repo -Changelog "# Changelog`n`nNothing yet.`n")
        $r.Code | Should -Be 2
        $r.Output | Should -Match '(?m)^FIX: \S'
    }

    Context 'release note fragments in changelog.d' -Tag '#190' {
        BeforeAll {
            function Add-Fragment {
                param([string]$Root, [string]$Name, [string]$Text)
                New-Item -ItemType Directory -Path (Join-Path $Root 'changelog.d') -Force | Out-Null
                Set-Content -LiteralPath ([IO.Path]::Combine($Root, 'changelog.d', $Name)) -Value $Text
            }

            function Add-Tag {
                param([string]$Root, [string[]]$Tags)
                & git -C $Root init --quiet
                if ($LASTEXITCODE -ne 0) { throw 'git could not start the test repository' }
                & git -C $Root -c user.name=t -c user.email=t@example.org commit --quiet --allow-empty -m 'Start for #1'
                if ($LASTEXITCODE -ne 0) { throw 'git could not commit in the test repository' }
                foreach ($tag in $Tags) {
                    & git -C $Root tag $tag
                    if ($LASTEXITCODE -ne 0) { throw "git could not tag $tag" }
                }
            }
        }

        It 'passes a fragment in the format, after the newest heading got its tag' {
            $root = New-Repo
            Add-Tag -Root $root -Tags 'v1.5.0', 'v2.0.0'
            Add-Fragment -Root $root -Name '42.md' -Text "Raises Z, because it fixes a gate.`n`n- A gate reads the right file (#42).`n"
            Add-Fragment -Root $root -Name 'README.md' -Text 'How to write a fragment.'

            $r = Invoke-Gate $root

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Output | Should -Match '1 release note fragment\(s\)'
        }

        It 'fails a fragment <Case>, and names the file' -ForEach @(
            @{ Case = 'with no reason line'; Name = '42.md'; Text = "- A gate reads the right file (#42).`n"; Expected = '42\.md: the first line is not' }
            @{ Case = 'with no list item'; Name = '42.md'; Text = "Raises Z, because it fixes a gate.`n`nA gate reads the right file.`n"; Expected = '42\.md: no list item' }
            @{ Case = 'that is not named after an issue'; Name = 'gate.md'; Text = "Raises Z, because it fixes a gate.`n`n- A note.`n"; Expected = 'gate\.md: the file name is not the issue number' }
            @{ Case = 'with a wrong consumer heading'; Name = '42.md'; Text = "Raises Y, because it adds a step.`n`n- A note.`n`nWhat a consumer does: run it.`n"; Expected = '42\.md:5  not the fixed heading' }
        ) {
            $root = New-Repo
            Add-Tag -Root $root -Tags 'v2.0.0'
            Add-Fragment -Root $root -Name $Name -Text $Text

            $r = Invoke-Gate $root

            $r.Code | Should -Be 1
            $r.Output | Should -Match $Expected
            $r.Output | Should -Match '(?m)^FIX: \S'
        }

        It 'fails a fragment that is left while the newest heading has no tag, because it would miss that release' {
            $root = New-Repo
            Add-Tag -Root $root -Tags 'v1.5.0'
            Add-Fragment -Root $root -Name '42.md' -Text "Raises Z, because it fixes a gate.`n`n- A note (#42).`n"

            $r = Invoke-Gate $root

            $r.Code | Should -Be 1
            $r.Output | Should -Match 'v2\.0\.0 has no tag yet, so they would miss that release: 42\.md'
            $r.Output | Should -Match 'Build-ReleaseEntry\.ps1'
        }

        It 'says it skipped the release check in a clone without tags' {
            $root = New-Repo
            Add-Fragment -Root $root -Name '42.md' -Text "Raises Z, because it fixes a gate.`n`n- A note (#42).`n"

            $r = Invoke-Gate $root

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Output | Should -Match 'Release check skipped'
        }
    }

    It 'passes on this repository' {
        $r = Invoke-Gate (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $r.Code | Should -Be 0 -Because $r.Output
    }
}
