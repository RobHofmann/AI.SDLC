#requires -Version 7.4

<#
.SYNOPSIS
Shared helpers that pass a pull request description to gh safely and prove it arrived whole.

.DESCRIPTION
Used by New-PullRequest.ps1 and Update-PullRequest.ps1. A multi-line description passed as one
command-line value can lose lines or quotes on its way through the shell. So these helpers write the
description to a temporary file and pass it as `--body-file <file>`, which gh reads whole. They refuse
an empty description and one over the 65536-character limit of GitHub. The read-back check fails on
a lost line as well as on lost text. Add-PrPublishCheck puts the "Before you publish" block at the
top of the description of a draft pull request, exactly once. The gh call is injectable (-Invoker), so the tests need no real
pull request.
#>

Set-StrictMode -Version Latest

$script:MaxDescriptionLength = 65536

# The block every draft pull request of the agent starts with. It is 7 lines: the heading, a blank
# line, four bullets and a blank line.
$script:PublishCheckBlock = [string[]]@(
    '## Before you publish'
    ''
    '* This pull request is a draft. Check the pull request and its contents before you publish it.'
    '* Read the code yourself, then do each step under "For you". Is there no such list? Then run the change and try it yourself. A green build is not enough.'
    '* Read the evidence record below and the open threads. Publish the draft only when you agree with it.'
    '* The agent never publishes a draft on its own. Publishing is your step: click Ready for review.'
    ''
)

# The older texts of the block. An open draft may still hold one, often with the "Fixes" lines right
# under it and no heading between. Add the old text here when the block changes, or an update loses those lines.
$script:OldPublishCheckBlocks = @(
    , [string[]]@(
        '## Before you publish'
        ''
        '* This pull request is a draft. Check the pull request and its contents before you publish it.'
        '* Read the code yourself and test the code yourself: run it and try the change. A green build is not enough.'
        '* Read the evidence record below and the open threads. Publish the draft only when you agree with it.'
        '* The agent never publishes a draft on its own. Publishing is your step: click Ready for review.'
        ''
    )
    , [string[]]@(
        '## Before you publish'
        ''
        '* This pull request is a draft. Check the pull request and its contents before you publish it.'
        '* Read the code yourself and test the code yourself: run it and try the change. A green build is not enough.'
        '* Read the evidence record below and the open threads. Publish the draft only when you agree with it.'
        '* The agent never publishes a draft. Publishing is your step: click Ready for review.'
        ''
    )
)

function ConvertTo-PrDescriptionLine {
    param([string]$Description)

    if ($null -eq $Description) {
        return [string[]]@()
    }

    $normalized = $Description -replace "`r`n", "`n" -replace "`r", "`n"
    $lines = [System.Collections.Generic.List[string]]@($normalized -split "`n")

    # A line that is solely a here-string delimiter (@, @', or '@) is never valid
    # description content. It leaks in when the description is passed as a PowerShell
    # here-string from a shell that does not parse @'...'@ (e.g. bash), so the @
    # delimiters arrive as literal first and last lines. Strip them and warn rather
    # than publishing a PR description that starts and ends with a stray @.
    $isDelimiter = { param([string]$Line) $Line.Trim() -in @('@', "@'", "'@") }

    $stripped = $false
    while ($lines.Count -gt 0 -and (& $isDelimiter $lines[0])) {
        $lines.RemoveAt(0)
        $stripped = $true
    }
    while ($lines.Count -gt 0 -and (& $isDelimiter $lines[$lines.Count - 1])) {
        $lines.RemoveAt($lines.Count - 1)
        $stripped = $true
    }

    if ($stripped) {
        Write-Warning "Stripped a leaked here-string delimiter line (@, @', or '@) from the PR description. If you call this script from bash, do not wrap the description in @'...'@; pass it as a normal quoted string, or call the script from PowerShell."
    }

    return [string[]]@($lines)
}

# A line that links an issue, such as "Fixes" or "Refs" with a number or a full link, anywhere in the line.
$script:IssueLinePattern = '(?<!\w)(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?|refs?)[*_]*:?[*_]*\s+(?:\S*#|GH-|https?://)\S'

function Get-PublishCheckBlockLength {
    <#
    .SYNOPSIS
    Returns how many lines the standard block takes at an index, in its current or an older text, or 0.

    .DESCRIPTION
    The blank line that ends the block may be missing, because a person can remove it on GitHub.

    .PARAMETER Lines
    The description lines.

    .PARAMETER Index
    The index of the line where the block may start.
    #>
    param([string[]]$Lines, [int]$Index)

    foreach ($block in @(, $script:PublishCheckBlock) + $script:OldPublishCheckBlocks) {
        $textCount = $block.Count - 1
        if (($Index + $textCount) -gt $Lines.Count) { continue }
        $found = $Lines[$Index..($Index + $textCount - 1)]
        if (($found -join "`n") -cne ($block[0..($textCount - 1)] -join "`n")) { continue }

        $next = $Index + $textCount
        if ($next -lt $Lines.Count -and $Lines[$next] -eq '') { return $block.Count }
        return $textCount
    }
    return 0
}

function Add-PrPublishCheck {
    <#
    .SYNOPSIS
    Returns the description lines with the "Before you publish" block at the top, exactly once.

    .DESCRIPTION
    Every "## Before you publish" section is removed first. The standard block, in its current or an older
    text, is removed line by line, so the lines under it stay. A section with any other text is removed up
    to the next heading of level 1 or 2, but a line that links an issue, such as "Fixes #n", stays. The heading may be in any case and indented up to 3 spaces. A
    heading inside a code fence is text, so it stays. Then the standard block goes at the top once.

    .PARAMETER Lines
    The description lines.

    .EXAMPLE
    Add-PrPublishCheck -Lines @('## Summary', 'Fixes #n')
    #>
    param([AllowEmptyCollection()][string[]]$Lines = @())

    $kept = [System.Collections.Generic.List[string]]::new()
    $inSection = $false
    $fence = $null
    $i = 0
    while ($i -lt $Lines.Count) {
        $line = $Lines[$i]
        if ($fence) {
            if ($line -match "^ {0,3}$([regex]::Escape([string]$fence[0])){$($fence.Length),}\s*$") { $fence = $null }
        }
        elseif ($line -match '^ {0,3}(`{3,}|~{3,})') {
            $fence = $Matches[1]
        }
        elseif ($line -match '^ {0,3}##[ \t]+Before you publish\s*$') {
            $blockLength = Get-PublishCheckBlockLength -Lines $Lines -Index $i
            $inSection = $blockLength -eq 0
            $i += [Math]::Max($blockLength, 1)
            continue
        }
        elseif ($inSection -and $line -match '^ {0,3}#{1,2}(\s|$)') {
            $inSection = $false
        }
        # A person may have edited the block, so its end is not known. A lost closing line leaves an issue open.
        if (-not $inSection -or (-not $fence -and $line -match $script:IssueLinePattern)) { $kept.Add($line) }
        $i++
    }

    return [string[]]@($script:PublishCheckBlock + $kept)
}

function Assert-PrDescriptionLength {
    param([string[]]$Lines)

    $length = ($Lines -join "`n").Length
    if ($length -gt $script:MaxDescriptionLength) {
        throw "PR description is $length characters; GitHub rejects more than $($script:MaxDescriptionLength). Shorten it before the call."
    }
}

function Read-PrDescriptionFile {
    <#
    .SYNOPSIS
    Reads a description file as UTF-8 raw text. Throws, naming the path, when the file is missing.

    .PARAMETER Path
    The path of the description file, absolute or relative to the current location.
    #>
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "The description file '$Path' does not exist."
    }
    return [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Path).ProviderPath, [Text.UTF8Encoding]::new($false))
}

function New-PrDescriptionFile {
    param([string[]]$Lines)

    $path = Join-Path ([IO.Path]::GetTempPath()) ("pr-description-{0}.md" -f [guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllText($path, ($Lines -join "`n"), [Text.UTF8Encoding]::new($false))
    return $path
}

function Get-PrDescriptionLineCount {
    param([string]$Text)

    if ([string]::IsNullOrEmpty($Text)) {
        return 0
    }

    return @(($Text -replace "`r`n", "`n" -replace "`r", "`n").TrimEnd() -split "`n").Count
}

function Get-PrDescriptionContentLength {
    param([string]$Text)

    if ($null -eq $Text) {
        return 0
    }

    return ($Text -replace '\s', '').Length
}

function Test-PrDescriptionTruncated {
    param(
        [int]$ExpectedContentLength,
        [int]$ActualContentLength,
        [int]$ExpectedLineCount = -1,
        [int]$ActualLineCount = -1,
        [int]$MinimumAbsoluteTolerance = 8,
        [double]$RelativeTolerance = 0.02
    )

    # A lost blank line changes no content length, so the line count is checked on its own.
    if ($ExpectedLineCount -ge 0 -and $ActualLineCount -ge 0 -and $ActualLineCount -lt $ExpectedLineCount) {
        return $true
    }

    # GitHub can normalize a few characters when it stores the description
    # (line endings, trimming), so an exact length match is too strict and
    # raises false positives on intact descriptions. The failure mode we actually
    # guard against is newline truncation that keeps only the first line, a
    # near-total content loss. Treat the read-back as truncated only when it falls
    # short by more than a small tolerance.
    $tolerance = [Math]::Max($MinimumAbsoluteTolerance, [Math]::Ceiling($ExpectedContentLength * $RelativeTolerance))
    return $ActualContentLength -lt ($ExpectedContentLength - $tolerance)
}

function Invoke-GitHubCli {
    param(
        [string[]]$Arguments,
        [scriptblock]$Invoker
    )

    if ($Invoker) {
        return (& $Invoker $Arguments)
    }

    $output = & gh @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "gh $($Arguments -join ' ') failed (exit $LASTEXITCODE): $output"
    }

    return ($output | Out-String)
}

function Get-PrFromJson {
    param([string]$Json)

    if ([string]::IsNullOrWhiteSpace($Json)) {
        throw "gh returned no JSON to parse."
    }

    return ($Json | ConvertFrom-Json)
}

function Get-PrNumberFromUrl {
    param([string]$Text)

    $match = [regex]::Match([string]$Text, '/pull/(\d+)')
    if (-not $match.Success) {
        throw "gh pr create returned no pull request URL: '$Text'."
    }

    return [int]$match.Groups[1].Value
}

function Get-RepositoryArgument {
    param([string]$Repository)

    if ([string]::IsNullOrWhiteSpace($Repository)) {
        return [string[]]@()
    }

    return [string[]]@('--repo', $Repository)
}

function Get-PullRequestReadBack {
    param(
        [object]$Id,
        [string]$Repository,
        [scriptblock]$GhInvoker
    )

    $viewArgs = @('pr', 'view', [string]$Id) + (Get-RepositoryArgument -Repository $Repository) + @('--json', 'number,url,title,body,isDraft')

    return Get-PrFromJson -Json (Invoke-GitHubCli -Arguments $viewArgs -Invoker $GhInvoker)
}

Export-ModuleMember -Function ConvertTo-PrDescriptionLine, Add-PrPublishCheck, Assert-PrDescriptionLength, Read-PrDescriptionFile, New-PrDescriptionFile,
    Get-PrDescriptionLineCount, Get-PrDescriptionContentLength, Test-PrDescriptionTruncated, Invoke-GitHubCli,
    Get-PrFromJson, Get-PrNumberFromUrl, Get-RepositoryArgument, Get-PullRequestReadBack
