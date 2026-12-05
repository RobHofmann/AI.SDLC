#requires -Version 7.4

BeforeAll { $script:ScriptFolder = $PSScriptRoot -replace '(?<=[\\/])tests(?=[\\/]skills[\\/][^\\/]+[\\/]scripts$)', '.apm' }

Describe 'Test-TreeTested' {
    BeforeAll {
        $script:Tool = Join-Path $script:ScriptFolder 'Test-TreeTested.ps1'

        # A fake gh: the runs of the workflow, and the tree of each head commit.
        function New-Invoker {
            param([object[]]$Runs, [hashtable]$Trees, [switch]$Fail)
            {
                param($ghArgs)
                if ($Fail) { throw 'gh: HTTP 401' }
                $line = $ghArgs -join ' '
                if ($line -match 'actions/workflows/pr\.yml/runs') { return (@{ workflow_runs = $Runs } | ConvertTo-Json -Depth 5) }
                if ($line -match 'git/commits/(\w+)$') { return (@{ tree = @{ sha = $Trees[$Matches[1]] } } | ConvertTo-Json) }
                throw "unexpected gh call: $line"
            }.GetNewClosure()
        }

        function New-Run {
            param([string]$Sha, [string]$Repository = 'contoso/portal', [int]$Id = 7)
            @{ id = $Id; head_sha = $Sha; head_branch = "branch-$Id"; conclusion = 'success'; head_repository = @{ full_name = $Repository } }
        }

        function Invoke-Tool {
            param([scriptblock]$Invoker, [string]$Tree = ('a' * 40))
            $output = Join-Path $TestDrive ([guid]::NewGuid().ToString('n') + '.txt')
            $text = & $script:Tool -Repository 'contoso/portal' -Workflow 'pr.yml' -Tree $Tree -OutputFile $output -Invoker $Invoker *>&1 | Out-String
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

    It 'says tested=false, and why, when gh fails, so the whole run goes ahead' -Tag '#181' {
        $r = Invoke-Tool -Invoker (New-Invoker -Fail)

        $r.Code | Should -Be 0
        $r.Lines | Should -Be @('tested=false')
        $r.Output | Should -Match 'could not read'
    }
}
