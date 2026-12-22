#Requires -Version 7
<#
.SYNOPSIS
    Gate: no shared agent or skill asks for a Claude model with a version number.

.DESCRIPTION
    The shared agents and skills name a model as Opus or Sonnet, so both tools use the newest one. A
    version number would pin every consumer to an old model until the next release. This gate reads every
    file under core/.apm and packs/<name>/.apm, and fails on Opus, Sonnet or Haiku with a version number.
    It reads "Opus 5.5", "claude-opus-5-5", "Sonnet v5" and "claude-3-5-sonnet", in any case. It also reads
    a name and its version that a line break splits.

    Two places may hold a version. A dated result in pattern.md of the handbook records what was measured.
    That is a list under a paragraph that says "tested on <yyyy-mm-dd>". Check-AgentHygiene.ps1 names one
    wrong value in its help, as an example of what not to write.

    Known limits. Over a line break only a dotted version counts, because a list number can follow the
    name. A list right after a dated list, with no paragraph between them, counts as dated too. A number right after the name counts as a version, so "Opus 3 times" fails: write
    "three times on Opus". A version in front of a bare name, such as "the 5.6 Opus", passes, because a number
    before a word is most often no version. A version in the next table cell, or on the line after the words
    "Opus version", passes too, because a number there can also be a count or a list number.

    It does not check whether a hand-off passes a model; Check-ModelVersions.Tests.ps1 does that for the
    skills of this repository.

    Exit codes follow the gate contract: 0 nothing found, 1 a finding, 2 could not check (there is no core
    or packs folder), 3 no shared file is left to read.

.PARAMETER RepoRoot
    The AI.SDLC repository root. Defaults to the folder above this script.

.EXAMPLE
    pwsh tools/Check-ModelVersions.ps1
#>
[CmdletBinding()]
param(
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$examplePage = 'core/.apm/skills/ai-sdlc-gates/scripts/Check-AgentHygiene.ps1'
$resultsPage = 'core/.apm/skills/ai-sdlc-handbook/references/pattern.md'

# A name and a number on one line may be any version. Over a line break only a dotted version counts,
# because a list number such as "2." can follow a line that ends in "on Opus".
$versionPattern = [regex]::new(@'
(?<![A-Za-z])(?:claude[ -])?(?:
    (?:opus|sonnet|haiku)(?:(?:[ \t*_`@]|-(?!\s))*(?:(?:model|version|v)[ \t]*)*\d+(?:[._-]\d+)*|[ \t]*\([ \t]*v?\d+[._]\d+|[ \t]*\r?\n[ \t>*]*v?\d+\.\d+)
  | (?<=claude[ -])\d+(?:[._-]\d+)*[ -](?:opus|sonnet|haiku)
)
'@, 'IgnoreCase, IgnorePatternWhitespace')

function Get-DatedResultLine {
    <#
    .SYNOPSIS
        Returns the numbers of the lines that belong to a dated result, counted from 1.
    .PARAMETER Line
        The lines of the page.
    #>
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$Line)

    $dated = [System.Collections.Generic.HashSet[int]]::new()
    $inList = $false
    $start = 0
    while ($start -lt $Line.Count) {
        if (-not $Line[$start].Trim()) { $start++; continue }
        $end = $start
        while ($end + 1 -lt $Line.Count -and $Line[$end + 1].Trim()) { $end++ }
        $block = $Line[$start..$end] -join ' '
        $isListBlock = $Line[$start] -match '^\s*(?:[*+-]|\d+[.)])\s|^\s{2,}\S'
        if (-not $isListBlock) { $inList = $block -match '\btested on (?:or before )?\d{4}-\d{2}-\d{2}\b' -and $Line[$start] -notmatch '^#' }
        if ($isListBlock -and $inList) {
            foreach ($n in $start..$end) { [void]$dated.Add($n + 1) }
        }
        $start = $end + 1
    }
    return @($dated)
}

$roots = @('core', 'packs' | ForEach-Object { Join-Path $RepoRoot $_ } | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
if ($roots.Count -eq 0) {
    Write-Host "Could not check: there is no core or packs folder under $RepoRoot." -ForegroundColor Yellow
    Write-Host 'FIX: Run the gate from a clone of AI.SDLC, or pass -RepoRoot with its root.' -ForegroundColor Yellow
    exit 2
}

$files = @(Get-ChildItem -LiteralPath $roots -Recurse -File -Force |
        Where-Object { [IO.Path]::GetRelativePath($RepoRoot, $_.FullName).Replace('\', '/') -match '^(core|packs/[^/]+)/\.apm/' })
if ($files.Count -eq 0) {
    Write-Host 'Not applicable: no shared file is left to read under core/.apm or packs/<name>/.apm.'
    exit 3
}

$findings = [System.Collections.Generic.List[string]]::new()
foreach ($file in $files) {
    $rel = [IO.Path]::GetRelativePath($RepoRoot, $file.FullName).Replace('\', '/')
    $text = [IO.File]::ReadAllText($file.FullName)
    $found = $versionPattern.Matches($text)
    if ($found.Count -eq 0) { continue }
    if ($rel -eq $examplePage) { $found = @($found | Where-Object Value -ne 'claude-opus-5.5') }
    $dated = @()
    if ($rel -eq $resultsPage) { $dated = @(Get-DatedResultLine -Line ($text -split '\r?\n')) }
    foreach ($match in $found) {
        $lineNumber = ($text.Substring(0, $match.Index) -split "`n").Count
        if ($lineNumber -in $dated) { continue }
        $findings.Add(('{0}:{1}  "{2}" names a model with a version number' -f $rel, $lineNumber, ($match.Value -replace '\s+', ' ')))
    }
}

if ($findings.Count -gt 0) {
    Write-Host 'Model versions: a shared agent or skill asks for a model with a version number.' -ForegroundColor Red
    Write-Host 'FIX: Write Opus or Sonnet without a version, and use the hand-off sentence of the handbook page pattern.md. A test result with a version goes on that page, under its date.' -ForegroundColor Red
    foreach ($finding in $findings) { Write-Host "  $finding" }
    Write-Host ('Found {0} model version(s).' -f $findings.Count) -ForegroundColor Red
    exit 1
}

Write-Host ('Model versions OK: {0} shared file(s) name no model with a version number.' -f $files.Count)
exit 0
