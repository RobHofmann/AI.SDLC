#requires -Version 7.4
Set-StrictMode -Version Latest

# The part counter of the test file that imported this module. Import-Module -Force starts it again.
$script:NextPart = 0

function Test-InTestShare {
    <#
    .SYNOPSIS
        Says whether a part of a test file runs in this share of the run.
    .DESCRIPTION
        tools/Invoke-PesterParallel.ps1 -SplitFile runs a slow test file in every share of a run and sets
        AISDLC_TEST_SHARD to <shard>/<shards>. The file numbers its parts, such as its contexts, from 1 in
        the order Pester finds them, and share k runs the parts k, k + n, k + 2n. So the shares together
        run each part once (#186). With no share every part runs, as in a local run. A value in another
        form throws, so a typing error cannot skip a part.
    .PARAMETER Part
        The number of the part, from 1. Leave it out to take the next number of the counter.
    .PARAMETER Shard
        The value of AISDLC_TEST_SHARD, such as 2/7, or empty for every part. Defaults to the variable.
    .EXAMPLE
        Context 'the secret scan' -Skip:(-not (Test-InTestShare)) { ... }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [int]$Part = 0,
        [AllowEmptyString()][string]$Shard = [string]$env:AISDLC_TEST_SHARD
    )

    if ($Part -le 0) {
        $script:NextPart++
        $Part = $script:NextPart
    }
    if (-not $Shard.Trim()) { return $true }
    if ($Shard.Trim() -notmatch '^(\d+)/(\d+)$' -or [int]$Matches[1] -lt 1 -or [int]$Matches[1] -gt [int]$Matches[2]) {
        throw "AISDLC_TEST_SHARD is '$Shard', but it must be <shard>/<shards>, such as 2/7, with the shard from 1 to the number of shards."
    }
    $index = [int]$Matches[1]
    $count = [int]$Matches[2]
    return ((($Part - 1) % $count) + 1) -eq $index
}

Export-ModuleMember -Function Test-InTestShare
