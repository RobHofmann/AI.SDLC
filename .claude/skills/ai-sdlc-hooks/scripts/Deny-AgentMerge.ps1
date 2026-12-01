#Requires -Version 7
<#
.SYNOPSIS
    PreToolUse hook: ask the developer before a shell command that merges a pull request or publishes a
    draft, because the agent never does either on its own judgement.

.DESCRIPTION
    The agent opens the pull request with the gh login of the owner, so GitHub sees the owner as the
    author and the owner cannot approve it. The ruleset on the default branch asks for a pull request
    and green required checks, with zero required approvals. So a merge is the approval (checkpoint
    Bravo), and the agent merges only when the developer approves that one command in the permission
    prompt (clause C09, ADR 0030). This hook returns an ask for the commands that would merge:

      - gh pr merge, with any flags, also --auto;
      - gh api with a path that ends in /merge, such as repos/<owner>/<repo>/pulls/42/merge;
      - gh api graphql with the mergePullRequest or enablePullRequestAutoMerge mutation.

    The agent opens every pull request as a draft, and publishes it only with the same approval
    (ADR 0024). So it also asks before:

      - gh pr ready, with any flags, but not gh pr ready --undo, which turns a pull request back into a draft;
      - gh api graphql with the markPullRequestReadyForReview mutation.

    The reason names the action: a merge, an auto-merge that runs later, a publish, or both. The prompt
    shows it to the developer. Where no prompt can show, such as a run with -p, the dontAsk mode or a
    non-interactive Copilot CLI run, the tool refuses the ask itself, and the agent reads the same
    reason (evidence on #119). So the hook does not read the permission mode.

    Every other command is allowed, also gh pr view, gh pr create --draft and git merge.

    Wired from the PreToolUse hooks of the Bash and the PowerShell tool, which Claude Code and GitHub
    Copilot CLI both read. The payload arrives as JSON on stdin: tool_input in the Claude shape, or
    toolArgs in the Copilot shape, as HookPayload.psm1 reads them. Copilot ignores the if condition of
    the entry and starts the hook before every shell command, so the script tests the payload for the
    word merge or ready before it loads any module.

    Allowing is exit 0 with no output. Asking is exit 0 with an ask decision on stdout, in both shapes
    in one object: the top-level permissionDecision Copilot CLI reads, and the nested
    hookSpecificOutput Claude Code reads. Every failure path exits 0 and allows (fail-open), because a
    non-zero exit would block every shell command on a bug in this script.

.PARAMETER Payload
    The hook payload as JSON. Read from stdin when not supplied.

.EXAMPLE
    '{"tool_input":{"command":"gh pr merge 42 --squash"}}' | pwsh -NoProfile -File .claude/skills/ai-sdlc-hooks/scripts/Deny-AgentMerge.ps1
#>
[CmdletBinding()]
param(
    [string]$Payload
)

$ErrorActionPreference = 'Stop'

trap { exit 0 }

if (-not $PSBoundParameters.ContainsKey('Payload')) {
    $Payload = if ([Console]::IsInputRedirected) { [Console]::In.ReadToEnd() } else { '' }
}

if ([string]::IsNullOrEmpty($Payload) -or (
        $Payload.IndexOf('merge', [StringComparison]::OrdinalIgnoreCase) -lt 0 -and
        $Payload.IndexOf('ready', [StringComparison]::OrdinalIgnoreCase) -lt 0)) { exit 0 }

Import-Module (Join-Path $PSScriptRoot 'HookPayload.psm1') -Force

$hook = try { $Payload | ConvertFrom-Json -ErrorAction Stop } catch { $null }
$arguments = Get-HookToolArgument -Hook $hook
if ($null -eq $arguments -or $arguments -is [string] -or -not $arguments.PSObject.Properties['command']) { exit 0 }
$command = [string]$arguments.command

$gh = '(?:^|[\s;&|(])[''"]?gh(?:\.exe)?[''"]?'
$flag = '(?:-{1,2}[A-Za-z][\w-]*(?:=\S+|\s+[^\s;&|-]\S*)?\s+)*'
$patterns = @(
    "$gh\s+$flag" + 'pr\s+' + $flag + 'merge(?:\s|$|[;&|)])'
    "$gh\s+$flag" + 'api\s[^;&|]*?/merge(?:[\s''"?;&|)]|$)'
    "$gh\s+$flag" + 'api\s[^;&|]*?\b(?:mergePullRequest|enablePullRequestAutoMerge)\b'
)
$publishPatterns = @(
    "$gh\s+$flag" + 'pr\s+' + $flag + 'ready(?!(?:[ \t]+[\w/:.=-]+)*?[ \t]+--undo(?:=true)?(?:[ \t]+[\w/:.=-]+)*[ \t]*(?:$|[;&|]))(?:\s|$|[;&|)])'
    "$gh\s+$flag" + 'pr\s+' + $flag + 'ready[^;&|\r\n]*--undo=(?!true(?:[ \t]|$|[;&|]))'
    "$gh\s+$flag" + 'api\s[^;&|]*?\bmarkPullRequestReadyForReview\b'
)
$publishes = @($publishPatterns | Where-Object { [regex]::IsMatch($command, $_, 'IgnoreCase') }).Count -gt 0
# Each merge command is judged on its own part of the text, up to the next command, so an option of
# another command cannot change the action the reason names.
$mergeParts = @(foreach ($pattern in $patterns) {
        foreach ($match in [regex]::Matches($command, $pattern, 'IgnoreCase')) {
            ($command.Substring($match.Index) -split '[;&|\r\n]')[0]
        }
    })
if ($mergeParts.Count -eq 0 -and -not $publishes) { exit 0 }

$actions = @(
    foreach ($part in $mergeParts) {
        # The reason must never sound safer than the command, so the most dangerous reading wins. Auto-merge
        # is read with the quotes taken out, so "--auto" and '--auto' count, and gh also takes --auto=true,
        # =1 or =t. The harmless --disable-auto counts only as a plain word with no quote anywhere in the
        # part, so a quoted text such as a merge body cannot make a merge look like turning auto-merge off.
        $plain = $part -replace '[''"]', ''
        if ($plain -match '(?:^|\s)--auto(?:=(?:true|1|t))?(?:\s|$)|enablePullRequestAutoMerge') {
            'turns on auto-merge of a pull request, so GitHub merges it later when its checks pass, and a push to the branch after this click lands with no new click'
        }
        elseif ($part -notmatch '[''"]' -and $part -match '(?:^|\s)--disable-auto(?:=(?:true|1|t))?(?:\s|$)') {
            'turns off auto-merge of a pull request'
        }
        else { 'merges a pull request, which cannot be undone' }
    }
    if ($publishes) { 'publishes a draft pull request, so it is ready for review and can be merged' }
) | Select-Object -Unique
$reason = ('This command {0}. Approve it only if you, the developer, want the agent to do that now (clause C09, ' +
    'ADR 0030). A go in the chat does not count. When no prompt can show, the command is refused: tell the ' +
    'person the pull request is ready, give its link and the state of its checks, and stop.') -f ($actions -join ', and it ')

@{
    permissionDecision       = 'ask'
    permissionDecisionReason = $reason
    hookSpecificOutput       = @{
        hookEventName            = 'PreToolUse'
        permissionDecision       = 'ask'
        permissionDecisionReason = $reason
    }
} | ConvertTo-Json -Depth 5 -Compress | Write-Output
exit 0
