#Requires -Version 7
<#
.SYNOPSIS
    Says whether a passing pull request run of a workflow already tested this exact tree, so a run on a
    push to the main branch can skip the jobs that would test it again.

.DESCRIPTION
    A pull request that is up to date with the main branch merges to a commit whose tree is the tree its
    own pull request run tested. The run that the push to main starts would then test the same files a
    second time, and take runners from the next pull request. This script lists the recent passing
    pull_request runs of the workflow, reads the tree of each head commit, and compares it with -Tree.

    It writes tested=true or tested=false to -OutputFile, the GITHUB_OUTPUT file of a workflow step, and
    always exits 0. A run from a fork does not count, because a fork runs its own copy of the workflow.
    When gh cannot read the runs, it writes tested=false, so the whole run goes ahead.

    With -Step it also writes step=true or step=false. It says step=true only when such a run has a
    step whose name starts with -Step, and that step passed in every job that has it. A job can pass
    while it skips its main step, so a passing run alone does not prove that the step ran.

.PARAMETER Workflow
    The workflow file name, such as pr.yml.

.PARAMETER Tree
    The tree to look for. Defaults to the tree of HEAD in -RepoRoot.

.PARAMETER Repository
    Repository as owner/name. Defaults to GITHUB_REPOSITORY.

.PARAMETER RepoRoot
    The repository for the default -Tree. Defaults to the current folder.

.PARAMETER OutputFile
    The file that gets the tested=... line, usually GITHUB_OUTPUT. Without it the line is only printed.

.PARAMETER Step
    Optional. The start of a step name, such as "Gate overlap: share". The script then also writes
    step=true when a passing run of the same tree ran that step and it passed in every job that has it.

.PARAMETER Limit
    How many recent passing pull request runs to read. Defaults to 30.

.PARAMETER Invoker
    Test seam. A scriptblock that receives the gh argument array and returns gh stdout.

.EXAMPLE
    pwsh .claude/skills/github-pull-requests/scripts/Test-TreeTested.ps1 -Workflow pr.yml -OutputFile $env:GITHUB_OUTPUT
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Workflow,
    [string]$Tree,
    [string]$Repository = $env:GITHUB_REPOSITORY,
    [string]$RepoRoot = (Get-Location).Path,
    [string]$OutputFile,
    [string]$Step,
    [ValidateRange(1, 100)][int]$Limit = 30,
    [scriptblock]$Invoker
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'PullRequestDescription.psm1') -Force

function Write-Answer {
    param([bool]$Tested, [bool]$StepRan)
    $lines = @("tested=$($Tested.ToString().ToLowerInvariant())")
    if ($Step) { $lines += "step=$($StepRan.ToString().ToLowerInvariant())" }
    foreach ($line in $lines) {
        Write-Host $line
        if ($OutputFile) { Add-Content -LiteralPath $OutputFile -Value $line }
    }
}

function Test-StepPassed {
    param([object]$Run)
    $jobs = @((Invoke-GitHubCli -Arguments @('api', "repos/$Repository/actions/runs/$($Run.id)/jobs?per_page=100") -Invoker $Invoker | ConvertFrom-Json).jobs)
    $found = @(foreach ($job in $jobs) { @($job.steps) | Where-Object { [string]$_.name -like "$Step*" } })
    $found.Count -gt 0 -and @($found | Where-Object { [string]$_.conclusion -ne 'success' }).Count -eq 0
}

if (-not $Tree) {
    $Tree = "$(git -C $RepoRoot rev-parse 'HEAD^{tree}' 2>$null)".Trim()
    if ($LASTEXITCODE -ne 0 -or -not $Tree) { Write-Host 'git cannot read the tree of HEAD, so the whole run goes ahead.'; $global:LASTEXITCODE = 0; Write-Answer -Tested $false -StepRan $false; exit 0 }
}

$tested = $false
$stepRan = $false
try {
    $runs = @((Invoke-GitHubCli -Arguments @('api', "repos/$Repository/actions/workflows/$Workflow/runs?event=pull_request&status=success&per_page=$Limit") -Invoker $Invoker | ConvertFrom-Json).workflow_runs)
    foreach ($run in $runs) {
        if ([string]$run.head_repository.full_name -ne $Repository) { continue }
        $commit = Invoke-GitHubCli -Arguments @('api', "repos/$Repository/git/commits/$($run.head_sha)") -Invoker $Invoker | ConvertFrom-Json
        if ([string]$commit.tree.sha -ne $Tree) { continue }
        if (-not $tested) { Write-Host "Tree $Tree passed run $($run.id) of $Workflow on the pull request branch $($run.head_branch), so this run skips the jobs that would test it again." }
        $tested = $true
        if (-not $Step) { break }
        if (Test-StepPassed -Run $run) {
            Write-Host "Run $($run.id) ran the step '$Step' and it passed in every job, so this run skips it too."
            $stepRan = $true
            break
        }
        Write-Host "Run $($run.id) did not run the step '$Step' in every job, so this run still runs it."
    }
    if (-not $tested) { Write-Host "No passing pull request run of $Workflow in the last $Limit tested tree $Tree, so the whole run goes ahead." }
}
catch {
    Write-Host "gh could not read the runs of $($Workflow): $($_.Exception.Message). The whole run goes ahead."
    $tested = $false
    $stepRan = $false
}
Write-Answer -Tested $tested -StepRan $stepRan
exit 0
