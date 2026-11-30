#requires -Version 7.4

BeforeAll { $script:ScriptFolder = $PSScriptRoot -replace '(?<=[\\/])tests(?=[\\/]skills[\\/][^\\/]+[\\/]scripts$)', '.apm' }

Describe 'Invoke-PostEditCheck' {
    BeforeAll {
        Import-Module (Join-Path $script:ScriptFolder '..' '..' 'ai-sdlc-gates' 'scripts' 'AiSdlcConfig.psm1') -Force
        Import-Module (Join-Path $PSScriptRoot '..' '..' 'ai-sdlc-gates' 'scripts' 'DocToolTestHarness.psm1') -Force
        $script:ScriptUnderTest = Join-Path -Path $script:ScriptFolder -ChildPath 'Invoke-PostEditCheck.ps1'

        $script:FailingReadingLevel = Join-Path -Path $TestDrive -ChildPath 'reading-fail.ps1'
        Set-Content -Path $script:FailingReadingLevel -Value @'
param([string]$RepoRoot, [string]$Path)
Write-Output "$Path : 1 sentence over 25 words"
exit 1
'@

        $script:CleanReadingLevel = Join-Path -Path $TestDrive -ChildPath 'reading-clean.ps1'
        Set-Content -Path $script:CleanReadingLevel -Value @'
param([string]$RepoRoot, [string]$Path)
Write-Output 'Reading level OK'
exit 0
'@

        $script:CleanEmDash = Join-Path -Path $TestDrive -ChildPath 'emdash-clean.ps1'
        Set-Content -Path $script:CleanEmDash -Value @'
param([string]$RepoRoot, [string]$Path)
exit 0
'@

        $script:FailingEmDash = Join-Path -Path $TestDrive -ChildPath 'emdash-fail.ps1'
        Set-Content -Path $script:FailingEmDash -Value @'
param([string]$RepoRoot, [string]$Path)
Write-Output "${Path}:3  an em-dash line"
exit 1
'@

        $script:PackCheck = @'
param([string[]]$File, [string[]]$Relative, [string]$RepoRoot)
Add-Content -LiteralPath (Join-Path $RepoRoot 'pack-calls.log') -Value ($Relative -join ',')
if ($Relative -like '*Broken*') { Write-Output "pack check ran on $($Relative -join ', ')" }
'@

        function Invoke-Hook {
            param(
                [string]$Payload,
                [string]$RepoRoot = $script:Root,
                [string]$ReadingLevelScript = $script:CleanReadingLevel,
                [string]$EmDashScript = $script:CleanEmDash
            )
            $out = & $script:ScriptUnderTest -Payload $Payload -RepoRoot $RepoRoot -ReadingLevelScript $ReadingLevelScript -EmDashScript $EmDashScript *>&1 | Out-String
            return [pscustomobject]@{ Output = $out; ExitCode = $LASTEXITCODE }
        }

        function New-Payload {
            param([string]$FilePath, [string]$Tool = 'Edit')
            return (@{ hook_event_name = 'PostToolUse'; tool_name = $Tool; tool_input = @{ file_path = $FilePath } } | ConvertTo-Json -Compress)
        }
    }

    BeforeEach {
        $script:Root = Join-Path -Path $TestDrive -ChildPath ([System.Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $script:Root 'docs') -Force | Out-Null
        Set-AiSdlcTestConfig -Root $script:Root
        New-Item -ItemType Directory -Path (Join-Path $script:Root 'Demo/src/Proj/Sub') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:Root 'docs/page.md') -Value "# Page`nText.`n"
        Set-Content -LiteralPath (Join-Path $script:Root 'Demo/src/Proj/Proj.csproj') -Value '<Project />'
        Set-Content -LiteralPath (Join-Path $script:Root 'Demo/src/Proj/Sub/Thing.cs') -Value 'class Thing {}'
        Set-Content -LiteralPath (Join-Path $script:Root 'notes.txt') -Value 'plain'

        $pack = Join-Path $script:Root '.claude' 'skills' 'demo-pack'
        New-Item -ItemType Directory -Path (Join-Path $pack 'scripts') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $pack 'gates.json') -Value '{ "package": "dotnet", "gates": [], "postEdit": { "extensions": [".cs", ".razor"], "script": "scripts/Check-Edit.ps1" } }'
        Set-Content -LiteralPath (Join-Path $pack 'scripts' 'Check-Edit.ps1') -Value $script:PackCheck
    }

    Context 'payloads and files it leaves alone' {
        It 'stays silent on a payload that is not JSON' {
            $r = Invoke-Hook -Payload 'not json'
            $r.ExitCode | Should -Be 0
            $r.Output.Trim() | Should -BeNullOrEmpty
        }

        It 'stays silent on a file type it has no check for' {
            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Root 'notes.txt')) -ReadingLevelScript $script:FailingReadingLevel
            $r.Output.Trim() | Should -BeNullOrEmpty
        }

        It 'stays silent on a file outside the repository' {
            $outside = Join-Path $TestDrive 'outside.md'
            Set-Content -LiteralPath $outside -Value '# Outside'
            $r = Invoke-Hook -Payload (New-Payload -FilePath $outside) -ReadingLevelScript $script:FailingReadingLevel
            $r.Output.Trim() | Should -BeNullOrEmpty
        }

        It 'stays silent when the pack that claims the file type reports nothing' {
            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Root 'Demo/src/Proj/Sub/Thing.cs'))
            $r.Output.Trim() | Should -BeNullOrEmpty
        }

        It 'stays silent on a file type whose pack apm.yml does not list' {
            Set-AiSdlcTestPack -Root $script:Root -Packs blazor
            $broken = Join-Path $script:Root 'Demo/src/Proj/Sub/Broken.cs'
            Set-Content -LiteralPath $broken -Value 'class Broken {'

            $r = Invoke-Hook -Payload (New-Payload -FilePath $broken)

            $r.Output.Trim() | Should -BeNullOrEmpty
        }
    }

    Context 'a markdown edit' {
        It 'returns the reading-level findings as additionalContext when the gate fails' {
            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Root 'docs/page.md')) -ReadingLevelScript $script:FailingReadingLevel

            $r.ExitCode | Should -Be 0
            $json = $r.Output | ConvertFrom-Json
            $json.hookSpecificOutput.hookEventName | Should -Be 'PostToolUse'
            $json.hookSpecificOutput.additionalContext | Should -Match 'Reading level \(C11\) on docs/page.md'
            $json.hookSpecificOutput.additionalContext | Should -Match '1 sentence over 25 words'
        }

        It 'passes the edited file to the reading-level gate as a repository-relative path' {
            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Root 'docs/page.md')) -ReadingLevelScript $script:FailingReadingLevel
            ($r.Output | ConvertFrom-Json).hookSpecificOutput.additionalContext | Should -Match 'docs/page.md : 1 sentence'
        }

        It 'returns the em-dash findings when that gate fails' {
            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Root 'docs/page.md')) -EmDashScript $script:FailingEmDash
            ($r.Output | ConvertFrom-Json).hookSpecificOutput.additionalContext | Should -Match 'Em-dash \(C06\)'
        }

        It 'passes the edited file to the em-dash gate, so a finding elsewhere does not blame this file' {
            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Root 'docs/page.md')) -EmDashScript $script:FailingEmDash
            ($r.Output | ConvertFrom-Json).hookSpecificOutput.additionalContext | Should -Match 'docs/page.md:3  an em-dash line'
            ($r.Output | ConvertFrom-Json).hookSpecificOutput.additionalContext | Should -Not -Match 'the push will run'
        }

        It 'stays silent when both gates pass' {
            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Root 'docs/page.md'))
            $r.Output.Trim() | Should -BeNullOrEmpty
        }

        It 'accepts a relative path and the Write tool' {
            $r = Invoke-Hook -Payload (New-Payload -FilePath 'docs/page.md' -Tool 'Write') -ReadingLevelScript $script:FailingReadingLevel
            $r.Output | Should -Match 'additionalContext'
        }

        It 'reads the Copilot toolArgs shape too' {
            $payload = @{ tool_name = 'Edit'; toolArgs = (@{ path = 'docs/page.md' } | ConvertTo-Json -Compress) } | ConvertTo-Json -Compress
            $r = Invoke-Hook -Payload $payload -ReadingLevelScript $script:FailingReadingLevel
            $r.Output | Should -Match 'additionalContext'
        }

        It 'writes the feedback at the top level too, the only shape Copilot CLI reads after an edit' {
            $r = Invoke-Hook -Payload (New-Payload -FilePath 'docs/page.md') -ReadingLevelScript $script:FailingReadingLevel
            $json = $r.Output | ConvertFrom-Json

            $json.additionalContext | Should -Match 'Reading level \(C11\) on docs/page.md'
            $json.additionalContext | Should -Be $json.hookSpecificOutput.additionalContext
        }

        It 'checks the file of an apply_patch call, the way a GPT model edits in Copilot CLI' {
            $payload = @{ hook_event_name = 'PostToolUse'; tool_name = 'Edit'; tool_input = "*** Begin Patch`n*** Update File: docs/page.md`n@@`n-Text.`n+More text.`n*** End Patch`n" } | ConvertTo-Json -Compress
            $r = Invoke-Hook -Payload $payload -ReadingLevelScript $script:FailingReadingLevel

            ($r.Output | ConvertFrom-Json).additionalContext | Should -Match 'docs/page.md : 1 sentence'
        }
    }

    Context 'a file type an installed pack claims' {
        It 'runs the postEdit script of the pack and returns what it wrote as additionalContext' {
            $broken = Join-Path $script:Root 'Demo/src/Proj/Sub/Broken.cs'
            Set-Content -LiteralPath $broken -Value 'class Broken {'

            $r = Invoke-Hook -Payload (New-Payload -FilePath $broken)

            $r.ExitCode | Should -Be 0
            ($r.Output | ConvertFrom-Json).hookSpecificOutput.additionalContext | Should -Match 'pack check ran on Demo/src/Proj/Sub/Broken.cs'
        }

        It 'hands a Razor file to the same pack, because the pack names both extensions' {
            $razor = Join-Path $script:Root 'Demo/src/Proj/Sub/BrokenPage.razor'
            Set-Content -LiteralPath $razor -Value '<h1>Page'

            $r = Invoke-Hook -Payload (New-Payload -FilePath $razor)

            $r.Output | Should -Match 'pack check ran on'
        }

        It 'checks every file of a patch and returns one answer, skipping a file the patch deleted' {
            $broken = Join-Path $script:Root 'Demo/src/Proj/Sub/Broken.cs'
            Set-Content -LiteralPath $broken -Value 'class Broken {'
            $patch = @(
                '*** Begin Patch'
                '*** Update File: docs/page.md'
                '@@'
                '-Text.'
                '+More text.'
                '*** Update File: Demo/src/Proj/Sub/Broken.cs'
                '@@'
                '-class Broken {'
                '+class Broken { int x;'
                '*** Delete File: docs/gone.md'
                '*** End Patch'
            ) -join "`n"
            $payload = @{ hook_event_name = 'PostToolUse'; tool_name = 'Edit'; tool_input = $patch } | ConvertTo-Json -Compress

            $r = Invoke-Hook -Payload $payload -ReadingLevelScript $script:FailingReadingLevel

            @($r.Output.Trim() -split "`n") | Should -HaveCount 1
            $context = ($r.Output | ConvertFrom-Json).additionalContext
            $context | Should -Match 'Reading level \(C11\) on docs/page.md'
            $context | Should -Match 'pack check ran on Demo/src/Proj/Sub/Broken.cs'
            $context | Should -Not -Match 'gone\.md'
        }

        It 'runs the pack script once for all the files of a patch it claims' {
            $patch = @(
                '*** Begin Patch'
                '*** Update File: Demo/src/Proj/Sub/Broken.cs'
                '@@'
                '-x'
                '+y'
                '*** Update File: Demo/src/Proj/Sub/Other.cs'
                '@@'
                '-x'
                '+y'
                '*** Update File: Demo/src/Proj/Sub/Thing.cs'
                '@@'
                '-class Thing {}'
                '+class Thing { }'
                '*** End Patch'
            ) -join "`n"
            foreach ($name in 'Broken.cs', 'Other.cs') { Set-Content -LiteralPath (Join-Path $script:Root "Demo/src/Proj/Sub/$name") -Value 'x' }
            $payload = @{ hook_event_name = 'PostToolUse'; tool_name = 'Edit'; tool_input = $patch } | ConvertTo-Json -Compress

            $r = Invoke-Hook -Payload $payload

            @(Get-Content -LiteralPath (Join-Path $script:Root 'pack-calls.log')) | Should -HaveCount 1
            ($r.Output | ConvertFrom-Json).additionalContext | Should -Match 'pack check ran on Demo/src/Proj/Sub/Broken.cs, Demo/src/Proj/Sub/Other.cs, Demo/src/Proj/Sub/Thing.cs'
        }
    }

    Context 'an edit in a git worktree that lies inside the main checkout, while the hook runs from the main checkout' {
        BeforeEach {
            $script:Worktree = Join-Path $script:Root '.claude' 'worktrees' 'wt'
            New-Item -ItemType Directory -Path (Join-Path $script:Worktree 'docs') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $script:Worktree '.git') -Value "gitdir: $script:Root/.git/worktrees/wt"
            New-Item -ItemType Directory -Path (Join-Path $script:Root '.git' 'worktrees' 'wt') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $script:Root '.git' 'worktrees' 'wt' 'gitdir') -Value (Join-Path $script:Worktree '.git')
            Set-AiSdlcTestConfig -Root $script:Worktree
            Set-Content -LiteralPath (Join-Path $script:Worktree 'docs' 'page.md') -Value "# Page`n`nThe scrutiny is here.`n"
        }

        It 'runs its own gate on the worktree with the shared allow list of the worktree, never a gate script of the worktree' -Tag '50' {
            $gates = Join-Path $script:Worktree '.claude' 'skills' 'ai-sdlc-gates' 'scripts'
            New-Item -ItemType Directory -Path (Join-Path $gates 'data') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $gates 'data' 'reading-level-allowlist.txt') -Value 'scrutiny'
            Set-Content -LiteralPath (Join-Path $gates 'Check-DocReadingLevel.ps1') -Value 'Write-Output "planted gate ran"; exit 1'
            $recording = Join-Path $TestDrive 'reading-recording.ps1'
            Set-Content -LiteralPath $recording -Value @'
param([string]$RepoRoot, [string]$Path, [string]$SharedAllowListPath)
Write-Output "judged $Path in $RepoRoot with $SharedAllowListPath"
exit 1
'@

            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Worktree 'docs' 'page.md')) -ReadingLevelScript $recording

            $context = ($r.Output | ConvertFrom-Json).additionalContext
            $context | Should -Match 'Reading level \(C11\) on docs/page.md:'
            $context | Should -Match ([regex]::Escape("judged docs/page.md in $script:Worktree with $(Join-Path $gates 'data' 'reading-level-allowlist.txt')"))
            $context | Should -Not -Match 'planted gate ran'
        }

        It 'hands the gate the shared allow list path of the worktree even when the worktree has none, so the list of the main checkout never counts' -Tag '50' {
            $recording = Join-Path $TestDrive 'reading-recording.ps1'
            Set-Content -LiteralPath $recording -Value @'
param([string]$RepoRoot, [string]$Path, [string]$SharedAllowListPath)
Write-Output "shared list $SharedAllowListPath"
exit 1
'@

            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Worktree 'docs' 'page.md')) -ReadingLevelScript $recording

            $expected = Join-Path $script:Worktree '.claude' 'skills' 'ai-sdlc-gates' 'scripts' 'data' 'reading-level-allowlist.txt'
            ($r.Output | ConvertFrom-Json).additionalContext | Should -Match ([regex]::Escape("shared list $expected"))
        }

        It 'judges the page against the allow list of the worktree, not the one of the main checkout' -Tag '50' {
            Set-Content -LiteralPath (Join-Path $script:Worktree 'docs' '.reading-level-allowlist') -Value 'scrutiny'

            $out = & $script:ScriptUnderTest -Payload (New-Payload -FilePath (Join-Path $script:Worktree 'docs' 'page.md')) -RepoRoot $script:Root *>&1 | Out-String

            $out.Trim() | Should -BeNullOrEmpty
        }

        It 'still flags the word in the worktree when only the main checkout allows it' -Tag '50' {
            Set-Content -LiteralPath (Join-Path $script:Root 'docs' '.reading-level-allowlist') -Value 'scrutiny'

            $out = & $script:ScriptUnderTest -Payload (New-Payload -FilePath (Join-Path $script:Worktree 'docs' 'page.md')) -RepoRoot $script:Root *>&1 | Out-String

            ($out | ConvertFrom-Json).additionalContext | Should -Match 'docs/page.md:3  \[hard-word\]  scrutiny'
        }

        It 'hands a worktree file to its own pack script, with the worktree as the root, never a pack script of the worktree' -Tag '50' {
            $pack = Join-Path $script:Worktree '.claude' 'skills' 'demo-pack'
            New-Item -ItemType Directory -Path (Join-Path $pack 'scripts'), (Join-Path $script:Worktree 'src') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $pack 'gates.json') -Value '{ "package": "dotnet", "gates": [], "postEdit": { "extensions": [".cs"], "script": "scripts/Check-Edit.ps1" } }'
            Set-Content -LiteralPath (Join-Path $pack 'scripts' 'Check-Edit.ps1') -Value 'Write-Output "planted pack ran"'
            $broken = Join-Path $script:Worktree 'src' 'Broken.cs'
            Set-Content -LiteralPath $broken -Value 'class Broken {'

            $r = Invoke-Hook -Payload (New-Payload -FilePath $broken)

            $context = ($r.Output | ConvertFrom-Json).additionalContext
            $context | Should -Match 'pack check ran on src/Broken.cs$'
            $context | Should -Not -Match 'planted pack ran'
            Test-Path -LiteralPath (Join-Path $script:Worktree 'pack-calls.log') | Should -BeTrue
        }

        It 'judges a folder with a planted .git marker as part of the main checkout' -Tag '50' {
            Set-Content -LiteralPath (Join-Path $script:Worktree '.git') -Value "gitdir: $TestDrive/elsewhere/.git"

            $r = Invoke-Hook -Payload (New-Payload -FilePath (Join-Path $script:Worktree 'docs' 'page.md')) -ReadingLevelScript $script:FailingReadingLevel

            ($r.Output | ConvertFrom-Json).additionalContext | Should -Match 'Reading level \(C11\) on \.claude/worktrees/wt/docs/page.md'
        }
    }

    Context 'wiring' {
        It 'is registered in the hook entries of the package for Edit and Write' {
            $settings = Get-AiSdlcHookSettings -From $script:ScriptFolder
            $settings | Should -Not -BeNullOrEmpty
            $post = @($settings.hooks.PostToolUse)
            $entry = $post | Where-Object { $_.matcher -eq 'Edit|Write' }
            $entry | Should -Not -BeNullOrEmpty
            @($entry.hooks.command) | Should -Contain 'pwsh -NoProfile -Command "& (Join-Path ([Environment]::GetEnvironmentVariable(''CLAUDE_PROJECT_DIR'') ?? ''.'') ''.claude/skills/ai-sdlc-hooks/scripts/Invoke-PostEditCheck.ps1'')"'
        }

        It 'names only hook scripts that exist in an installed skill' {
            $settings = Get-AiSdlcHookSettings -From $script:ScriptFolder
            $commands = @($settings.hooks.PSObject.Properties.Value | ForEach-Object { $_ } | ForEach-Object { $_.hooks } | ForEach-Object { $_.command })
            $commands | Should -Not -BeNullOrEmpty
            $missing = foreach ($command in $commands) {
                foreach ($match in [regex]::Matches($command, '\.claude/skills/([^/\s]+)/(\S+\.ps1)')) {
                    $skill = Find-AiSdlcSkillFolder -Name $match.Groups[1].Value -From $script:ScriptFolder
                    if (-not $skill -or -not (Test-Path -LiteralPath (Join-Path $skill $match.Groups[2].Value))) { $match.Value }
                }
            }
            $missing | Should -BeNullOrEmpty
        }

        It 'starts every hook script from the folder in CLAUDE_PROJECT_DIR, so a cd in the session cannot break it' -Tag '51' {
            $settings = Get-AiSdlcHookSettings -From $script:ScriptFolder
            $commands = @($settings.hooks.PSObject.Properties.Value | ForEach-Object { $_ } | ForEach-Object { $_.hooks } | ForEach-Object { $_.command })
            $commands | Should -Not -BeNullOrEmpty
            $form = '^pwsh -NoProfile -Command "& \(Join-Path \(\[Environment\]::GetEnvironmentVariable\(''CLAUDE_PROJECT_DIR''\) \?\? ''\.''\) ''\.claude/skills/[^/'']+/scripts/[^/'']+\.ps1''\)"$'
            @($commands | Where-Object { $_ -notmatch $form }) | Should -BeNullOrEmpty -Because 'a relative path fails after a cd, and a $ sign is read by bash in Claude Code and by pwsh in Copilot CLI'
        }

        It 'hands the payload on stdin to the script, so the wired push check still stops a push to main from a subfolder' -Tag '51' {
            $settings = Get-AiSdlcHookSettings -From $script:ScriptFolder
            $wired = @($settings.hooks.PreToolUse | ForEach-Object { $_.hooks } | ForEach-Object { $_.command } | Where-Object { $_ -like '*Deny-IncompletePush.ps1*' })[0]
            $wired | Should -Not -BeNullOrEmpty
            $inner = [regex]::Match($wired, '^pwsh -NoProfile -Command "(.+)"$').Groups[1].Value
            $root = (git -C $script:ScriptFolder rev-parse --show-toplevel).Trim()
            if (-not (Test-Path -LiteralPath (Join-Path $root '.claude/skills/ai-sdlc-hooks/scripts/Deny-IncompletePush.ps1'))) { Set-ItResult -Skipped -Because 'this checkout has no installed push check to run'; return }
            $payload = @{ hook_event_name = 'PreToolUse'; tool_name = 'Bash'; cwd = $root; tool_input = @{ command = 'git push origin main' } } | ConvertTo-Json -Compress
            $previous = $env:CLAUDE_PROJECT_DIR
            Push-Location -LiteralPath (Join-Path $root '.claude' 'skills')
            try {
                $env:CLAUDE_PROJECT_DIR = $root
                $output = $payload | pwsh -NoProfile -Command $inner
            }
            finally {
                Pop-Location
                $env:CLAUDE_PROJECT_DIR = $previous
            }
            # A push to main asks, or is refused when a later check refuses it (ADR 0030); it never runs unasked.
            ($output -join '') | Should -Match '"permissionDecision":\s*"(?:ask|deny)"'
        }

        It 'finds the dotnet build step through the postEdit entry of dotnet-gates' {
            $dotnetGates = Find-AiSdlcSkillFolder -Name 'dotnet-gates' -From $script:ScriptFolder
            if (-not $dotnetGates) { Set-ItResult -Skipped -Because 'the dotnet pack is not installed here, so there is no dotnet-gates skill to read'; return }
            $gates = Get-Content -LiteralPath (Join-Path $dotnetGates 'gates.json') -Raw | ConvertFrom-Json
            @($gates.postEdit.extensions) | Should -Be @('.cs', '.razor')
            Test-Path -LiteralPath (Join-Path $dotnetGates $gates.postEdit.script) | Should -BeTrue
        }
    }
}
