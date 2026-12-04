#Requires -Version 7
<#
.SYNOPSIS
    Rebases the current branch on main, fixes the conflicts in generated files, runs the generators and
    checks the changelog, so a waiting pull request is up to date in one command.

.DESCRIPTION
    When pull requests wait to merge one after another, each merge makes the next one rebase. Its own
    changelog line, the lock file and the sync manifest then conflict with what the merge brought. This
    script does that rebase:

    1. It refuses a working tree with changes to tracked files (exit 2), and fetches the base branch
       unless -NoFetch is set.
    2. It rebases the branch on the base. .gitattributes merges CHANGELOG.md with the union driver, so
       two lines added at the same place both stay and give no conflict.
    3. On a conflict only in generated files, it takes the side of the base and goes on: apm.lock.yaml,
       sync-manifest.json, skill-catalog.json, the gate list pages and the installed copies under
       .claude/skills and .claude/agents. On a conflict in any other file it stops, leaves the rebase in
       progress and names the files (exit 1). It never resolves a source file.
    4. It runs tools/Update-SkillCatalog.ps1, tools/Build-GateCatalog.ps1 and tools/Update-SyncManifest.ps1,
       then apm install twice (APM 0.31.0 writes the old version into the lock file on the first run).
       It commits what they change.
    5. It checks the changelog, because a union merge gives no warning: every line the branch adds sits
       under the newest heading, that heading has no release tag yet, no version heading appears twice,
       and the newest entry has the line "What a consumer does when it takes this release:" at most once.
       A problem gives exit 1 with a message; fix the entry and amend.

    It never pushes. Run the pre-flight next, then push with --force-with-lease.

.PARAMETER RepoRoot
    The AI.SDLC clone. Defaults to the folder above this script.

.PARAMETER Base
    The ref to rebase on. Defaults to origin/<github.trunk> from aisdlc.json (Get-AiSdlcMainBranch).

.PARAMETER NoFetch
    Do not fetch the base branch from origin first.

.PARAMETER GhCommand
    The gh command that reads the commits of a merged pull request. Defaults to gh. When the branch was
    built on another pull request that the base holds as a squash merge, the script leaves out the
    leading commits of the branch that match a commit of that pull request, by hash or by subject, and
    rebases with --onto. Without gh it replays every commit (#173).

.EXAMPLE
    pwsh tools/Update-PullRequestBranch.ps1

.EXAMPLE
    pwsh tools/Update-PullRequestBranch.ps1 -Base origin/main -NoFetch
#>
[CmdletBinding()]
param(
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path,
    [string]$Base,
    [switch]$NoFetch,
    [string]$GhCommand = 'gh'
)

$ErrorActionPreference = 'Stop'
$consumerLine = 'What a consumer does when it takes this release:'

# Takes the git arguments as $args, so an option such as -u never binds to a parameter of the function.
function Invoke-Git {
    $gitArgs = @($args)
    $out = @(& git -C $RepoRoot @gitArgs 2>&1 | ForEach-Object { "$_" })
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $out }
}

function Test-GeneratedPath {
    param([string]$Path)
    $leaf = Split-Path -Leaf $Path
    if ($Path -eq 'apm.lock.yaml' -or $Path -eq 'docs/gates.md') { return $true }
    if ($leaf -in 'sync-manifest.json', 'skill-catalog.json', 'gate-catalog.md') { return $true }
    return $Path.StartsWith('.claude/skills/') -or $Path.StartsWith('.claude/agents/')
}

function Test-RebaseInProgress {
    foreach ($name in 'rebase-merge', 'rebase-apply') {
        $path = (Invoke-Git rev-parse --git-path $name).Output | Select-Object -First 1
        if ($path -and (Test-Path -LiteralPath $(if ([IO.Path]::IsPathRooted($path)) { $path } else { Join-Path $RepoRoot $path }))) { return $true }
    }
    return $false
}

function Resolve-GeneratedConflict {
    # Returns the files that block the rebase, or nothing when it could go on.
    while (Test-RebaseInProgress) {
        $unmerged = @((Invoke-Git diff --name-only --diff-filter=U).Output | Where-Object { $_ } | Sort-Object -Unique)
        $blocking = @($unmerged | Where-Object { -not (Test-GeneratedPath $_) })
        if ($blocking.Count -gt 0) { return $blocking }
        foreach ($file in $unmerged) {
            if ((Invoke-Git checkout --ours -- $file).Code -ne 0) { Invoke-Git rm --quiet -- $file | Out-Null }
            else { Invoke-Git add -- $file | Out-Null }
        }
        if ($unmerged.Count -gt 0) { Write-Host "Took the $Base side of the generated file(s): $($unmerged -join ', ')." }
        $env:GIT_EDITOR = 'true'
        $continue = Invoke-Git rebase --continue
        if ($continue.Code -ne 0 -and (Invoke-Git diff --name-only --diff-filter=U).Output.Count -eq 0) {
            # The commit holds nothing after the fix, so it is left out.
            if ((Invoke-Git diff --cached --quiet).Code -eq 0) { Invoke-Git rebase --skip | Out-Null }
            else { return @('the rebase could not go on: ' + ($continue.Output -join ' ')) }
        }
    }
    return @()
}

function Get-SquashMergedCut {
    # A branch built on another pull request carries that pull request's commits. When it was
    # squash-merged, the base holds them as one new commit, and replaying them conflicts. This finds
    # the leading commits of the branch that belong to a merged pull request named "(#n)" on the base
    # since the merge base, by hash or by subject: the base can hold a rebased copy (#173).
    $mergeBase = @((Invoke-Git merge-base $Base HEAD).Output)[0]
    if (-not $mergeBase) { return $null }
    $numbers = @((Invoke-Git log --format=%s "$mergeBase..$Base").Output | ForEach-Object { if ($_ -match '\(#(\d+)\)\s*$') { $Matches[1] } } | Select-Object -Unique)
    if ($numbers.Count -eq 0) { return $null }
    if (-not (Get-Command $GhCommand -ErrorAction SilentlyContinue)) {
        Write-Host "$GhCommand is not on the PATH, so the rebase replays every commit of the branch."
        return $null
    }
    $known = @{}
    # GitHub cuts a long headline and ends it with an ellipsis, so such a headline matches by its start.
    $ellipsis = [string][char]0x2026
    $prefixes = [System.Collections.Generic.List[object]]::new()
    foreach ($number in $numbers) {
        # gh writes UTF-8; without this, Windows PowerShell reads the ellipsis of a cut headline as other characters.
        $savedEncoding = [Console]::OutputEncoding
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        try { $json = @(& $GhCommand pr view $number --json commits,state 2>$null) } catch { $global:LASTEXITCODE = 1; $json = @() }
        finally { [Console]::OutputEncoding = $savedEncoding }
        if ($LASTEXITCODE -ne 0 -or -not ($json -join '').Trim()) {
            Write-Host "gh could not read pull request #$number, so the rebase replays its commits if the branch holds them."
            continue
        }
        $pull = ($json -join "`n") | ConvertFrom-Json
        if ([string]$pull.state -ne 'MERGED') { continue }
        foreach ($commit in @($pull.commits)) {
            $known["oid:$($commit.oid)"] = $number
            $headline = [string]$commit.messageHeadline
            if ($headline.EndsWith($ellipsis)) { $prefixes.Add([pscustomobject]@{ Start = $headline.Substring(0, $headline.Length - 1); Pull = $number }) }
            else { $known["subject:$headline"] = $number }
        }
    }
    $cut = $null
    $pulls = [System.Collections.Generic.List[string]]::new()
    $count = 0
    foreach ($line in @((Invoke-Git log --reverse --format="%H%x09%s" "$mergeBase..HEAD").Output)) {
        $sha, $subject = $line -split "`t", 2
        $hit = if ($known.ContainsKey("oid:$sha")) { $known["oid:$sha"] }
        elseif ($known.ContainsKey("subject:$subject")) { $known["subject:$subject"] }
        else { @($prefixes | Where-Object { $_.Start -and $subject.StartsWith($_.Start, [StringComparison]::Ordinal) } | ForEach-Object Pull | Select-Object -First 1)[0] }
        if (-not $hit) { break }
        $cut = $sha
        $count++
        if (-not $pulls.Contains($hit)) { $pulls.Add($hit) }
    }
    if (-not $cut) { return $null }
    return [pscustomobject]@{ Cut = $cut; Count = $count; Pull = @($pulls) }
}

function Get-ChangelogProblem {
    # The checks that the union merge of CHANGELOG.md needs, on the lines the branch adds.
    $path = Join-Path $RepoRoot 'CHANGELOG.md'
    if (-not (Test-Path -LiteralPath $path)) { return @() }
    $diff = (Invoke-Git diff --unified=0 --no-color "$Base...HEAD" -- CHANGELOG.md).Output
    $added = [System.Collections.Generic.List[int]]::new()
    $line = 0
    foreach ($row in $diff) {
        if ($row -match '^@@ -\S+ \+(\d+)') { $line = [int]$Matches[1]; continue }
        if ($row.StartsWith('+++')) { continue }
        if ($row.StartsWith('+')) { $added.Add($line); $line++ }
    }
    if ($added.Count -eq 0) { return @() }
    $lines = @(Get-Content -LiteralPath $path)
    $headings = @(for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^## v(\d+\.\d+\.\d+)') { [pscustomobject]@{ Line = $i + 1; Version = $Matches[1] } } })
    $problems = [System.Collections.Generic.List[string]]::new()
    foreach ($group in @($headings | Group-Object Version | Where-Object Count -gt 1)) {
        $problems.Add("the heading v$($group.Name) appears $($group.Count) times; keep one and put its lines under it")
    }
    if ($headings.Count -eq 0) { return @($problems) }
    $newest = $headings[0]
    $end = if ($headings.Count -gt 1) { $headings[1].Line } else { $lines.Count + 1 }
    if ((Invoke-Git rev-parse --quiet --verify "refs/tags/v$($newest.Version)").Code -eq 0) {
        $problems.Add("v$($newest.Version) is already released (its tag exists), so the lines of this branch need a new heading above it")
    }
    $outside = @($added | Where-Object { $_ -le $newest.Line -or $_ -ge $end })
    if ($outside.Count -gt 0) { $problems.Add("the branch adds line(s) $($outside -join ', ') outside the newest entry v$($newest.Version); move them under it") }
    $steps = @($lines[($newest.Line)..($end - 2)] | Where-Object { $_.Trim() -eq $consumerLine })
    if ($steps.Count -gt 1) { $problems.Add("$consumerLine appears $($steps.Count) times in v$($newest.Version); keep one and put every step under it") }
    return @($problems)
}

if (-not $Base) {
    Import-Module (Join-Path $PSScriptRoot '..' 'core' '.apm' 'skills' 'ai-sdlc-gates' 'scripts' 'AiSdlcConfig.psm1') -Force
    $Base = Get-AiSdlcMainBranch -RepoRoot $RepoRoot
}
if (Test-RebaseInProgress) { Write-Host 'A rebase is already in progress. Finish it with git rebase --continue, or stop it with git rebase --abort, then run this again.' -ForegroundColor Yellow; exit 2 }
$dirty = @((Invoke-Git status --porcelain --untracked-files=no).Output | Where-Object { $_ })
if ($dirty.Count -gt 0) { Write-Host "The working tree has uncommitted changes to tracked files; commit or stash them first: $($dirty -join '; ')" -ForegroundColor Yellow; exit 2 }
$generators = @('Update-SkillCatalog.ps1', 'Build-GateCatalog.ps1', 'Update-SyncManifest.ps1' | ForEach-Object { Join-Path $RepoRoot 'tools' $_ })
$missing = @($generators | Where-Object { -not (Test-Path -LiteralPath $_) })
if ($missing.Count -gt 0) { Write-Host "A generator is missing: $($missing -join ', ')." -ForegroundColor Yellow; exit 2 }
if (-not (Get-Command apm -ErrorAction SilentlyContinue)) { Write-Host 'apm is not on the PATH. Install the pinned version: pwsh core/.apm/skills/ai-sdlc-gates/scripts/Install-Apm.ps1 -AddToPath.' -ForegroundColor Yellow; exit 2 }

if (-not $NoFetch -and $Base -match '^origin/(.+)$') {
    $fetch = Invoke-Git fetch --quiet origin $Matches[1]
    if ($fetch.Code -ne 0) { Write-Host "git fetch origin $($Matches[1]) failed: $($fetch.Output -join ' ')" -ForegroundColor Yellow; exit 2 }
}

Write-Host "Rebasing $((Invoke-Git rev-parse --abbrev-ref HEAD).Output[0]) on $Base..." -ForegroundColor Cyan
$squash = Get-SquashMergedCut
$rebase = if ($squash) {
    Write-Host "Skipping $($squash.Count) commit(s) that $($Base -replace '^origin/', '') holds as the squash merge of $(($squash.Pull | ForEach-Object { "#$_" }) -join ', ')."
    Invoke-Git rebase --onto $Base $squash.Cut
}
else { Invoke-Git rebase $Base }
if ($rebase.Code -ne 0 -and -not (Test-RebaseInProgress)) { Write-Host "git rebase $Base failed: $($rebase.Output -join ' ')" -ForegroundColor Red; exit 2 }
$blocking = @(Resolve-GeneratedConflict)
if ($blocking.Count -gt 0) {
    Write-Host "The rebase stops on a conflict in a file that is not generated: $($blocking -join ', ')." -ForegroundColor Red
    Write-Host 'Fix the conflict by hand, run git add and git rebase --continue, then run this script again to regenerate and check. Or stop with git rebase --abort.' -ForegroundColor Red
    exit 1
}

Write-Host 'Running the generators and apm install twice...' -ForegroundColor Cyan
foreach ($generator in $generators) {
    & pwsh -NoProfile -NonInteractive -File $generator -RepoRoot $RepoRoot 2>&1 | Write-Host
    if ($LASTEXITCODE -ne 0) { Write-Host "$(Split-Path -Leaf $generator) exited $LASTEXITCODE." -ForegroundColor Red; exit 1 }
}
Push-Location $RepoRoot
try {
    foreach ($round in 1, 2) {
        & apm install 2>&1 | Write-Host
        if ($LASTEXITCODE -ne 0) { Write-Host "apm install exited $LASTEXITCODE." -ForegroundColor Red; exit 1 }
    }
}
finally { Pop-Location }
# git add renormalises the line endings that apm install may change, so only real changes are staged.
# Only tracked files and new installed files under .claude/ are staged, never a scratch file of the person.
if ((Invoke-Git add -u).Code -ne 0 -or ((Test-Path -LiteralPath (Join-Path $RepoRoot .claude)) -and (Invoke-Git add -- .claude).Code -ne 0)) { Write-Host 'git add failed after the generators ran.' -ForegroundColor Red; exit 1 }
if ((Invoke-Git diff --cached --quiet).Code -ne 0) {
    $commit = Invoke-Git commit --quiet -m "Regenerate the generated files after the rebase on $Base"
    if ($commit.Code -ne 0) { Write-Host "git commit failed: $($commit.Output -join ' ')" -ForegroundColor Red; exit 1 }
    Write-Host 'Committed the regenerated files.'
}
else { Write-Host 'The generators changed nothing.' }

$problems = @(Get-ChangelogProblem)
if ($problems.Count -gt 0) {
    foreach ($problem in $problems) { Write-Host "CHANGELOG.md: $problem." -ForegroundColor Red }
    Write-Host 'Fix the changelog entry and amend the commit, then run the pre-flight.' -ForegroundColor Red
    exit 1
}
Write-Host "The branch is on $Base and up to date. Next: run the pre-flight, then push with --force-with-lease." -ForegroundColor Green
exit 0
