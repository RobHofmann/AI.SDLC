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
    [ValidateRange(1, 100)][int]$Limit = 30,
    [scriptblock]$Invoker
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'PullRequestDescription.psm1') -Force

function Write-Answer {
    param([bool]$Tested)
    $line = "tested=$($Tested.ToString().ToLowerInvariant())"
    Write-Host $line
    if ($OutputFile) { Add-Content -LiteralPath $OutputFile -Value $line }
}

if (-not $Tree) {
    $Tree = "$(git -C $RepoRoot rev-parse 'HEAD^{tree}' 2>$null)".Trim()
    if ($LASTEXITCODE -ne 0 -or -not $Tree) { Write-Host 'git cannot read the tree of HEAD, so the whole run goes ahead.'; $global:LASTEXITCODE = 0; Write-Answer -Tested $false; exit 0 }
}

try {
    $runs = @((Invoke-GitHubCli -Arguments @('api', "repos/$Repository/actions/workflows/$Workflow/runs?event=pull_request&status=success&per_page=$Limit") -Invoker $Invoker | ConvertFrom-Json).workflow_runs)
    foreach ($run in $runs) {
        if ([string]$run.head_repository.full_name -ne $Repository) { continue }
        $commit = Invoke-GitHubCli -Arguments @('api', "repos/$Repository/git/commits/$($run.head_sha)") -Invoker $Invoker | ConvertFrom-Json
        if ([string]$commit.tree.sha -eq $Tree) {
            Write-Host "Tree $Tree passed run $($run.id) of $Workflow on the pull request branch $($run.head_branch), so this run skips the jobs that would test it again."
            Write-Answer -Tested $true
            exit 0
        }
    }
    Write-Host "No passing pull request run of $Workflow in the last $Limit tested tree $Tree, so the whole run goes ahead."
}
catch {
    Write-Host "gh could not read the runs of $($Workflow): $($_.Exception.Message). The whole run goes ahead."
}
Write-Answer -Tested $false
exit 0
