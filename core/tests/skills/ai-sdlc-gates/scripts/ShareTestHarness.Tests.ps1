#requires -Version 7.4

Describe 'Test-InTestShare' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot 'ShareTestHarness.psm1') -Force
    }

    It 'runs every part when no share is set, as in a local run' {
        @(1..9 | Where-Object { Test-InTestShare -Part $_ -Shard '' }) | Should -Be @(1..9)
    }

    It 'gives share <Shard> the parts <Parts> of nine, so the shares together run each part once' -Tag '#186' -ForEach @(
        @{ Shard = '1/3'; Parts = @(1, 4, 7) }
        @{ Shard = '2/3'; Parts = @(2, 5, 8) }
        @{ Shard = '3/3'; Parts = @(3, 6, 9) }
    ) {
        @(1..9 | Where-Object { Test-InTestShare -Part $_ -Shard $Shard }) | Should -Be $Parts
    }

    It 'runs each part in exactly one of seven shares' -Tag '#186' {
        foreach ($part in 1..28) {
            @(1..7 | Where-Object { Test-InTestShare -Part $part -Shard "$_/7" }) | Should -HaveCount 1 -Because "part $part runs once"
        }
    }

    It 'numbers the parts in the order it is asked, when no part is given' -Tag '#186' {
        Import-Module (Join-Path $PSScriptRoot 'ShareTestHarness.psm1') -Force
        @(1..4 | ForEach-Object { Test-InTestShare -Shard '2/2' }) | Should -Be @($false, $true, $false, $true)
    }

    It 'throws on a share in another form, so a typing error cannot skip a part: <Shard>' -ForEach @(
        @{ Shard = '2' }
        @{ Shard = '0/3' }
        @{ Shard = '4/3' }
        @{ Shard = 'a/b' }
    ) {
        { Test-InTestShare -Part 1 -Shard $Shard } | Should -Throw '*AISDLC_TEST_SHARD*'
    }
}
