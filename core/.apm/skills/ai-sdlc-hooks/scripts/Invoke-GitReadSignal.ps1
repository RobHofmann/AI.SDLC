#Requires -Version 7
<#
.SYNOPSIS
    PreToolUse hook: give the agent one line when a git read command uses an option that runs a program
    or writes a file. The command always runs.

.DESCRIPTION
    The agent may run git fetch, git log, git diff and git show without a prompt. A few options of these
    commands do more than read: one runs a program, one writes a file. The threat is a mistake by the
    agent, not misuse, so this hook signals and never stops the command (ADR 0030). The developer's own
    permission prompt is not touched: the hook returns no permission decision, so it never allows,
    asks or refuses.

    The hook splits the command into parts at ;, &, | and line breaks outside quotes, and drops
    comments. A part counts when its first word is git, git.exe or a quoted git, after variable
    settings, shell keywords and wrappers such as timeout 30, and before the global options of git. When the
    subcommand is one of the four, the hook reads the words with Split-ShellWord, so a quoted or joined
    spelling such as --"out"put=x is read as git reads it. Git takes a unique start of a long option,
    so --out counts as --output; a start of at least three letters counts. Words after -- are paths.

    It gives one line, as additionalContext in both the shapes that HookPayload.psm1 writes:

      - for a risky option, the option and what it does;
      - for a git read command it cannot read as plain words (an escape, a variable or an unclosed
        quote), that it could not check the command.

    Any other command gets no output. Copilot CLI ignores the if condition of the entry and starts the
    hook before every shell command, so the script tests the payload for the word git before it loads
    any module. Every failure path exits 0 with no output (fail-open), because a non-zero exit would
    block every shell command on a bug in this script.

.PARAMETER Payload
    The hook payload as JSON. Read from stdin when not supplied.

.EXAMPLE
    '{"tool_name":"Bash","tool_input":{"command":"git log -1 --ext-diff"}}' | pwsh -NoProfile -File .claude/skills/ai-sdlc-hooks/scripts/Invoke-GitReadSignal.ps1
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

if ([string]::IsNullOrEmpty($Payload) -or $Payload.IndexOf('git', [StringComparison]::OrdinalIgnoreCase) -lt 0) { exit 0 }

Import-Module (Join-Path $PSScriptRoot 'HookPayload.psm1') -Force

# The risky options. A new one is one line: its full name, the subcommands that take it, and what it does.
$riskyOptions = @(
    @{ Name = 'upload-pack'; Commands = @('fetch'); Effect = 'runs the program it names to serve the fetch' }
    @{ Name = 'ext-diff'; Commands = @('log', 'diff', 'show'); Effect = 'runs the external diff program that the git config or GIT_EXTERNAL_DIFF names' }
    @{ Name = 'output'; Commands = @('log', 'diff', 'show'); Effect = 'writes the output to the file it names, over a file that is there' }
)
$readCommands = @('fetch', 'log', 'diff', 'show')
# Global options of git that take their value as the next word.
$valueOptions = @('-C', '-c', '--git-dir', '--work-tree', '--namespace', '--super-prefix', '--config-env', '--attr-source')
# Shell words that may stand before the command itself in a part.
$leadWords = @('if', 'then', 'else', 'elif', 'do', 'while', 'until', 'time', '!', 'exec', 'command', 'builtin', 'env', 'nohup')
# Wrapper commands that run the command after their own options and a number, such as timeout 30.
$wrapperWords = @('timeout', 'nice', 'stdbuf')
# Text the shell rewrites although Split-ShellWord reads it as plain words: brace expansion in bash,
# and a splat, a group or a script block at the start of a word in PowerShell.
$expansion = @{
    bash       = '\{[^{}\s]*(?:,|\.\.)[^{}\s]*\}'
    powershell = '(?:^|\s)[@({]'
}

function Split-CommandPart {
    # The parts of a command line between ;, &, | and line breaks that stand outside quotes, without
    # comments. Unclosed is true when a quote stays open at the end, so the last part may hide a command.
    param([string]$Text, [string]$Shell)

    $escape = if ($Shell -eq 'powershell') { [char]'`' } else { [char]'\' }
    $parts = [System.Collections.Generic.List[string]]::new()
    $current = [System.Text.StringBuilder]::new()
    $quote = [char]0
    $escaped = $false
    $comment = $false
    foreach ($char in $Text.ToCharArray()) {
        if ($comment) {
            if ($char -eq "`n" -or $char -eq "`r") { $comment = $false; $parts.Add($current.ToString()); [void]$current.Clear() }
            continue
        }
        if ($escaped) { $escaped = $false; [void]$current.Append($char); continue }
        if ($quote -eq [char]"'") {
            if ($char -eq $quote) { $quote = [char]0 }
            [void]$current.Append($char)
            continue
        }
        if ($char -eq $escape) { $escaped = $true; [void]$current.Append($char); continue }
        if ($quote -ne [char]0) {
            if ($char -eq $quote) { $quote = [char]0 }
            [void]$current.Append($char)
        }
        elseif ($char -eq '"' -or $char -eq "'") { $quote = $char; [void]$current.Append($char) }
        elseif ($char -eq '#' -and ($current.Length -eq 0 -or [char]::IsWhiteSpace($current[$current.Length - 1]))) { $comment = $true }
        elseif ($char -in ';', '&', '|', "`n", "`r") { $parts.Add($current.ToString()); [void]$current.Clear() }
        else { [void]$current.Append($char) }
    }
    $parts.Add($current.ToString())
    return [pscustomobject]@{ Parts = $parts; Unclosed = ($quote -ne [char]0) }
}

function Get-GitReadFinding {
    # For one part: $null when it is not a git read command, 'unreadable' when it is one (or may be one)
    # that cannot be read as plain words, else the risky options it uses (maybe none).
    param([string]$Part, [string]$Shell)

    # A subshell or group, as in (git log) or { git log; }, opens before git. A closing bracket goes only
    # when it has no partner in the text, so a brace word such as --{a,b} stays whole.
    $text = $Part.Trim().TrimStart('(', '{').Trim()
    foreach ($pair in @(@('(', ')'), @('{', '}'))) {
        while ($text.EndsWith($pair[1]) -and ($text.Split($pair[1]).Count - 1) -gt ($text.Split($pair[0]).Count - 1)) {
            $text = $text.Substring(0, $text.Length - 1).TrimEnd()
        }
    }
    $words = Split-ShellWord -Text $text -Shell $Shell
    $bare = $text -replace '"[^"]*"|''[^'']*''', ''
    $readable = $null -ne $words -and $bare -notmatch $expansion[$Shell]
    # Text the shell would change is scanned on plain spaces, only to find git and its subcommand.
    if ($null -eq $words) { $words = @($text -split '\s+' | Where-Object { $_ }) }
    $i = 0
    while ($i -lt $words.Count) {
        if ($words[$i] -match '^[A-Za-z_]\w*=' -or $words[$i] -cin $leadWords) { $i++; continue }
        if ($words[$i] -cin $wrapperWords) {
            $i++
            while ($i -lt $words.Count -and $words[$i] -match '^(?:-|\d)') { $i++ }
            continue
        }
        break
    }
    if ($i -ge $words.Count -or $words[$i] -notmatch '^[''"]?git(?:\.exe)?[''"]?$') {
        # git inside $( ), backticks or a PowerShell ( ) still runs, but this part does not start with it.
        if ($text -match '(?:\$\(|`|\()\s*[''"]?git(?:\.exe)?[''"]?\s') { return 'unreadable' }
        return $null
    }
    $i++
    while ($i -lt $words.Count -and $words[$i].StartsWith('-')) {
        if ($words[$i] -cin $valueOptions) { $i++ }
        $i++
    }
    if ($i -ge $words.Count) { return $null }
    $subcommand = $words[$i]
    if ($subcommand -cnotin $readCommands) {
        # A plain other subcommand, such as commit, is out of scope. One with a quote, an escape or a
        # variable may still be a read command, so it counts as unreadable.
        if ($subcommand -match '^[A-Za-z][\w-]*$') { return $null }
        return 'unreadable'
    }
    if (-not $readable) { return 'unreadable' }

    $found = [System.Collections.Generic.List[string]]::new()
    foreach ($word in ($words | Select-Object -Skip ($i + 1))) {
        if ($word -ceq '--') { break }
        if (-not $word.StartsWith('--')) { continue }
        # A redirection glued to the word, as in --ext-diff>out.txt, is not part of the option.
        $name = (($word.Substring(2) -split '[<>]', 2)[0] -split '=', 2)[0]
        if ($name.Length -lt 3) { continue }
        foreach ($option in $riskyOptions) {
            if ($subcommand -cin $option.Commands -and $option.Name.StartsWith($name, [StringComparison]::Ordinal) -and -not $found.Contains($option.Name)) {
                $found.Add($option.Name)
            }
        }
    }
    return , $found.ToArray()
}

$hook = try { $Payload | ConvertFrom-Json -ErrorAction Stop } catch { $null }
$arguments = Get-HookToolArgument -Hook $hook
if ($null -eq $arguments -or $arguments -is [string] -or -not $arguments.PSObject.Properties['command']) { exit 0 }
$command = [string]$arguments.command
$shell = Get-HookShellName -Json $Payload

$options = [System.Collections.Generic.List[string]]::new()
$unreadable = $false
$split = Split-CommandPart -Text $command -Shell $shell
# A quote that stays open swallows the rest of the line, so a git read command may hide in it.
if ($split.Unclosed -and $split.Parts[-1] -match '\bgit\b[\s\S]*\b(?:fetch|log|diff|show)\b') { $unreadable = $true }
foreach ($part in $split.Parts) {
    $finding = Get-GitReadFinding -Part $part -Shell $shell
    if ($null -eq $finding) { continue }
    if ($finding -is [string]) { $unreadable = $true; continue }
    foreach ($name in $finding) { if (-not $options.Contains($name)) { $options.Add($name) } }
}
if ($options.Count -eq 0 -and -not $unreadable) { exit 0 }

$sentences = [System.Collections.Generic.List[string]]::new()
foreach ($name in $options) {
    $option = $riskyOptions | Where-Object { $_.Name -ceq $name }
    $sentences.Add("--$name $($option.Effect).")
}
if ($unreadable) {
    $sentences.Add('The hook could not read a git read command in it as plain words (an escape, a variable or an unclosed quote), so it could not check it for an option that runs a program or writes a file.')
}
$text = 'Git read option check: ' + ($sentences -join ' ') + ' The command runs; check that the task needs this, and undo its effect if not.'
New-HookContextOutput -EventName 'PreToolUse' -Text $text | Write-Output
exit 0
