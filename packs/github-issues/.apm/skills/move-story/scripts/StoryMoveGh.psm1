#requires -Version 7.4

<#
.SYNOPSIS
Small helpers that the scripts of move-story share. Check-CriteriaProof.ps1 of check-pr-contract uses them too.

.DESCRIPTION
Invoke-GitHubCli runs one gh command, or the test seam in its place. Get-StoryMoveSettings finds the
repository and the label name from the caller or from aisdlc.json. Get-StoryKeyList lists every issue a
pull request names as its story: in the branch, in the title and after a closing keyword in the body. A key
of the given repository comes back as #42, and a key of another one keeps its repository. The module lives in this skill
because the github pack, which has a similar helper, may not be installed.

.PARAMETER Arguments
For Invoke-GitHubCli: the gh argument array.

.PARAMETER Invoker
For Invoke-GitHubCli: a scriptblock that gets the argument array and returns gh stdout. When omitted,
the real gh CLI runs and a non-zero exit code throws.

.PARAMETER RepoRoot
For Get-StoryMoveSettings: the repository root that holds aisdlc.json. Defaults to the root found from
this module.

.PARAMETER Repository
For Get-StoryMoveSettings: the repository as owner/name. When empty, tracker.repository and then
github.repository of aisdlc.json are used.

.PARAMETER Label
For Get-StoryMoveSettings: the label name. When empty, tracker.inReviewLabel of aisdlc.json is used,
then in-review.

.PARAMETER Pr
For Get-StoryKeyList: the pull request, with headRefName, title and body.

.EXAMPLE
Invoke-GitHubCli -Arguments @('issue', 'view', '42', '--json', 'state')

.EXAMPLE
Get-StoryMoveSettings -Repository contoso/portal
#>

function Import-StoryConfigModule {
    $aiSdlcGates = Join-Path $PSScriptRoot '..' '..' 'ai-sdlc-gates' 'scripts'
    if (-not (Test-Path -LiteralPath $aiSdlcGates)) { $aiSdlcGates = Join-Path $PSScriptRoot '..' '..' '..' '..' '..' '..' 'core' '.apm' 'skills' 'ai-sdlc-gates' 'scripts' }
    Import-Module (Join-Path $aiSdlcGates 'AiSdlcConfig.psm1')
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

function Get-StoryMoveSettings {
    param(
        [string]$RepoRoot,
        [string]$Repository,
        [string]$Label
    )

    $tracker = $null
    $github = $null
    if (-not $Repository -or -not $Label) {
        Import-StoryConfigModule
        if (-not $RepoRoot) { $RepoRoot = Find-AiSdlcRepoRoot -StartPath $PSScriptRoot }
        $config = Get-AiSdlcConfig -RepoRoot $RepoRoot
        $tracker = $config.tracker
        $github = $config.github
    }

    if (-not $Repository -and $tracker -and $tracker['repository']) { $Repository = [string]$tracker['repository'] }
    if (-not $Repository -and $github -and $github['repository']) { $Repository = [string]$github['repository'] }
    if (-not $Label -and $tracker -and $tracker['inReviewLabel']) { $Label = [string]$tracker['inReviewLabel'] }
    if (-not $Label) { $Label = 'in-review' }

    return [pscustomobject]@{
        Repository = $Repository
        Label      = $Label
        RepoArgs   = if ($Repository) { @('--repo', $Repository) } else { @() }
    }
}

function Get-StoryKeyList {
    <#
    .SYNOPSIS
        Returns the key of each story a pull request names: in the branch, the title, a closing keyword of the
        body and the issues GitHub closes. A story of this repository is "#n".
    #>
    param([object]$Pr, [string]$Repository)

    Import-StoryConfigModule
    # GitHub closes an issue on a closing keyword only; a plain mention in the body names no story.
    $found = [System.Collections.Generic.List[string]]::new()
    $found.Add([string](Get-AiSdlcBranchStoryKey -Branch ([string]$Pr.headRefName)))
    $found.Add([string](Get-AiSdlcStoryKey -Text ([string]$Pr.title)))
    $closing = '(?<!\w)(?:fix(?:e[sd])?|close[sd]?|resolve[sd]?)\s*:?\s+(?<key>(?:[\w.-]+/[\w.-]+)?#\d+)\b'
    foreach ($match in [regex]::Matches([string]$Pr.body, $closing, 'IgnoreCase')) {
        $found.Add([string](Get-AiSdlcStoryKey -Text $match.Groups['key'].Value))
    }

    $keys = [System.Collections.Generic.List[string]]::new()
    foreach ($key in $found) {
        if (-not $key) { continue }
        $parts = [regex]::Match($key, '^(?<repo>[\w.-]+/[\w.-]+)?#(?<n>\d+)$')
        $normal = if ($parts.Groups['repo'].Success -and $parts.Groups['repo'].Value -ine $Repository) { $key } else { '#' + $parts.Groups['n'].Value }
        if (-not ($keys | Where-Object { $_ -ieq $normal })) { $keys.Add($normal) }
    }

    return $keys.ToArray()
}

Export-ModuleMember -Function Invoke-GitHubCli, Get-StoryMoveSettings, Get-StoryKeyList
