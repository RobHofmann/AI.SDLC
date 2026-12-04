#Requires -Version 7
<#
.SYNOPSIS
    Lists the reasons to run the routing evals of the test-skills skill before a release.

.DESCRIPTION
    The routing evals call a model, so a release runs them only when it changes how a skill is picked.
    Between two refs this script reports a skill that was added, removed or renamed, a skill whose
    description changed, and a change of config/skill-routing-prompts.txt. It reads only the source
    skills under core/.apm/skills and packs/*/.apm/skills, so a copy under .claude/skills never counts.
    A description counts as changed only when its words change; a reflow of the same words does not.
    A change in the body of a skill, or in any other file, is not a reason.

    With no reason it prints one line that the GitHub release can quote as the skip reason.

    Exit codes: 0 the report is printed, 2 a ref is unknown or git failed.

.PARAMETER From
    The older ref, usually the last release tag.

.PARAMETER To
    The newer ref. Defaults to HEAD.

.PARAMETER RepoRoot
    The AI.SDLC repository root. Defaults to the folder above this script.

.EXAMPLE
    pwsh tools/Get-RoutingEvalChanges.ps1 -From v2.4.0
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$From,
    [string]$To = 'HEAD',
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
)

Set-StrictMode -Version 3.0
$ErrorActionPreference = 'Stop'

$promptFile = 'config/skill-routing-prompts.txt'
$skillPattern = '^(?:core|packs/[^/]+)/\.apm/skills/([^/]+)/SKILL\.md$'

function Invoke-Git {
    param([string[]]$GitArguments)
    $out = git -C $RepoRoot -c core.quotepath=off @GitArguments 2>&1
    if (-not $? -or $LASTEXITCODE -ne 0) { throw "git $($GitArguments -join ' ') failed: $out" }
    return $out
}

# Same reading of the front matter as Get-FrontmatterDescription in Check-SkillHygiene.ps1, which is
# private to that gate. Folded, literal, quoted and plain values all end as one run of words, because
# only a change of the words can change how the model picks the skill.
function Get-SkillDescription {
    param([string]$Ref, [string]$Path)
    $lines = @(Invoke-Git -GitArguments @('show', "${Ref}:$Path") | ForEach-Object { "$_" })
    $dashes = @(0..($lines.Count - 1) | Where-Object { $lines[$_] -match '^---\s*$' })
    if ($dashes.Count -lt 2) { return '' }
    $front = $lines[($dashes[0] + 1)..($dashes[1] - 1)]
    for ($i = 0; $i -lt $front.Count; $i++) {
        if ($front[$i] -notmatch '^description:[ \t]*(.*)$') { continue }
        $parts = [System.Collections.Generic.List[string]]::new()
        if ($Matches[1] -notmatch '^[>|][-+]?\s*$') { $parts.Add($Matches[1].Trim().Trim('"', "'")) }
        for ($j = $i + 1; $j -lt $front.Count -and $front[$j] -notmatch '^\S'; $j++) { $parts.Add($front[$j]) }
        return (($parts -join ' ') -replace '\s+', ' ').Trim()
    }
    return ''
}

function Get-RoutingEvalReason {
    param([string]$From, [string]$To)
    foreach ($ref in @($From, $To)) {
        $null = Invoke-Git -GitArguments @('rev-parse', '--verify', '--quiet', "$ref^{commit}")
    }
    # Plain folders, no wildcard: PowerShell on Linux expands a wildcard argument of a native command
    # against the working folder, so git would get the files of the wrong repository. $skillPattern filters.
    $diff = Invoke-Git -GitArguments @('diff', '--name-status', '-M', $From, $To, '--', 'core', 'packs', $promptFile)

    $skills = [ordered]@{}
    $promptChanged = $false
    foreach ($line in @($diff | ForEach-Object { "$_" } | Where-Object { $_ })) {
        $cols = $line -split "`t"
        $status = $cols[0].Substring(0, 1)
        $path = $cols[-1]
        if ($path -eq $promptFile) { $promptChanged = $true; continue }
        if ($path -notmatch $skillPattern) { continue }
        $name = $Matches[1]
        switch ($status) {
            'A' { $skills[$name] = 'added' }
            'D' { $skills[$name] = 'removed' }
            'R' {
                $oldName = if ($cols[1] -match $skillPattern) { $Matches[1] } else { $name }
                if ($oldName -ne $name) { $skills["$oldName -> $name"] = 'renamed'; continue }
                $before = Get-SkillDescription -Ref $From -Path $cols[1]
                if ($before -ne (Get-SkillDescription -Ref $To -Path $path)) { $skills[$name] = 'description changed' }
            }
            'M' {
                if ((Get-SkillDescription -Ref $From -Path $path) -ne (Get-SkillDescription -Ref $To -Path $path)) { $skills[$name] = 'description changed' }
            }
            default { $skills[$name] = 'changed' }
        }
    }
    return [pscustomobject]@{ Skills = $skills; PromptChanged = $promptChanged }
}

try {
    $reasons = Get-RoutingEvalReason -From $From -To $To
}
catch {
    Write-Host "Could not check: $($_.Exception.Message)" -ForegroundColor Yellow
    Write-Host "FIX: Pass -From and -To as refs that exist in $RepoRoot, such as the last release tag." -ForegroundColor Yellow
    exit 2
}

if ($reasons.Skills.Count -eq 0 -and -not $reasons.PromptChanged) {
    Write-Host "No routing eval needed: since $From no skill was added, removed or renamed, no description changed, and the prompt set did not change."
    exit 0
}

Write-Host "Run the routing evals: a release since $From changed how a skill is picked."
foreach ($key in $reasons.Skills.Keys) { Write-Host ("  {0} - {1}" -f $key, $reasons.Skills[$key]) }
if ($reasons.PromptChanged) { Write-Host "The routing prompt set changed ($promptFile)." }
exit 0
