#requires -Version 7.4

# One fault gives one message: each shared gate gets a known fault, and every shared gate runs on it.
# A second gate that the fault makes fail keeps the same rule, unless an allowed pair says why.
# The fixture, the faults and the allowed pairs are in GateOverlapTestHarness.psm1. With AISDLC_TEST_SHARD
# set, such as 2/4, the file seeds only the faults of that share (Select-OverlapShardFault). So the pull
# request build splits the slow matrix over its Pester jobs; the checks that need every fault read them all.

Describe 'One fault fails one shared gate' {
    BeforeDiscovery {
        Import-Module (Join-Path $PSScriptRoot 'GateContractTestHarness.psm1') -Force
        Import-Module (Join-Path $PSScriptRoot 'GateOverlapTestHarness.psm1') -Force
        $sourceRoot = Find-ContractSourceRoot -From $PSScriptRoot
        $skip = -not $sourceRoot
        $gates = if ($sourceRoot) { @(Get-ContractGate -SourceRoot $sourceRoot | Where-Object Source -ne 'repoGates' | ForEach-Object { @{ Key = $_.Key } }) } else { @() }
        $faults = @(Get-OverlapFault | ForEach-Object { @{ FaultId = $_.Id; Gate = $_.Gate } })
        $shardFaults = @(Select-OverlapShardFault -Faults @(Get-OverlapFault) -Shard ([string]$env:AISDLC_TEST_SHARD) | ForEach-Object { @{ FaultId = $_.Id; Gate = $_.Gate } })
    }

    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot 'GateContractTestHarness.psm1') -Force
        Import-Module (Join-Path $PSScriptRoot 'GateOverlapTestHarness.psm1') -Force
        $script:SourceRoot = Find-ContractSourceRoot -From $PSScriptRoot
        $script:Faults = @(Get-OverlapFault)
        $script:ShardFaults = @(Select-OverlapShardFault -Faults $script:Faults -Shard ([string]$env:AISDLC_TEST_SHARD))
        $script:AllowedPairs = @(Get-OverlapAllowedPair)
        $script:Gates = if ($script:SourceRoot) { @(Get-ContractGate -SourceRoot $script:SourceRoot | Where-Object Source -ne 'repoGates') } else { @() }
        $script:Work = Join-Path ([IO.Path]::GetTempPath()) ('gate-overlap-' + [guid]::NewGuid().ToString('n'))
        $script:Results = @()
        $script:Seeds = @()
        if ($script:SourceRoot) {
            $baseline = New-OverlapBaseline -Path (Join-Path $script:Work 'baseline') -SourceRoot $script:SourceRoot
            $fakeGh = New-OverlapFakeGh -Path (Join-Path $script:Work 'tools' 'gh.ps1')
            $matrix = Invoke-OverlapMatrix -Baseline $baseline -Work $script:Work -Gates $script:Gates -Faults $script:ShardFaults -FakeGh $fakeGh
            $script:Results = $matrix.Results
            $script:Seeds = $matrix.Seeds
        }
        $script:BaselineResults = @($script:Results | Where-Object Fault -eq '')

        function Get-FirstLine([string]$Text) { return (($Text.Trim() -split '\r?\n') | Where-Object { $_.Trim() } | Select-Object -First 2) -join ' / ' }
    }

    AfterAll {
        if ($script:Work) { Remove-Item -LiteralPath $script:Work -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It 'gives every shared gate its own key, so one fault belongs to one gate' -Tag '#143' -Skip:$skip {
        $keys = @($script:Gates | ForEach-Object Key)
        $keys.Count | Should -BeGreaterThan 30
        @($keys | Sort-Object -Unique).Count | Should -Be $keys.Count
    }

    It 'gives every fault its own id' -Tag '#143' {
        $ids = @($script:Faults | ForEach-Object Id)
        @($ids | Sort-Object -Unique).Count | Should -Be $ids.Count
    }

    It 'has a known fault for <Key>, so a new gate cannot skip the check' -Tag '#143' -ForEach $gates {
        @($script:Faults | Where-Object Gate -eq $Key) | Should -Not -BeNullOrEmpty -Because "add a fault for $Key to Get-OverlapFault in GateOverlapTestHarness.psm1"
    }

    It 'names a shared gate in the fault <FaultId>' -Tag '#143' -ForEach $faults -Skip:$skip {
        @($script:Gates | ForEach-Object Key) | Should -Contain $Gate -Because 'a fault names its gate by the key that Get-ContractGateKey makes'
    }

    It 'runs every shared gate once on the baseline and once on each fault of the share' -Tag '#143' -Skip:$skip {
        foreach ($target in @('') + @($script:ShardFaults | ForEach-Object Id)) {
            $keys = @($script:Results | Where-Object Fault -eq $target | ForEach-Object Key | Sort-Object)
            $keys | Should -Be @($script:Gates | ForEach-Object Key | Sort-Object) -Because "every gate runs on $(if ($target) { "the fault $target" } else { 'the baseline' })"
        }
    }

    It 'lets every shared gate pass or find nothing to check on the clean sample repository' -Tag '#143' -Skip:$skip {
        $toolGates = @($script:Faults | Where-Object { $_.Requires } | ForEach-Object Gate)
        $wrong = @($script:BaselineResults | Where-Object { $_.Code -notin 0, 3 -and -not ($_.Code -eq 2 -and $_.Key -in $toolGates) } | ForEach-Object { "$($_.Key) exits $($_.Code): $(Get-FirstLine $_.Output)" })
        $wrong | Should -BeNullOrEmpty -Because 'a gate that fails or cannot check on the baseline cannot show an overlap; only a missing tool may give exit 2'
    }

    Context 'for each known fault' {
        It 'seeds <FaultId> and fails <Gate> on it' -Tag '#143' -ForEach $shardFaults -Skip:$skip {
            $seed = $script:Seeds | Where-Object Fault -eq $FaultId
            $seed.Error | Should -BeNullOrEmpty -Because 'the seed of the fault must run'
            $fault = $script:Faults | Where-Object Id -eq $FaultId
            $target = $script:Results | Where-Object { $_.Fault -eq $FaultId -and $_.Key -eq $Gate }
            if ($target.Code -eq 2 -and $fault.Requires) {
                Set-ItResult -Skipped -Because "$Gate needs $($fault.Requires), which this machine lacks: $(Get-FirstLine $target.Output)"
                return
            }
            $target.Code | Should -Be 1 -Because "the fault $FaultId must fail its own gate, or it proves nothing: $(Get-FirstLine $target.Output)"
        }

        It 'fails no other gate on <FaultId>, unless an allowed pair says why' -Tag '#143' -ForEach $shardFaults -Skip:$skip {
            $fault = $script:Faults | Where-Object Id -eq $FaultId
            $finding = Get-OverlapFinding -Fault $fault -Results @($script:Results | Where-Object Fault -eq $FaultId) -BaselineResults $script:BaselineResults -AllowedPairs $script:AllowedPairs
            $finding.Messages | Should -BeNullOrEmpty -Because "one fault must fail one gate, but $FaultId also fails these; give one rule to one gate, or list the pair in Get-OverlapAllowedPair with its reason"
        }
    }

    It 'gives each allowed pair a known fault, a shared gate and a reason' -Tag '#143' -Skip:$skip {
        $problems = @(Test-OverlapAllowedPair -AllowedPairs $script:AllowedPairs -FaultIds @($script:Faults | ForEach-Object Id) -GateKeys @($script:Gates | ForEach-Object Key))
        $problems | Should -BeNullOrEmpty
    }

    It 'keeps no allowed pair that no longer fails' -Tag '#143' -Skip:$skip {
        $stale = foreach ($fault in $script:ShardFaults) {
            $finding = Get-OverlapFinding -Fault $fault -Results @($script:Results | Where-Object Fault -eq $fault.Id) -BaselineResults $script:BaselineResults -AllowedPairs $script:AllowedPairs
            foreach ($gate in $finding.Stale) { "$($fault.Id) and $gate" }
        }
        @($stale) | Should -BeNullOrEmpty -Because 'an allowed pair whose second gate no longer fails is out of date; remove it'
    }

    Context 'the overlap rule' {
        BeforeAll {
            $script:Sample = @{ Id = 'em-dash'; Gate = 'Check-DocEmDashes.ps1' }
        }

        It 'names each other gate that fails on the fault, with its first line' -Tag '#143' {
            $results = @(
                [pscustomobject]@{ Key = 'Check-DocEmDashes.ps1'; Code = 1; Output = 'em-dash found' }
                [pscustomobject]@{ Key = 'Check-DocReadingLevel.ps1'; Code = 1; Output = 'hard word found' }
                [pscustomobject]@{ Key = 'Check-DocRowContent.ps1 -FailOnFinding'; Code = 1; Output = 'empty row' }
                [pscustomobject]@{ Key = 'Check-DocsWiki.ps1 -Strict'; Code = 0; Output = 'ok' }
            )

            $finding = Get-OverlapFinding -Fault $script:Sample -Results $results

            $finding.NotAllowed | Should -Be @('Check-DocReadingLevel.ps1', 'Check-DocRowContent.ps1 -FailOnFinding')
            $finding.Messages | Should -Be @('Check-DocReadingLevel.ps1 exits 1: hard word found', 'Check-DocRowContent.ps1 -FailOnFinding exits 1: empty row')
        }

        It 'counts exit <Code> with exit <BaselineCode> on the baseline as a failure: <Expected>' -Tag '#143' -ForEach @(
            @{ Code = 0; BaselineCode = 0; Expected = $false }
            @{ Code = 3; BaselineCode = 0; Expected = $false }
            @{ Code = 1; BaselineCode = 0; Expected = $true }
            @{ Code = 2; BaselineCode = 0; Expected = $true }
            @{ Code = 2; BaselineCode = 3; Expected = $true }
            @{ Code = 2; BaselineCode = 2; Expected = $false }
            @{ Code = 255; BaselineCode = 0; Expected = $true }
        ) {
            Test-OverlapFailure -Code $Code -BaselineCode $BaselineCode | Should -Be $Expected
        }

        It 'reads the baseline code of the same gate, so a missing tool is no overlap' -Tag '#143' {
            $results = @(
                [pscustomobject]@{ Key = 'Check-DocEmDashes.ps1'; Code = 1; Output = '' }
                [pscustomobject]@{ Key = 'Test-GitleaksBaseline.ps1'; Code = 2; Output = 'gitleaks is missing' }
                [pscustomobject]@{ Key = 'Check-PrivateTerms.ps1'; Code = 2; Output = 'no list' }
            )
            $baseline = @(
                [pscustomobject]@{ Key = 'Test-GitleaksBaseline.ps1'; Code = 2 }
                [pscustomobject]@{ Key = 'Check-PrivateTerms.ps1'; Code = 0 }
            )

            (Get-OverlapFinding -Fault $script:Sample -Results $results -BaselineResults $baseline).NotAllowed | Should -Be @('Check-PrivateTerms.ps1')
        }

        It 'passes a pair that is listed with its reason' -Tag '#143' {
            $results = @(
                [pscustomobject]@{ Key = 'Check-DocEmDashes.ps1'; Code = 1; Output = '' }
                [pscustomobject]@{ Key = 'Check-DocReadingLevel.ps1'; Code = 1; Output = '' }
            )
            $pairs = @(@{ Fault = 'em-dash'; Gate = 'Check-DocReadingLevel.ps1'; Reason = 'Both read the same line.' })

            $finding = Get-OverlapFinding -Fault $script:Sample -Results $results -AllowedPairs $pairs

            $finding.NotAllowed | Should -BeNullOrEmpty
            $finding.Allowed | Should -Be @('Check-DocReadingLevel.ps1')
            $finding.Stale | Should -BeNullOrEmpty
        }

        It 'reports a listed pair whose second gate no longer fails as stale' -Tag '#143' {
            $results = @([pscustomobject]@{ Key = 'Check-DocEmDashes.ps1'; Code = 1; Output = '' })
            $pairs = @(@{ Fault = 'em-dash'; Gate = 'Check-DocReadingLevel.ps1'; Reason = 'Both read the same line.' })

            (Get-OverlapFinding -Fault $script:Sample -Results $results -AllowedPairs $pairs).Stale | Should -Be @('Check-DocReadingLevel.ps1')
        }

        It 'rejects an allowed pair with no reason, an unknown fault or an unknown gate' -Tag '#143' {
            $pairs = @(
                @{ Fault = 'em-dash'; Gate = 'Check-DocReadingLevel.ps1'; Reason = ' ' }
                @{ Fault = 'no-such-fault'; Gate = 'Check-DocReadingLevel.ps1'; Reason = 'A reason.' }
                @{ Fault = 'em-dash'; Gate = 'Check-Nothing.ps1'; Reason = 'A reason.' }
            )

            $problems = @(Test-OverlapAllowedPair -AllowedPairs $pairs -FaultIds 'em-dash' -GateKeys 'Check-DocEmDashes.ps1', 'Check-DocReadingLevel.ps1')

            $problems | Should -Be @(
                'the pair em-dash and Check-DocReadingLevel.ps1 gives no reason'
                'the pair no-such-fault and Check-DocReadingLevel.ps1 names no known fault'
                'the pair em-dash and Check-Nothing.ps1 names no shared gate'
            )
        }
    }

    Context 'Get-ContractGateKey' {
        It 'names the entry <Expected>' -Tag '#143' -ForEach @(
            @{ Arguments = $null; Expected = 'Check-A.ps1' }
            @{ Arguments = @{ Strict = $true }; Expected = 'Check-A.ps1 -Strict' }
            @{ Arguments = @{ Strict = $false }; Expected = 'Check-A.ps1' }
            @{ Arguments = @{ Rule = 'RoleId'; Check = $true }; Expected = 'Check-A.ps1 -Check -Rule RoleId' }
            @{ Arguments = @{ Path = @('docs', 'core') }; Expected = 'Check-A.ps1 -Path docs,core' }
        ) {
            Get-ContractGateKey -Leaf 'Check-A.ps1' -Arguments $Arguments | Should -Be $Expected
        }
    }

    Context 'Select-OverlapShardFault' {
        BeforeAll {
            $script:Ten = @(1..10 | ForEach-Object { @{ Id = "f$_"; Gate = 'Check-A.ps1' } })
        }

        It 'gives every fault to one share of <Shards>, so the shares together seed each fault once' -Tag '#165' -ForEach @(
            @{ Shards = 2 }, @{ Shards = 3 }, @{ Shards = 4 }
        ) {
            $parts = foreach ($share in 1..$Shards) { , @(Select-OverlapShardFault -Faults $script:Ten -Shard "$share/$Shards" | ForEach-Object Id) }

            $all = @($parts | ForEach-Object { $_ })
            @($all | Sort-Object) | Should -Be @($script:Ten.Id | Sort-Object)
            @($all | Sort-Object -Unique).Count | Should -Be $all.Count
            @($parts | Where-Object { $_.Count -eq 0 }) | Should -BeNullOrEmpty
        }

        It 'keeps every fault when no share is set' -Tag '#165' {
            @(Select-OverlapShardFault -Faults $script:Ten -Shard '' | ForEach-Object Id) | Should -Be $script:Ten.Id
        }

        It 'refuses the share <Shard>, so a wrong value cannot skip faults in silence' -Tag '#165' -ForEach @(
            @{ Shard = '5/4' }, @{ Shard = '0/4' }, @{ Shard = 'two' }, @{ Shard = '2' }
        ) {
            { Select-OverlapShardFault -Faults $script:Ten -Shard $Shard } | Should -Throw '*AISDLC_TEST_SHARD*'
        }
    }

    Context 'the whole run on stub gates' {
        BeforeAll {
            $script:StubWork = Join-Path ([IO.Path]::GetTempPath()) ('gate-overlap-stub-' + [guid]::NewGuid().ToString('n'))
            $stubs = Join-Path $script:StubWork 'stubs'
            New-Item -ItemType Directory -Path $stubs -Force | Out-Null
            $marker = "param([string]`$RepoRoot)`nif (Test-Path -LiteralPath (Join-Path `$RepoRoot 'marker.txt')) { '{0} found the marker'; exit 1 }`n'clean'; exit 0"
            Set-Content -LiteralPath (Join-Path $stubs 'Check-StubA.ps1') -Value $marker.Replace('{0}', 'A') -Encoding utf8
            Set-Content -LiteralPath (Join-Path $stubs 'Check-StubB.ps1') -Value $marker.Replace('{0}', 'B') -Encoding utf8
            Set-Content -LiteralPath (Join-Path $stubs 'Check-StubTitle.ps1') -Value "param([string]`$RepoRoot)`nif (`$env:PR_TITLE -eq 'A stub title for #1') { 'title seen'; exit 1 }`n'clean'; exit 0" -Encoding utf8
            Set-Content -LiteralPath (Join-Path $stubs 'Check-StubQuiet.ps1') -Value "param([string]`$RepoRoot)`n'nothing to check'; exit 3" -Encoding utf8
            $script:StubGates = @('Check-StubA.ps1', 'Check-StubB.ps1', 'Check-StubTitle.ps1', 'Check-StubQuiet.ps1' | ForEach-Object {
                    [pscustomobject]@{ Key = $_; Leaf = $_; Script = (Join-Path $stubs $_); Args = @{}; Requires = '' }
                })
            $script:StubFaults = @(
                @{ Id = 'marker'; Gate = 'Check-StubA.ps1'; Seed = { param($r) Write-OverlapFile -Root $r -Path 'marker.txt' -Text 'x' } }
                @{ Id = 'title'; Gate = 'Check-StubTitle.ps1'; Environment = @{ PR_TITLE = 'A stub title for #1' }; Seed = { param($r) Write-OverlapFile -Root $r -Path 'note.txt' -Text 'x' } }
            )
            $base = New-EmptyContractFixture -Path (Join-Path $script:StubWork 'baseline')
            & git -C $base add -A
            & git -C $base commit --quiet -m 'Start the stub fixture for #1'
            if ($LASTEXITCODE -ne 0) { throw 'git could not commit the stub baseline' }
            $script:Stub = Invoke-OverlapMatrix -Baseline $base -Work $script:StubWork -Gates $script:StubGates -Faults $script:StubFaults -FakeGh (Join-Path $stubs 'gh.ps1')
            $script:StubBaseline = @($script:Stub.Results | Where-Object Fault -eq '')
        }

        AfterAll {
            if ($script:StubWork) { Remove-Item -LiteralPath $script:StubWork -Recurse -Force -ErrorAction SilentlyContinue }
        }

        It 'runs each stub gate on the baseline and on each fault' -Tag '#143' {
            $script:Stub.Results.Count | Should -Be 12
            @($script:Stub.Seeds | Where-Object Error) | Should -BeNullOrEmpty
        }

        It 'names the second gate that the marker fault fails, with its output' -Tag '#143' {
            $finding = Get-OverlapFinding -Fault $script:StubFaults[0] -Results @($script:Stub.Results | Where-Object Fault -eq 'marker') -BaselineResults $script:StubBaseline

            $finding.NotAllowed | Should -Be @('Check-StubB.ps1')
            $finding.Messages | Should -Be @('Check-StubB.ps1 exits 1: B found the marker')
        }

        It 'passes the pull request variables of a fault to the gates, and only on that fault' -Tag '#143' {
            ($script:Stub.Results | Where-Object { $_.Fault -eq 'title' -and $_.Key -eq 'Check-StubTitle.ps1' }).Code | Should -Be 1
            ($script:Stub.Results | Where-Object { $_.Fault -eq 'marker' -and $_.Key -eq 'Check-StubTitle.ps1' }).Code | Should -Be 0
            (Get-OverlapFinding -Fault $script:StubFaults[1] -Results @($script:Stub.Results | Where-Object Fault -eq 'title') -BaselineResults $script:StubBaseline).NotAllowed | Should -BeNullOrEmpty
        }
    }
}
