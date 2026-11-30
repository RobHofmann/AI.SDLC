#Requires -Version 7
<#
.SYNOPSIS
    Reads the payload of an agent hook the same way for Claude Code and GitHub Copilot CLI, and writes
    hook context in a shape both tools take.

.DESCRIPTION
    The hook scripts of ai-sdlc-hooks get one JSON payload on stdin. Its shape depends on the tool:

      - Claude Code sends `tool_input` as an object, such as { "file_path": "docs/a.md" }.
      - Copilot CLI sends `tool_input` (PascalCase events) or `toolArgs` (camelCase events). Its edit and
        create tools use the field `path`. The arguments are sometimes a JSON string, not an object.
      - A GPT model in Copilot CLI edits through `apply_patch`. Copilot reports that call as `Edit`, and
        `tool_input` is then the patch text itself, with one `*** Update File: <path>` line per file.

    Get-HookEditedFile returns every file one payload touches, from any of those shapes, so a guard
    cannot miss a file because the model chose another edit tool.

    New-HookContextOutput writes additionalContext twice in one object: at the top level, which Copilot
    CLI reads for UserPromptSubmit and PostToolUse, and inside hookSpecificOutput, which Claude Code
    reads. Copilot drops the nested form for those two events, and Claude ignores the top-level field.
    For PreToolUse, Copilot CLI 1.0.112 reads both forms; that fact has one source, a test on #119,
    because the Copilot docs do not list additionalContext for that event. The output has no permission
    decision, so the command runs as if the hook said nothing (ADR 0030).

    Split-ShellWord splits the text of a shell command into words the way the shell would, or says that
    it cannot, so a hook judges the words and not the raw text.

    Every function returns nothing rather than throwing on input it cannot read, because a hook script
    must fail open (ai-sdlc-hooks skill).
#>

$script:PathFields = @('file_path', 'filePath', 'path', 'notebook_path')
$script:PatchFileLine = '(?m)^\*\*\*[ \t]+(?:Update File|Add File|Delete File|Move to):[ \t]*(?<path>.+?)[ \t]*\r?$'

function ConvertFrom-HookJson {
    param([string]$Json)

    if ([string]::IsNullOrWhiteSpace($Json)) { return $null }
    try { return $Json | ConvertFrom-Json -ErrorAction Stop } catch { return $null }
}

function Get-PatchFilePath {
    <#
    .SYNOPSIS
        Returns every file path an apply_patch text names, in the order it names them.
    #>
    [CmdletBinding()]
    param([string]$Patch)

    if ([string]::IsNullOrWhiteSpace($Patch) -or $Patch -notmatch '\*\*\*[ \t]+Begin Patch') { return @() }
    $paths = [System.Collections.Generic.List[string]]::new()
    foreach ($match in [regex]::Matches($Patch, $script:PatchFileLine)) {
        $path = $match.Groups['path'].Value.Trim('"', "'")
        if ($path -and -not $paths.Contains($path)) { $paths.Add($path) }
    }
    return @($paths)
}

function Get-HookToolArgument {
    <#
    .SYNOPSIS
        Returns the tool arguments of a hook payload: an object, a patch text, or nothing.
    #>
    [CmdletBinding()]
    param([object]$Hook)

    if (-not $Hook) { return $null }
    foreach ($name in 'tool_input', 'toolArgs', 'tool_args') {
        $property = $Hook.PSObject.Properties[$name]
        if (-not $property -or $null -eq $property.Value) { continue }
        $value = $property.Value
        if ($value -is [string]) {
            if ($value -match '^\s*\*\*\*[ \t]+Begin Patch') { return $value }
            $parsed = ConvertFrom-HookJson -Json $value
            if ($null -ne $parsed) { return $parsed }
            continue
        }
        return $value
    }
    return $null
}

function Get-HookEditedFile {
    <#
    .SYNOPSIS
        Returns every file path the tool call of a hook payload edits or writes, or an empty array.
    #>
    [CmdletBinding()]
    param([string]$Json)

    $arguments = Get-HookToolArgument -Hook (ConvertFrom-HookJson -Json $Json)
    if ($null -eq $arguments) { return @() }
    if ($arguments -is [string]) { return @(Get-PatchFilePath -Patch $arguments) }

    foreach ($field in $script:PathFields) {
        $property = $arguments.PSObject.Properties[$field]
        if ($property -and $property.Value -is [string] -and $property.Value) { return @([string]$property.Value) }
    }
    foreach ($field in 'input', 'patch') {
        $property = $arguments.PSObject.Properties[$field]
        if ($property -and $property.Value -is [string]) {
            $paths = @(Get-PatchFilePath -Patch $property.Value)
            if ($paths.Count -gt 0) { return $paths }
        }
    }
    return @()
}

function Get-HookCheckoutRoot {
    <#
    .SYNOPSIS
        Returns the git worktree that holds a file when that worktree lies inside RepoRoot, else RepoRoot.

    .DESCRIPTION
        Claude Code starts a hook in the folder the session started in. For a session that works in a git
        worktree under .claude/worktrees, that is the main checkout, so the hook finds the main checkout
        as its repository while the edited file belongs to the worktree.

        The nearest folder above the file, below RepoRoot, that holds a .git entry decides. It counts as
        a worktree only when .git is a file whose gitdir line points into the .git/worktrees folder of
        RepoRoot, and the gitdir file there points back to that .git file, the way git writes a linked
        worktree. Any other .git entry, such as a nested repository or a planted marker, and any path
        that cannot be read, leaves the file with RepoRoot. A folder with only its own aisdlc.json, such
        as a test consumer, is not a checkout either and stays part of RepoRoot.

    .PARAMETER File
        The full path of the edited file.

    .PARAMETER RepoRoot
        The main checkout the hook runs from.

    .EXAMPLE
        Get-HookCheckoutRoot -File $full -RepoRoot $RepoRoot
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$File,
        [Parameter(Mandatory)][string]$RepoRoot
    )

    try {
        $root = [IO.Path]::GetFullPath($RepoRoot).TrimEnd('\', '/')
        $worktrees = [IO.Path]::GetFullPath((Join-Path $root '.git' 'worktrees')) + [IO.Path]::DirectorySeparatorChar
        $dir = Split-Path -Parent ([IO.Path]::GetFullPath($File))
        while ($dir -and $dir.Length -gt $root.Length -and $dir.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
            $marker = Join-Path $dir '.git'
            if (Test-Path -LiteralPath $marker -PathType Leaf) {
                $line = [string](Get-Content -LiteralPath $marker -TotalCount 1)
                if ($line -notmatch '^gitdir:\s*(?<path>.+?)\s*$') { return $RepoRoot }
                $gitdir = [IO.Path]::GetFullPath($Matches.path, $dir)
                if (-not $gitdir.StartsWith($worktrees, [StringComparison]::OrdinalIgnoreCase)) { return $RepoRoot }
                $backPointer = Join-Path $gitdir 'gitdir'
                if (-not (Test-Path -LiteralPath $backPointer -PathType Leaf)) { return $RepoRoot }
                $back = [IO.Path]::GetFullPath(([string](Get-Content -LiteralPath $backPointer -TotalCount 1)).Trim())
                if ($back -ne [IO.Path]::GetFullPath($marker)) { return $RepoRoot }
                return $dir
            }
            if (Test-Path -LiteralPath $marker) { return $RepoRoot }
            $dir = Split-Path -Parent $dir
        }
    }
    catch { return $RepoRoot }
    return $RepoRoot
}

function New-HookContextOutput {
    <#
    .SYNOPSIS
        Returns the compact JSON that hands a text to the agent as additionalContext, in both tool shapes.

    .DESCRIPTION
        With SystemMessage, the output also holds a systemMessage, which Claude Code shows to the
        developer. So one signal reaches both the agent and the developer (ADR 0030). The output never
        holds a permission decision.

    .PARAMETER EventName
        The hook event, such as PreToolUse.

    .PARAMETER Text
        The text the agent gets.

    .PARAMETER SystemMessage
        The text the developer sees. Left out when empty.

    .EXAMPLE
        New-HookContextOutput -EventName PreToolUse -Text $note -SystemMessage $note
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$EventName,
        [Parameter(Mandatory)][string]$Text,
        [string]$SystemMessage
    )

    $output = [ordered]@{
        additionalContext  = $Text
        hookSpecificOutput = [ordered]@{
            hookEventName     = $EventName
            additionalContext = $Text
        }
    }
    if ($SystemMessage) { $output.systemMessage = $SystemMessage }
    return ($output | ConvertTo-Json -Depth 5 -Compress)
}

function Split-ShellWord {
    <#
    .SYNOPSIS
        Splits shell text into words with the quotes taken out, or returns null when the shell would
        change the text first.

    .DESCRIPTION
        A word is a run of plain characters and quoted parts, so --"out"put=x is the one word
        --output=x. The function returns null when the text holds anything the shell would expand or
        unescape, because then the words the command really gets are not known. In bash that is a
        backslash, a $, a backtick or an unclosed quote. In PowerShell a backslash is a plain character,
        as in a Windows path, but a $, a backtick and an unclosed quote still give null.

        It does not see brace expansion in bash, such as --{a,b}, or a splat or a group at the start of
        a word in PowerShell, such as @a or ('--x'). A caller that must catch those checks for them
        itself, as Invoke-GitReadSignal.ps1 does.

        It returns the words as one array, also when there is one word or none.

    .PARAMETER Text
        The shell text, such as the part of a command after the git subcommand.

    .PARAMETER Shell
        bash (the default) or powershell: the shell that runs the text.

    .EXAMPLE
        Split-ShellWord -Text 'log "--output=a b"' -Shell powershell
    #>
    [CmdletBinding()]
    param(
        [string]$Text,
        [ValidateSet('bash', 'powershell')][string]$Shell = 'bash'
    )

    $word = if ($Shell -eq 'powershell') {
        '(?:"[^"$`]*"|''[^'']*''|[^\s"''$`]+)+'
    }
    else {
        '(?:"[^"$`\\]*"|''[^'']*''|[^\s"''\\$`]+)+'
    }
    if (($Text -replace $word, '').Trim()) { return $null }
    return , @([regex]::Matches($Text, $word) | ForEach-Object { $_.Value -replace '["'']', '' })
}

function Get-HookShellName {
    <#
    .SYNOPSIS
        Returns powershell when the tool of a hook payload is the PowerShell tool, else bash.

    .DESCRIPTION
        Claude Code names the tool in tool_name and Copilot CLI in toolName. A payload that cannot be
        read gives bash, the shell whose quoting rules are the stricter of the two.

    .PARAMETER Json
        The hook payload as JSON.

    .EXAMPLE
        Get-HookShellName -Json $Payload
    #>
    [CmdletBinding()]
    param([string]$Json)

    $hook = ConvertFrom-HookJson -Json $Json
    if (-not $hook) { return 'bash' }
    foreach ($name in 'tool_name', 'toolName') {
        $property = $hook.PSObject.Properties[$name]
        if ($property -and [string]$property.Value -match '^powershell$') { return 'powershell' }
    }
    return 'bash'
}

Export-ModuleMember -Function Get-PatchFilePath, Get-HookToolArgument, Get-HookEditedFile, Get-HookCheckoutRoot, New-HookContextOutput, Split-ShellWord, Get-HookShellName
