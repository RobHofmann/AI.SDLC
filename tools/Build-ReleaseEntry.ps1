#Requires -Version 7
<#
.SYNOPSIS
    Joins the release note fragments in changelog.d into one CHANGELOG.md entry, and sets the version in every apm.yml.
.DESCRIPTION
    A pull request of AI.SDLC writes its note to changelog.d/<issue>.md and leaves the version alone, so
    two waiting pull requests do not conflict on them (ADR 0034). The pull request that ships a release
    runs this script as its last step:

    1. It reads every fragment (ChangelogFragment.psm1) and stops when one breaks the format or when
       there is none.
    2. When the newest CHANGELOG heading has a tag, it starts a new entry. The highest part that a
       fragment raises picks the next version: X, Y or Z (ADR 0031). When the newest heading has no tag
       yet, it adds to that entry, and raises its version when a fragment raises a higher part.
    3. The reason line takes the reason of the fragment with the lowest issue number among those that
       raise the highest part. The list items follow in issue order, and the consumer steps of every
       fragment go under one "What a consumer does when it takes this release:" line.
    4. It sets version in core/apm.yml and in every packs/<name>/apm.yml, and deletes the fragments.

    Then run apm install twice, because APM 0.31.0 writes the old version into apm.lock.yaml on the first
    run, and commit the result. It exits 0 when it wrote the entry, and 1 when there is nothing to write
    or a fragment breaks the format. It needs git to read the tags.
.PARAMETER RepoRoot
    The AI.SDLC repository root. Defaults to the folder above this script.
.PARAMETER Date
    The date of the release heading, as yyyy-MM-dd. Defaults to today.
.EXAMPLE
    pwsh tools/Build-ReleaseEntry.ps1
.EXAMPLE
    pwsh tools/Build-ReleaseEntry.ps1 -Date 2026-12-24
#>
[CmdletBinding()]
param(
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path,
    [ValidatePattern('^\d{4}-\d{2}-\d{2}$')][string]$Date = (Get-Date -Format 'yyyy-MM-dd')
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'ChangelogFragment.psm1') -Force

function Get-NextVersion {
    param([string]$From, [string]$Part)
    $v = [version]$From
    switch ($Part) {
        'X' { return '{0}.0.0' -f ($v.Major + 1) }
        'Y' { return '{0}.{1}.0' -f $v.Major, ($v.Minor + 1) }
        default { return '{0}.{1}.{2}' -f $v.Major, $v.Minor, ($v.Build + 1) }
    }
}

function Get-HighestPart {
    param([string[]]$Parts)
    return @($Parts | Where-Object { $_ } | Sort-Object { Get-ChangelogPartRank -Part $_ } -Descending)[0]
}

function Test-ReleaseTag {
    param([string]$Root, [string]$Version)
    $tag = @(& git -C $Root tag -l "v$Version")
    if ($LASTEXITCODE -ne 0) { throw "git could not list the tags of $Root (exit $LASTEXITCODE)." }
    return [bool]($tag | Where-Object { $_ })
}

function Main {
    param([string]$Root, [string]$Day)
    $fragments = @(Get-ChangelogFragment -RepoRoot $Root)
    if (-not $fragments.Count) {
        Write-Host 'Nothing to release: changelog.d holds no fragment.' -ForegroundColor Yellow
        return 1
    }
    $problems = @($fragments | ForEach-Object { $_.Problems })
    if ($problems.Count) {
        Write-Host 'A fragment in changelog.d breaks the format, so no entry was written:' -ForegroundColor Red
        foreach ($problem in $problems) { Write-Host "  $problem" }
        Write-Host 'FIX: Correct each fragment as changelog.d/README.md shows, then run the script again.' -ForegroundColor Red
        return 1
    }

    $changelog = Join-Path $Root 'CHANGELOG.md'
    $lines = [System.Collections.Generic.List[string]]@(Get-Content -LiteralPath $changelog)
    $headings = @(for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match '^## v(?<version>\d+\.\d+\.\d+(?:-[0-9A-Za-z.]+)?)\b') { [pscustomobject]@{ At = $i; Version = $Matches.version } }
        })
    if (-not $headings.Count) { throw 'CHANGELOG.md has no heading such as "## v2.0.0 - <date>", so there is no version to start from.' }

    $open = -not (Test-ReleaseTag -Root $Root -Version $headings[0].Version)
    $items = [System.Collections.Generic.List[string]]::new()
    $steps = [System.Collections.Generic.List[string]]::new()
    $oldPart = ''
    $reasonLine = ''
    if ($open) {
        if ($headings.Count -lt 2) { throw "The newest heading v$($headings[0].Version) has no tag and no release below it, so the script cannot tell which version it raises." }
        $from = $headings[1].Version
        $end = $headings[1].At - 1
        $entry = @($lines[($headings[0].At + 1)..$end])
        $consumerAt = [array]::IndexOf($entry, (Get-ChangelogConsumerHeading))
        $body = if ($consumerAt -ge 0) { @($entry[0..($consumerAt - 1)]) } else { $entry }
        foreach ($line in $body) {
            if (-not $reasonLine -and $line -match '^This release raises (?<part>[XYZ]), because \S') { $reasonLine = $line; $oldPart = $Matches.part; continue }
            $items.Add($line)
        }
        if ($consumerAt -ge 0 -and $consumerAt + 1 -lt $entry.Count) { $steps.AddRange([string[]]@($entry[($consumerAt + 1)..($entry.Count - 1)])) }
        $items = [System.Collections.Generic.List[string]]::new([string[]]@(Split-ChangelogBlock -Lines @($items)))
        $steps = [System.Collections.Generic.List[string]]::new([string[]]@(Split-ChangelogBlock -Lines @($steps)))
    }
    else {
        $from = $headings[0].Version
    }
    if ($from -match '-') { throw "The release v$from is a release candidate. Write the next heading by hand." }

    $part = Get-HighestPart -Parts (@($oldPart) + @($fragments | ForEach-Object Part))
    if (-not $oldPart -or (Get-ChangelogPartRank -Part $part) -gt (Get-ChangelogPartRank -Part $oldPart)) {
        $first = @($fragments | Where-Object Part -eq $part)[0]
        $reasonLine = "This release raises $part, because $($first.Reason)"
    }
    foreach ($fragment in $fragments) {
        $items.AddRange([string[]]@($fragment.Items))
        $steps.AddRange([string[]]@($fragment.Steps))
    }
    $version = Get-NextVersion -From $from -Part $part

    $new = [System.Collections.Generic.List[string]]::new()
    $new.Add("## v$version - $Day")
    $new.Add('')
    $new.Add($reasonLine)
    $new.Add('')
    $new.AddRange($items)
    if ($steps.Count) {
        $new.Add('')
        $new.Add((Get-ChangelogConsumerHeading))
        $new.Add('')
        $new.AddRange($steps)
    }
    $new.Add('')

    if ($open) { $lines.RemoveRange($headings[0].At, $headings[1].At - $headings[0].At) }
    $lines.InsertRange($headings[0].At, $new)
    [IO.File]::WriteAllText($changelog, (($lines -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))

    $manifests = @(@([IO.Path]::Combine($Root, 'core', 'apm.yml')) + @(Get-ChildItem -LiteralPath (Join-Path $Root 'packs') -Directory -ErrorAction SilentlyContinue |
            ForEach-Object { Join-Path $_.FullName 'apm.yml' }) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
    foreach ($manifest in $manifests) {
        $text = [IO.File]::ReadAllText($manifest)
        [IO.File]::WriteAllText($manifest, [regex]::Replace($text, '(?m)^version:.*$', "version: `"$version`""), [Text.UTF8Encoding]::new($false))
    }
    foreach ($fragment in $fragments) { Remove-Item -LiteralPath $fragment.Path }

    $how = if ($open) { "added $($fragments.Count) fragment(s) to the open entry" } else { "wrote a new entry from $($fragments.Count) fragment(s)" }
    Write-Host "Release v${version}: $how, set $($manifests.Count) apm.yml file(s) and deleted the fragments."
    Write-Host 'Next: run apm install twice, then commit CHANGELOG.md, changelog.d, the apm.yml files and apm.lock.yaml.'
    return 0
}

exit (Main -Root $RepoRoot -Day $Date)
