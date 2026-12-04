#Requires -Version 7
<#
.SYNOPSIS
    Says whether a change can affect a shared gate, so the pull request workflow runs the gate overlap
    test only then.

.DESCRIPTION
    GateOverlap.Tests.ps1 runs every shared gate on every known fault, which takes minutes. Its result
    can only change when a gate or what it reads changes. The owner chose to run it on a pull request
    only then, and on every push to main (#169). This script reads the files that the change touches
    since the merge base with -Base, deleted files included, and calls the overlap test needed when one is:

    - a gates.json, or aisdlc.json;
    - a script that a gates.json names, or a script whose file name a gate script names, such as a
      helper it dot-sources;
    - any other file than a .ps1 in the scripts folder of a skill whose gates.json lists a gate, such as
      a module or a data file;
    - the gate test harness: a GateOverlap* or GateContract* file under core/tests;
    - the pull request workflow, or this script.

    Exit codes: 0 the overlap test is needed, 3 it is not (no gate file changed), 2 git cannot read the
    change, so the workflow runs it anyway.

.PARAMETER RepoRoot
    The AI.SDLC clone. Defaults to the folder above this script.

.PARAMETER Base
    The ref the change is compared with, through the merge base, such as origin/main.

.EXAMPLE
    pwsh tools/Test-GateOverlapNeeded.ps1 -Base origin/main
#>
[CmdletBinding()]
param(
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path,
    [Parameter(Mandatory)][string]$Base
)

$ErrorActionPreference = 'Stop'

$changed = @(git -C $RepoRoot diff --name-only --no-renames "$Base...HEAD" 2>$null)
if ($LASTEXITCODE -ne 0) {
    Write-Host "git cannot read the change against $Base, so the gate overlap test runs."
    exit 2
}
$changed = @($changed | Where-Object { $_ } | ForEach-Object { $_.Replace('\', '/') })

# The skills whose gates.json lists a gate, and the scripts those gates run.
$gateFolders = [System.Collections.Generic.List[string]]::new()
$gateScripts = [System.Collections.Generic.List[string]]::new()
$manifests = @(Get-ChildItem -Path (Join-Path $RepoRoot 'core' '.apm' 'skills' '*' 'gates.json'), (Join-Path $RepoRoot 'packs' '*' '.apm' 'skills' '*' 'gates.json') -File -Force -ErrorAction SilentlyContinue)
foreach ($manifest in $manifests) {
    # A gates.json that does not parse lists no gate here; the change to it makes the overlap test run anyway.
    $entries = try { @((Get-Content -LiteralPath $manifest.FullName -Raw | ConvertFrom-Json -ErrorAction Stop).gates | Where-Object { $_ -and $_.script }) } catch { @() }
    if ($entries.Count -eq 0) { continue }
    $folder = [IO.Path]::GetRelativePath($RepoRoot, $manifest.DirectoryName).Replace('\', '/')
    $gateFolders.Add("$folder/scripts/")
    foreach ($entry in $entries) { $gateScripts.Add("$folder/$($entry.script)".Replace('\', '/')) }
}
$gateText = (@($gateScripts | Sort-Object -Unique | ForEach-Object { Join-Path $RepoRoot $_ } | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { [IO.File]::ReadAllText($_) }) -join "`n")

$reasons = foreach ($path in $changed) {
    $leaf = Split-Path -Leaf $path
    $inGateFolder = [bool]@($gateFolders | Where-Object { $path.StartsWith($_) })
    if ($leaf -eq 'gates.json' -or $path -eq 'aisdlc.json') { "$path lists gates" }
    elseif ($path -in $gateScripts) { "$path is a gate" }
    elseif ($path -match '^core/tests/skills/ai-sdlc-gates/scripts/Gate(Overlap|Contract)') { "$path is the gate test harness" }
    elseif ($path -in '.github/workflows/pr.yml', 'tools/Test-GateOverlapNeeded.ps1') { "$path decides how the overlap test runs" }
    elseif ($inGateFolder -and $leaf -notlike '*.ps1') { "$path sits beside the gates, which may read it" }
    elseif ($inGateFolder -and $gateText.Contains($leaf, [StringComparison]::OrdinalIgnoreCase)) { "$path is named by a gate" }
}
$reasons = @($reasons)
if ($reasons.Count -eq 0) {
    Write-Host "The change touches no gate file, so the gate overlap test does not run ($($changed.Count) file(s) against $Base)."
    exit 3
}
Write-Host 'The gate overlap test runs, because:'
foreach ($reason in $reasons) { Write-Host "  $reason" }
exit 0
