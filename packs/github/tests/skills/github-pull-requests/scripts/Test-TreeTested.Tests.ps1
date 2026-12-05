#requires -Version 7.4

BeforeAll { $script:ScriptFolder = $PSScriptRoot -replace '(?<=[\\/])tests(?=[\\/]skills[\\/][^\\/]+[\\/]scripts$)', '.apm' }

Describe 'Test-TreeTested' {
    BeforeAll {
        $script:Tool = Join-Path $script:ScriptFolder 'Test-TreeTested.ps1'

        # A fake gh: the runs of the workflow, and the tree of each head commit. The answers go into one
        # table that the closure reads, because the script analyzer does not see a parameter used inside it.
        function New-Invoker {
            param([object[]]$Runs, [hashtable]$Trees, [hashtable]$Jobs = @{}, [switch]$Fail)
            $fake = @{ Runs = $Runs; Trees = $Trees; Jobs = $Jobs; Fail = [bool]$Fail }
            {
                param($ghArgs)
                if ($fake.Fail) { throw 'gh: HTTP 401' }
                $line = $ghArgs -join ' '
                if ($line -match 'actions/workflows/pr\.yml/runs') { return (@{ workflow_runs = $fake.Runs } | ConvertTo-Json -Depth 5) }
                if ($line -match 'git/commits/(\w+)$') { return (@{ tree = @{ sha = $fake.Trees[$Matches[1]] } } | ConvertTo-Json) }
                if ($line -match 'actions/runs/(\d+)/jobs') { return (@{ jobs = @($fake.Jobs[[int]$Matches[1]]) } | ConvertTo-Json -Depth 6) }
                throw "unexpected gh call: $line"
            }.GetNewClosure()
        }

        function New-Run {
            param([string]$Sha, [string]$Repository = 'contoso/portal', [int]$Id = 7)
            @{ id = $Id; head_sha = $Sha; head_branch = "branch-$Id"; conclusion = 'success'; head_repository = @{ full_name = $Repository } }
        }

        # A job of a run, with the conclusion of its share step: success when it ran, skipped when the
        # decide step said the test was not needed.
        function Get-ShareJob {
            param([int]$Shard, [string]$Conclusion = 'success')
            @{ name = "Gate overlap $Shard/4"; conclusion = 'success'; steps = @(
                    @{ name = 'Gate overlap: decide whether the change can affect a gate'; conclusion = 'success' },
                    @{ name = "Gate overlap: share $Shard of 4 of the faults"; conclusion = $Conclusion }) }
        }

        function Invoke-Tool {
            param([scriptblock]$Invoker, [string]$Tree = ('a' * 40), [string]$Step)
            $output = Join-Path $TestDrive ([guid]::NewGuid().ToString('n') + '.txt')
            $stepArgs = if ($Step) { @{ Step = $Step } } else { @{} }
            $text = & $script:Tool -Repository 'contoso/portal' -Workflow 'pr.yml' -Tree $Tree -OutputFile $output -Invoker $Invoker @stepArgs *>&1 | Out-String
            [pscustomobject]@{ Code = $LASTEXITCODE; Output = $text; Lines = @(Get-Content -LiteralPath $output -ErrorAction SilentlyContinue) }
        }
    }

    It 'says tested=true when a passing pull request run tested the same tree' -Tag '#181' {
        $invoker = New-Invoker -Runs @((New-Run -Sha ('1' * 40) -Id 1), (New-Run -Sha ('2' * 40) -Id 2)) -Trees @{ ('1' * 40) = ('b' * 40); ('2' * 40) = ('a' * 40) }

        $r = Invoke-Tool -Invoker $invoker

        $r.Code | Should -Be 0
        $r.Lines | Should -Be @('tested=true')
        $r.Output | Should -Match 'run 2'
    }

    It 'says tested=false when no passing run tested the same tree' -Tag '#181' {
        $invoker = New-Invoker -Runs @(New-Run -Sha ('1' * 40)) -Trees @{ ('1' * 40) = ('b' * 40) }

        $r = Invoke-Tool -Invoker $invoker

        $r.Code | Should -Be 0
        $r.Lines | Should -Be @('tested=false')
    }

    It 'does not trust a run of a pull request from a fork, which runs its own copy of the workflow' -Tag '#181' {
        $invoker = New-Invoker -Runs @(New-Run -Sha ('1' * 40) -Repository 'someone/portal') -Trees @{ ('1' * 40) = ('a' * 40) }

        $r = Invoke-Tool -Invoker $invoker

        $r.Lines | Should -Be @('tested=false')
    }

    It 'says step=true when the run of the same tree ran the step and it passed in every job' -Tag '#183' {
        $jobs = @{ 2 = @((Get-ShareJob 1), (Get-ShareJob 2), @{ name = 'AI-SDLC gates'; conclusion = 'success'; steps = @(@{ name = 'Run gates'; conclusion = 'success' }) }) }
        $invoker = New-Invoker -Runs @(New-Run -Sha ('2' * 40) -Id 2) -Trees @{ ('2' * 40) = ('a' * 40) } -Jobs $jobs

        $r = Invoke-Tool -Invoker $invoker -Step 'Gate overlap: share'

        $r.Lines | Should -Be @('tested=true', 'step=true')
    }

    It 'says step=false when the run passed but skipped the step in a job, so main still runs it' -Tag '#183' {
        $jobs = @{ 2 = @((Get-ShareJob 1), (Get-ShareJob 2 -Conclusion 'skipped')) }
        $invoker = New-Invoker -Runs @(New-Run -Sha ('2' * 40) -Id 2) -Trees @{ ('2' * 40) = ('a' * 40) } -Jobs $jobs

        $r = Invoke-Tool -Invoker $invoker -Step 'Gate overlap: share'

        $r.Lines | Should -Be @('tested=true', 'step=false')
        $r.Output | Should -Match 'still runs it'
    }

    It 'looks at an older run of the same tree when the newest one skipped the step' -Tag '#183' {
        $jobs = @{ 3 = @(Get-ShareJob 1 -Conclusion 'skipped'); 2 = @(Get-ShareJob 1) }
        $invoker = New-Invoker -Runs @((New-Run -Sha ('3' * 40) -Id 3), (New-Run -Sha ('2' * 40) -Id 2)) -Trees @{ ('3' * 40) = ('a' * 40); ('2' * 40) = ('a' * 40) } -Jobs $jobs

        $r = Invoke-Tool -Invoker $invoker -Step 'Gate overlap: share'

        $r.Lines | Should -Be @('tested=true', 'step=true')
        $r.Output | Should -Match 'Run 2 ran the step'
    }

    It 'says step=false when no job has the step, so a renamed step cannot skip the test' -Tag '#183' {
        $invoker = New-Invoker -Runs @(New-Run -Sha ('2' * 40) -Id 2) -Trees @{ ('2' * 40) = ('a' * 40) } -Jobs @{ 2 = @(Get-ShareJob 1) }

        $r = Invoke-Tool -Invoker $invoker -Step 'Overlap share'

        $r.Lines | Should -Be @('tested=true', 'step=false')
    }

    It 'says step=false when no run tested the tree' -Tag '#183' {
        $invoker = New-Invoker -Runs @(New-Run -Sha ('1' * 40)) -Trees @{ ('1' * 40) = ('b' * 40) }

        $r = Invoke-Tool -Invoker $invoker -Step 'Gate overlap: share'

        $r.Lines | Should -Be @('tested=false', 'step=false')
    }

    It 'says tested=false and step=false when gh fails, so the whole run goes ahead' -Tag '#183' {
        $r = Invoke-Tool -Invoker (New-Invoker -Fail) -Step 'Gate overlap: share'

        $r.Lines | Should -Be @('tested=false', 'step=false')
    }

    It 'says tested=false, and why, when gh fails, so the whole run goes ahead' -Tag '#181' {
        $r = Invoke-Tool -Invoker (New-Invoker -Fail)

        $r.Code | Should -Be 0
        $r.Lines | Should -Be @('tested=false')
        $r.Output | Should -Match 'could not read'
    }
}
