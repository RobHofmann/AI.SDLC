#requires -Version 7.4

BeforeAll { $script:ScriptFolder = $PSScriptRoot -replace '(?<=[\\/])tests(?=[\\/]skills[\\/][^\\/]+[\\/]scripts$)', '.apm' }

Describe 'Deny-AgentMerge' {
    BeforeAll {
        $script:ScriptUnderTest = Join-Path -Path $script:ScriptFolder -ChildPath 'Deny-AgentMerge.ps1'

        function Invoke-Hook {
            param([string]$Payload)
            $out = & $script:ScriptUnderTest -Payload $Payload *>&1 | Out-String
            return [pscustomobject]@{ Output = $out; ExitCode = $LASTEXITCODE }
        }

        function New-Payload {
            param([string]$Command, [string]$Tool = 'Bash', [switch]$Copilot)
            if ($Copilot) {
                return (@{ toolName = $Tool; toolArgs = (@{ command = $Command } | ConvertTo-Json -Compress) } | ConvertTo-Json -Compress)
            }
            return (@{ hook_event_name = 'PreToolUse'; tool_name = $Tool; tool_input = @{ command = $Command } } | ConvertTo-Json -Compress)
        }
    }

    Context 'the merge commands it asks about' {
        It 'asks before <Command>' -Tag '#192' -ForEach @(
            @{ Command = 'gh pr merge 42 --squash' }
            @{ Command = 'gh pr merge --auto --squash 42' }
            @{ Command = 'gh -R contoso/portal pr merge 42' }
            @{ Command = 'gh pr -R contoso/portal merge' }
            @{ Command = 'git push && gh pr merge' }
            @{ Command = 'gh.exe pr merge 42' }
            @{ Command = 'gh api -X PUT repos/contoso/portal/pulls/42/merge' }
            @{ Command = 'gh api repos/contoso/portal/pulls/42/merge --method PUT' }
            @{ Command = 'gh api graphql -f query="mutation { mergePullRequest(input: {pullRequestId: \"x\"}) { clientMutationId } }"' }
            @{ Command = 'gh api graphql -f query="mutation { enablePullRequestAutoMerge(input: {}) { clientMutationId } }"' }
        ) {
            $r = Invoke-Hook -Payload (New-Payload -Command $Command)

            $r.ExitCode | Should -Be 0
            $decision = $r.Output | ConvertFrom-Json
            $decision.permissionDecision | Should -Be 'ask'
            $decision.hookSpecificOutput.permissionDecision | Should -Be 'ask'
            $decision.hookSpecificOutput.permissionDecisionReason | Should -Be $decision.permissionDecisionReason
            $decision.permissionDecisionReason | Should -Match 'merge'
        }

        It 'asks before a merge through the PowerShell tool and in the Copilot payload shape' {
            $r = Invoke-Hook -Payload (New-Payload -Command 'gh pr merge 42' -Tool 'PowerShell' -Copilot)

            ($r.Output | ConvertFrom-Json).permissionDecision | Should -Be 'ask'
        }
    }

    Context 'the publish commands it asks about' {
        It 'asks before <Command>' -Tag '#192' -ForEach @(
            @{ Command = 'gh pr ready 42' }
            @{ Command = 'gh pr ready' }
            @{ Command = 'gh -R contoso/portal pr ready 42' }
            @{ Command = 'git status && gh pr ready 42' }
            @{ Command = 'gh pr ready 42 --undo=false' }
            @{ Command = 'gh pr ready 42 # --undo' }
            @{ Command = "gh pr ready 42`necho --undo" }
            @{ Command = 'gh pr ready 42 --undone' }
            @{ Command = 'gh pr ready 42 --undo --undo=false' }
            @{ Command = 'gh pr ready 42 --undo --undo=0' }
            @{ Command = 'gh pr ready 42 > --undo' }
            @{ Command = 'gh pr ready 42 $(echo) --undo' }
            @{ Command = 'gh pr ready 42 "x" --undo' }
            @{ Command = 'gh api graphql -f query="mutation { markPullRequestReadyForReview(input: {pullRequestId: \"x\"}) { clientMutationId } }"' }
        ) {
            $r = Invoke-Hook -Payload (New-Payload -Command $Command)

            $r.ExitCode | Should -Be 0
            $decision = $r.Output | ConvertFrom-Json
            $decision.permissionDecision | Should -Be 'ask'
            $decision.hookSpecificOutput.permissionDecision | Should -Be 'ask'
            $decision.hookSpecificOutput.permissionDecisionReason | Should -Be $decision.permissionDecisionReason
            $decision.permissionDecisionReason | Should -Match 'publishes a draft'
        }

        It 'asks before a publish through the PowerShell tool and in the Copilot payload shape' {
            $r = Invoke-Hook -Payload (New-Payload -Command 'gh pr ready 42' -Tool 'PowerShell' -Copilot)

            ($r.Output | ConvertFrom-Json).permissionDecision | Should -Be 'ask'
        }
    }

    Context 'the reason names the action' {
        It 'names <Action> for <Command>' -ForEach @(
            @{ Command = 'gh pr merge 42 --squash'; Action = 'merges a pull request, which cannot be undone' }
            @{ Command = 'gh api -X PUT repos/contoso/portal/pulls/42/merge'; Action = 'merges a pull request, which cannot be undone' }
            @{ Command = 'gh pr merge --auto --squash 42'; Action = 'merges it later when its checks pass' }
            @{ Command = 'gh pr merge "--auto" 42'; Action = 'merges it later when its checks pass' }
            @{ Command = 'gh pr merge --auto=true 42'; Action = 'merges it later when its checks pass' }
            @{ Command = 'gh pr merge 42 --disable-auto'; Action = 'turns off auto-merge of a pull request' }
            @{ Command = 'gh pr merge 42 --body "see --disable-auto"'; Action = 'merges a pull request, which cannot be undone' }
            @{ Command = 'gh pr merge 42 --disable-auto --auto'; Action = 'merges it later when its checks pass' }
            @{ Command = 'gh pr merge 42 --auto=1'; Action = 'merges it later when its checks pass' }
            @{ Command = 'gh pr merge 42 && gh pr view 42 --auto'; Action = 'merges a pull request, which cannot be undone' }
            @{ Command = 'gh api graphql -f query="mutation { enablePullRequestAutoMerge(input: {}) { clientMutationId } }"'; Action = 'merges it later when its checks pass' }
            @{ Command = 'gh pr ready 42'; Action = 'publishes a draft pull request' }
        ) {
            $r = Invoke-Hook -Payload (New-Payload -Command $Command)

            ($r.Output | ConvertFrom-Json).permissionDecisionReason | Should -Match ([regex]::Escape($Action))
        }

        It 'names both actions when one command publishes and merges' {
            $r = Invoke-Hook -Payload (New-Payload -Command 'gh pr ready 42 && gh pr merge 42 --squash')

            $reason = ($r.Output | ConvertFrom-Json).permissionDecisionReason
            $reason | Should -Match 'merges a pull request'
            $reason | Should -Match 'publishes a draft pull request'
        }

        It 'says a go in the chat does not count, and what the agent does when no prompt can show' {
            $r = Invoke-Hook -Payload (New-Payload -Command 'gh pr merge 42')

            $reason = ($r.Output | ConvertFrom-Json).permissionDecisionReason
            $reason | Should -Match 'A go in the chat does not count'
            $reason | Should -Match 'When no prompt can show, the command is refused'
        }
    }

    Context 'where no prompt can show, the tool refuses the ask' {
        # The tools turn an ask into a refusal in a -p run, in dontAsk and in a non-interactive Copilot CLI
        # run (evidence on #119). That holds only while the hook never returns allow and writes ask in the
        # shape each tool reads, so these tests pin the output, not the tool.
        It 'never returns allow, in the <Shape> shape' -ForEach @(
            @{ Shape = 'Claude Code'; Copilot = $false }
            @{ Shape = 'Copilot CLI'; Copilot = $true }
        ) {
            foreach ($command in 'gh pr merge 42', 'gh pr ready 42', 'gh pr merge --auto 42') {
                $r = Invoke-Hook -Payload (New-Payload -Command $command -Copilot:$Copilot)

                $r.Output | Should -Not -Match '"allow"'
                $decision = $r.Output | ConvertFrom-Json
                $decision.permissionDecision | Should -Be 'ask'
                $decision.hookSpecificOutput.hookEventName | Should -Be 'PreToolUse'
                $decision.hookSpecificOutput.permissionDecision | Should -Be 'ask'
            }
        }
    }

    Context 'the commands it allows' {
        It 'allows <Command>' -ForEach @(
            @{ Command = 'gh pr view 42' }
            @{ Command = 'gh pr create --title "Merge the two lists" --body "Fixes #42"' }
            @{ Command = 'gh pr checks 42' }
            @{ Command = 'git merge origin/main' }
            @{ Command = 'gh api repos/contoso/portal/pulls/42' }
            @{ Command = 'gh pr view 42 && git merge --ff-only' }
            @{ Command = 'echo merge' }
            @{ Command = 'gh pr ready 42 --undo' }
            @{ Command = 'gh pr ready --undo -R contoso/portal 42' }
            @{ Command = 'gh pr ready 42 --undo && gh pr view 42' }
            @{ Command = 'gh pr create --draft --title "Get the ready state" --body "Fixes #42"' }
            @{ Command = 'echo ready' }
        ) {
            $r = Invoke-Hook -Payload (New-Payload -Command $Command)

            $r.ExitCode | Should -Be 0
            $r.Output | Should -Not -Match 'permissionDecision'
        }
    }

    Context 'fail-open' {
        It 'allows a payload it cannot read' {
            $r = Invoke-Hook -Payload '{ not json merge'

            $r.ExitCode | Should -Be 0
            $r.Output | Should -Not -Match 'permissionDecision'
        }

        It 'allows an empty payload' {
            $r = Invoke-Hook -Payload ''

            $r.ExitCode | Should -Be 0
            $r.Output | Should -BeNullOrEmpty
        }

        It 'allows a payload with no command' {
            $r = Invoke-Hook -Payload '{ "tool_input": { "file_path": "merge.md" } }'

            $r.Output | Should -Not -Match 'permissionDecision'
        }
    }
}
