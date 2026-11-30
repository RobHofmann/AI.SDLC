#requires -Version 7.4

BeforeAll { $script:ScriptFolder = $PSScriptRoot -replace '(?<=[\\/])tests(?=[\\/]skills[\\/][^\\/]+[\\/]scripts$)', '.apm' }

Describe 'Invoke-GitReadSignal' {
    BeforeAll {
        $script:ScriptUnderTest = Join-Path -Path $script:ScriptFolder -ChildPath 'Invoke-GitReadSignal.ps1'

        function Invoke-Hook {
            param([string]$Payload)
            $out = & $script:ScriptUnderTest -Payload $Payload *>&1 | Out-String
            return [pscustomobject]@{ Output = $out.Trim(); ExitCode = $LASTEXITCODE }
        }

        function New-Payload {
            param([string]$Command, [string]$Tool = 'Bash', [switch]$Copilot)
            if ($Copilot) {
                return (@{ toolName = $Tool; toolArgs = (@{ command = $Command } | ConvertTo-Json -Compress) } | ConvertTo-Json -Compress)
            }
            return (@{ hook_event_name = 'PreToolUse'; tool_name = $Tool; tool_input = @{ command = $Command } } | ConvertTo-Json -Compress)
        }

        function Get-Signal {
            # The signal text, after a check that the output is a signal in both shapes and nothing more.
            param([object]$Result)
            $Result.ExitCode | Should -Be 0
            $Result.Output | Should -Not -BeNullOrEmpty
            $Result.Output | Should -Not -Match 'permissionDecision'
            $Result.Output | Should -Not -Match "`n"
            $json = $Result.Output | ConvertFrom-Json
            $json.hookSpecificOutput.hookEventName | Should -Be 'PreToolUse'
            $json.hookSpecificOutput.additionalContext | Should -Be $json.additionalContext
            return [string]$json.additionalContext
        }
    }

    Context 'a risky option gives one signal line (AC-1)' {
        It 'signals <Option> in <Command>' -Tag '#116' -ForEach @(
            @{ Command = 'git fetch --upload-pack=/tmp/x origin'; Option = '--upload-pack' }
            @{ Command = 'git fetch --upload-pack /tmp/x origin'; Option = '--upload-pack' }
            @{ Command = 'git fetch --upl=/tmp/x origin'; Option = '--upload-pack' }
            @{ Command = 'git log -1 --ext-diff'; Option = '--ext-diff' }
            @{ Command = 'git diff --ext'; Option = '--ext-diff' }
            @{ Command = 'git show HEAD --output=out.txt'; Option = '--output' }
            @{ Command = 'git diff --output out.txt'; Option = '--output' }
            @{ Command = 'git log --out=x'; Option = '--output' }
            @{ Command = 'git log "--output=a b"'; Option = '--output' }
            @{ Command = "git log '--ext-diff'"; Option = '--ext-diff' }
            @{ Command = 'git log --"output"=x'; Option = '--output' }
            @{ Command = 'git log --o"utput=x"'; Option = '--output' }
            @{ Command = 'git -C repo --no-pager diff --ext-diff'; Option = '--ext-diff' }
            @{ Command = 'git -c color.ui=never log --ext-diff'; Option = '--ext-diff' }
            @{ Command = 'git.exe show --ext-diff'; Option = '--ext-diff' }
            @{ Command = '"git" show --ext-diff'; Option = '--ext-diff' }
            @{ Command = 'cd repo && git log --ext-diff | head'; Option = '--ext-diff' }
            @{ Command = 'git -C "my repo" log --ext-diff'; Option = '--ext-diff' }
            @{ Command = 'if git diff --output=f; then echo y; fi'; Option = '--output' }
            @{ Command = 'time git log --ext-diff'; Option = '--ext-diff' }
            @{ Command = 'GIT_PAGER=cat git log --ext-diff'; Option = '--ext-diff' }
            @{ Command = 'timeout 30 git log --ext-diff'; Option = '--ext-diff' }
            @{ Command = 'nice -n 10 git log --ext-diff'; Option = '--ext-diff' }
            @{ Command = "git status # don't`ngit log --output=x"; Option = '--output' }
            @{ Command = "git commit -m don\'t; git log --output=x"; Option = '--output' }
            @{ Command = 'git log --ext-diff>out.txt'; Option = '--ext-diff' }
            @{ Command = 'echo $HOME; git log --ext-diff'; Option = '--ext-diff' }
        ) {
            $text = Get-Signal (Invoke-Hook -Payload (New-Payload -Command $Command))

            $text | Should -Match ([regex]::Escape($Option))
        }

        It 'signals in PowerShell, also with a Windows path and the call operator' -Tag '#116' -ForEach @(
            @{ Command = 'git diff --ext-diff -- core\a.ps1' }
            @{ Command = "& 'git' log --ext-diff" }
            @{ Command = '$x = 1; git log --ext-diff' }
            @{ Command = 'git log HEAD@{1} --ext-diff' }
        ) {
            $text = Get-Signal (Invoke-Hook -Payload (New-Payload -Command $Command -Tool 'PowerShell'))

            $text | Should -Match 'ext-diff'
        }

        It 'signals in the Copilot payload shape' -Tag '#116' {
            $text = Get-Signal (Invoke-Hook -Payload (New-Payload -Command 'git log --ext-diff' -Tool 'powershell' -Copilot))

            $text | Should -Match 'ext-diff'
        }

        It 'says what the option does' -Tag '#116' -ForEach @(
            @{ Command = 'git fetch --upload-pack=x origin'; Effect = 'runs' }
            @{ Command = 'git log --ext-diff'; Effect = 'runs' }
            @{ Command = 'git log --output=x'; Effect = 'writes' }
        ) {
            Get-Signal (Invoke-Hook -Payload (New-Payload -Command $Command)) | Should -Match $Effect
        }

        It 'names every risky option of one command in one line' -Tag '#116' {
            $text = Get-Signal (Invoke-Hook -Payload (New-Payload -Command 'git log --ext-diff --output=x; git fetch --upload-pack=y'))

            $text | Should -Match '--ext-diff'
            $text | Should -Match '--output'
            $text | Should -Match '--upload-pack'
        }
    }

    Context 'a git read command the hook cannot read (AC-2)' {
        It 'signals that it could not read <Command> in <Tool>' -Tag '#116' -ForEach @(
            @{ Command = 'git log --out\put=x'; Tool = 'Bash' }
            @{ Command = 'git log $OPT'; Tool = 'Bash' }
            @{ Command = 'git log "--output=x'; Tool = 'Bash' }
            @{ Command = 'git l\og --ext-diff'; Tool = 'Bash' }
            @{ Command = 'git log --out`put=x'; Tool = 'PowerShell' }
            @{ Command = 'git log $opt'; Tool = 'PowerShell' }
            @{ Command = 'echo "$(git log --ext-diff)"'; Tool = 'Bash' }
            @{ Command = 'x=`git diff --output=f`'; Tool = 'Bash' }
            @{ Command = 'echo (git log --ext-diff)'; Tool = 'PowerShell' }
            @{ Command = 'git log --{ext-diff,stat}'; Tool = 'Bash' }
            @{ Command = "git log ('--ext-diff')"; Tool = 'PowerShell' }
            @{ Command = "git log @('--ext-diff')"; Tool = 'PowerShell' }
            @{ Command = 'git log @a'; Tool = 'PowerShell' }
            @{ Command = "echo 'x; git log --output=y"; Tool = 'Bash' }
        ) {
            $text = Get-Signal (Invoke-Hook -Payload (New-Payload -Command $Command -Tool $Tool))

            $text | Should -Match 'could not read'
        }
    }

    Context 'no signal and no decision (AC-3 and AC-4)' {
        It 'stays silent on <Command>' -Tag '#116' -ForEach @(
            @{ Command = 'git log --oneline -5' }
            @{ Command = 'git diff --stat main...HEAD' }
            @{ Command = 'git show HEAD:README.md' }
            @{ Command = 'git fetch origin' }
            @{ Command = 'git diff --no-ext-diff' }
            @{ Command = 'git diff --output-indicator-new=+' }
            @{ Command = 'git log -- --output' }
            @{ Command = 'git log --grep=--ext-diff' }
            @{ Command = 'git status --short' }
            @{ Command = 'git commit -m "use --ext-diff in show"' }
            @{ Command = 'git push origin 116-x' }
            @{ Command = 'echo git log --ext-diff' }
            @{ Command = 'gh pr view 42' }
            @{ Command = 'ls -la' }
            @{ Command = 'mygit log --ext-diff' }
            @{ Command = 'git -C "My Repo" status' }
            @{ Command = 'git -c user.name="A B" commit -m x' }
            @{ Command = 'git log HEAD@{1} --oneline' }
            @{ Command = 'git log --oneline > out.txt' }
            @{ Command = 'git status # the --ext-diff option' }
        ) {
            $r = Invoke-Hook -Payload (New-Payload -Command $Command)

            $r.ExitCode | Should -Be 0
            $r.Output | Should -BeNullOrEmpty
        }

        It 'stays silent on a payload it cannot read: <Name>' -Tag '#116' -ForEach @(
            @{ Name = 'empty'; Payload = '' }
            @{ Name = 'not JSON'; Payload = 'git log --ext-diff {' }
            @{ Name = 'no command'; Payload = '{"tool_input":{"file_path":"git.md"}}' }
        ) {
            $r = Invoke-Hook -Payload $Payload

            $r.ExitCode | Should -Be 0
            $r.Output | Should -BeNullOrEmpty
        }
    }
}
