#Requires -Version 7
<#
.SYNOPSIS
    Reads and checks the release note fragments in changelog.d, and the consumer step heading of CHANGELOG.md.
.DESCRIPTION
    A pull request of AI.SDLC writes its release note to changelog.d/<issue>.md instead of CHANGELOG.md,
    and leaves the version alone (ADR 0034). Build-ReleaseEntry.ps1 joins the fragments into a CHANGELOG
    entry at release time. Check-PackageVersion.ps1 and Check-ChangelogConsumerSteps.Tests.ps1 read the
    same rules from this module, so the format has one source.

    A fragment holds, in this order:
    - a first line "Raises X, because ...", with X, Y or Z (ADR 0031);
    - one or more list items that start with "- ", each with its own continuation lines;
    - optionally the exact line "What a consumer does when it takes this release:", a blank line and a
      list of steps.
#>

Set-StrictMode -Version Latest

$script:ConsumerHeading = 'What a consumer does when it takes this release:'
$script:PartRank = @{ Z = 1; Y = 2; X = 3 }

function Get-ChangelogConsumerHeading {
    <#
    .SYNOPSIS
        Returns the one line under which the update pull request of a consumer reads the steps of a release.
    .EXAMPLE
        Get-ChangelogConsumerHeading
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return $script:ConsumerHeading
}

function Get-ChangelogPartRank {
    <#
    .SYNOPSIS
        Returns the rank of a version part, so the highest part of several notes wins: X 3, Y 2, Z 1.
    .PARAMETER Part
        X, Y or Z.
    .EXAMPLE
        Get-ChangelogPartRank -Part Y
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][ValidateSet('X', 'Y', 'Z')][string]$Part)
    return $script:PartRank[$Part]
}

function Get-ConsumerStepProblem {
    <#
    .SYNOPSIS
        Names each line that starts with "What a consumer" but is not the exact heading with a blank line and a list below it.
    .PARAMETER Lines
        The lines of CHANGELOG.md or of one fragment.
    .PARAMETER Name
        The file name to put in front of each problem.
    .EXAMPLE
        Get-ConsumerStepProblem -Lines (Get-Content CHANGELOG.md) -Name CHANGELOG.md
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyCollection()][string[]]$Lines = @(),
        [Parameter(Mandatory)][string]$Name
    )
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -notmatch '^What a consumer') { continue }
        if ($Lines[$i] -cne $script:ConsumerHeading) { "${Name}:$($i + 1)  not the fixed heading: $($Lines[$i])"; continue }
        $blank = $i + 1 -lt $Lines.Count -and $Lines[$i + 1] -eq ''
        $item = $i + 2 -lt $Lines.Count -and $Lines[$i + 2] -match '^[-*] '
        if (-not ($blank -and $item)) { "${Name}:$($i + 1)  no blank line and list item below the heading" }
    }
}

function Split-ChangelogBlock {
    <#
    .SYNOPSIS
        Drops the blank lines at both ends of a block of lines, and keeps the blank lines inside it.
    .PARAMETER Lines
        The lines of the block.
    .EXAMPLE
        Split-ChangelogBlock -Lines @('', '- a note', '')
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowEmptyCollection()][string[]]$Lines = @())
    $start = 0
    $end = $Lines.Count - 1
    while ($start -le $end -and -not $Lines[$start].Trim()) { $start++ }
    while ($end -ge $start -and -not $Lines[$end].Trim()) { $end-- }
    if ($start -gt $end) { return }
    $Lines[$start..$end]
}

function ConvertFrom-ChangelogFragment {
    <#
    .SYNOPSIS
        Reads the text of one fragment into its part, reason, items and consumer steps, with the problems it has.
    .PARAMETER Lines
        The lines of the fragment.
    .PARAMETER Name
        The file name, such as 42.md. Its number is the issue of the note.
    .EXAMPLE
        ConvertFrom-ChangelogFragment -Lines (Get-Content changelog.d/42.md) -Name 42.md
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()][string[]]$Lines = @(),
        [Parameter(Mandatory)][string]$Name
    )

    $problems = [System.Collections.Generic.List[string]]::new()
    $issue = 0
    if ($Name -match '^(\d+)\.md$') { $issue = [int]$Matches[1] }
    else { $problems.Add("${Name}: the file name is not the issue number, such as 42.md") }

    $part = ''
    $reason = ''
    $first = @($Lines | Where-Object { $_.Trim() } | Select-Object -First 1)
    if ($first.Count -and $first[0] -match '^Raises (?<part>[XYZ]), because (?<reason>\S.*)$') {
        $part = $Matches.part
        $reason = $Matches.reason.Trim()
    }
    else { $problems.Add("${Name}: the first line is not `"Raises Y, because ...`", with X, Y or Z") }

    $start = if ($first.Count) { [array]::IndexOf($Lines, $first[0]) + 1 } else { $Lines.Count }
    $headingAt = -1
    for ($i = $start; $i -lt $Lines.Count; $i++) { if ($Lines[$i] -match '^What a consumer') { $headingAt = $i; break } }
    $itemEnd = if ($headingAt -ge 0) { $headingAt - 1 } else { $Lines.Count - 1 }
    $items = @(if ($itemEnd -ge $start) { Split-ChangelogBlock -Lines @($Lines[$start..$itemEnd]) })
    $steps = @(if ($headingAt -ge 0 -and $headingAt + 1 -lt $Lines.Count) { Split-ChangelogBlock -Lines @($Lines[($headingAt + 1)..($Lines.Count - 1)]) })

    if (-not $items.Count -or $items[0] -notmatch '^- \S') { $problems.Add("${Name}: no list item that starts with `"- `" after the first line") }
    foreach ($problem in @(Get-ConsumerStepProblem -Lines $Lines -Name $Name)) { $problems.Add($problem) }

    return [pscustomobject]@{
        Name     = $Name
        Issue    = $issue
        Part     = $part
        Reason   = $reason
        Items    = [string[]]$items
        Steps    = [string[]]$steps
        Problems = @($problems)
    }
}

function Get-ChangelogFragment {
    <#
    .SYNOPSIS
        Reads every fragment in changelog.d of a repository, ordered by issue number.
    .DESCRIPTION
        Every markdown file in changelog.d is a fragment, except README.md, which explains the format. A
        missing folder means no fragments.
    .PARAMETER RepoRoot
        The repository root.
    .EXAMPLE
        Get-ChangelogFragment -RepoRoot .
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$RepoRoot)

    $folder = Join-Path $RepoRoot 'changelog.d'
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { return }
    $files = @(Get-ChildItem -LiteralPath $folder -File -Filter '*.md' | Where-Object Name -ne 'README.md')
    $fragments = foreach ($file in $files) {
        $fragment = ConvertFrom-ChangelogFragment -Lines @(Get-Content -LiteralPath $file.FullName) -Name $file.Name
        $fragment | Add-Member -NotePropertyName Path -NotePropertyValue $file.FullName -PassThru
    }
    $fragments | Sort-Object Issue, Name
}

Export-ModuleMember -Function Split-ChangelogBlock, Get-ChangelogConsumerHeading, Get-ChangelogPartRank, Get-ConsumerStepProblem, ConvertFrom-ChangelogFragment, Get-ChangelogFragment
