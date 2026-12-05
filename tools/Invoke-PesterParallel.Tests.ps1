#requires -Version 7.4

Describe 'Invoke-PesterParallel' {
    BeforeAll {
        # These tests describe a local run. The pull request workflow sets GITHUB_ACTIONS, which turns on the
        # pipeline behaviour, so it is cleared here and put back after the file.
        $script:SavedGithubActions = $env:GITHUB_ACTIONS
        $env:GITHUB_ACTIONS = $null
        $script:Tool = Join-Path $PSScriptRoot 'Invoke-PesterParallel.ps1'
        Import-Module (Join-Path $PSScriptRoot '..' 'core' 'tests' 'skills' 'ai-sdlc-gates' 'scripts' 'DocToolTestHarness.psm1') -Force

        function New-TestTree {
            param([hashtable]$Files)
            $root = Join-Path ([System.IO.Path]::GetTempPath()) ('pester-parallel-' + [guid]::NewGuid().ToString('n'))
            foreach ($rel in $Files.Keys) {
                $full = Join-Path $root $rel
                New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force | Out-Null
                Set-Content -LiteralPath $full -Value $Files[$rel] -Encoding utf8NoBOM
            }
            return $root
        }

        function Invoke-Tool {
            param([string]$Root, [string[]]$Path, [switch]$Ci)
            $paths = ($Path | ForEach-Object { "'$_'" }) -join ', '
            $command = "& '$($script:Tool)' -RepoRoot '$Root' -Path $paths -ThrottleLimit 4 $(if ($Ci) { '-Ci' }); exit `$LASTEXITCODE"
            $out = & pwsh -NoProfile -Command $command 2>&1 | Out-String
            [pscustomobject]@{ Code = $LASTEXITCODE; Output = $out }
        }

        $script:Pass = "Describe 'p' { It 'passes' { 1 | Should -Be 1 } }"
        $script:Fail = "Describe 'f' { It 'fails on purpose' { 1 | Should -Be 2 } }"
    }

    AfterAll {
        $env:GITHUB_ACTIONS = $script:SavedGithubActions
        Get-ChildItem ([System.IO.Path]::GetTempPath()) -Filter 'pester-parallel-*' -Directory -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'passes and counts every test, also the ones under a hidden .apm folder' {
        $root = New-TestTree @{ 'a/one.Tests.ps1' = $script:Pass; 'a/.apm/skills/x/two.Tests.ps1' = $script:Pass }

        $r = Invoke-Tool -Root $root -Path 'a'

        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match 'Pester: 2 passed, 0 failed, 0 skipped, in 2 file\(s\)'
    }

    It 'fails and names the test that failed' {
        $root = New-TestTree @{ 'a/one.Tests.ps1' = $script:Pass; 'a/bad.Tests.ps1' = $script:Fail }

        $r = Invoke-Tool -Root $root -Path 'a'

        $r.Code | Should -Be 1
        $r.Output | Should -Match 'FAILED a/bad\.Tests\.ps1: f\.fails on purpose'
    }

    It 'runs each file in its own process, so a file that leans on another one fails' {
        $root = New-TestTree @{
            'a/1-loads.Tests.ps1' = "BeforeAll { function global:Get-Leaked { 'from another file' } }`nDescribe 'loads' { It 'loads' { Get-Leaked | Should -Be 'from another file' } }"
            'a/2-leans.Tests.ps1' = "Describe 'leans' { It 'uses what the other file loaded' { Get-Leaked | Should -Be 'from another file' } }"
        }

        $r = Invoke-Tool -Root $root -Path 'a'

        $r.Code | Should -Be 1
        $r.Output | Should -Match 'FAILED a/2-leans\.Tests\.ps1'
        $r.Output | Should -Not -Match 'FAILED a/1-loads\.Tests\.ps1'
    }

    It 'fails on a file that does not load, which Pester does not count as a failed test' {
        $root = New-TestTree @{ 'a/one.Tests.ps1' = $script:Pass; 'a/broken.Tests.ps1' = "Describe 'b' { It 'x' { " }

        $r = Invoke-Tool -Root $root -Path 'a'

        $r.Code | Should -Be 1
        $r.Output | Should -Match 'FAILED a/broken\.Tests\.ps1'
        $r.Output | Should -Match '1 of them could not run'
    }

    It 'fails when a setup block throws' {
        $root = New-TestTree @{ 'a/setup.Tests.ps1' = "Describe 's' { BeforeAll { throw 'setup broke' }; It 'x' { 1 | Should -Be 1 } }" }

        $r = Invoke-Tool -Root $root -Path 'a'

        $r.Code | Should -Be 1
        $r.Output | Should -Match 'setup broke'
    }

    It 'fails when a folder holds no test file, so a wrong path cannot pass in silence' {
        $root = New-TestTree @{ 'a/readme.md' = 'no tests here' }

        $r = Invoke-Tool -Root $root -Path 'a'

        $r.Code | Should -Be 1
        $r.Output | Should -Match 'No test file found under a'
    }

    It 'splits the files into shares that together run each file once' {
        $tree = @{}
        foreach ($n in 1..5) { $tree["a/t$n.Tests.ps1"] = "Describe 't$n' { It 'passes' { 1 | Should -Be 1 } }" }
        $root = New-TestTree $tree

        $counts = foreach ($share in 1..3) {
            $command = "& '$($script:Tool)' -RepoRoot '$root' -Path 'a' -ThrottleLimit 4 -Shards 3 -Shard $share; exit `$LASTEXITCODE"
            $out = & pwsh -NoProfile -Command $command 2>&1 | Out-String
            $LASTEXITCODE | Should -Be 0 -Because $out
            [int][regex]::Match($out, 'Pester: (\d+) passed').Groups[1].Value
        }

        $counts | Should -Be @(2, 2, 1)
        ($counts | Measure-Object -Sum).Sum | Should -Be 5
    }

    Context 'a file that splits its own work over the shares (-SplitFile)' {
        BeforeAll {
            function New-SplitTree {
                param([string]$Log)
                $logLine = "Add-Content -LiteralPath '$Log' -Value ('{0}={1}' -f (Split-Path -Leaf `$PSCommandPath), `$env:AISDLC_TEST_SHARD)"
                $tree = @{}
                foreach ($n in 'a', 'b', 'c', 'split') { $tree["t/$n.Tests.ps1"] = "Describe '$n' { It 'logs' { $logLine } }" }
                return New-TestTree $tree
            }

            function Invoke-Share {
                param([string]$Root, [string[]]$Extra)
                $arguments = (@("-RepoRoot '$Root'", "-Path 't'", '-ThrottleLimit 1') + $Extra) -join ' '
                $out = & pwsh -NoProfile -Command "& '$($script:Tool)' $arguments; exit `$LASTEXITCODE" 2>&1 | Out-String
                [pscustomobject]@{ Code = $LASTEXITCODE; Output = $out }
            }
        }

        It 'runs the split file in every share with AISDLC_TEST_SHARD set, and shares the other files out once each' -Tag '#165' {
            $log = Join-Path ([IO.Path]::GetTempPath()) ('pester-parallel-split-' + [guid]::NewGuid().ToString('n') + '.txt')
            $root = New-SplitTree -Log $log

            foreach ($share in 1, 2) {
                $r = Invoke-Share -Root $root -Extra @('-Shards 2', "-Shard $share", '-SplitFile split.Tests.ps1')
                $r.Code | Should -Be 0 -Because $r.Output
            }

            $lines = @(Get-Content -LiteralPath $log | Sort-Object)
            Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
            $lines | Should -Be @('a.Tests.ps1=', 'b.Tests.ps1=', 'c.Tests.ps1=', 'split.Tests.ps1=1/2', 'split.Tests.ps1=2/2')
        }

        It 'runs the split file once and without AISDLC_TEST_SHARD when the run has one share' -Tag '#165' {
            $log = Join-Path ([IO.Path]::GetTempPath()) ('pester-parallel-split-' + [guid]::NewGuid().ToString('n') + '.txt')
            $root = New-SplitTree -Log $log

            $r = Invoke-Share -Root $root -Extra @('-SplitFile split.Tests.ps1')

            $r.Code | Should -Be 0 -Because $r.Output
            $lines = @(Get-Content -LiteralPath $log | Sort-Object)
            Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
            $lines | Should -Be @('a.Tests.ps1=', 'b.Tests.ps1=', 'c.Tests.ps1=', 'split.Tests.ps1=')
        }

        It 'leaves out the files that -ExcludeFile names, and runs only those that -IncludeFile names' -Tag '#169' {
            $root = New-SplitTree -Log (Join-Path ([IO.Path]::GetTempPath()) 'unused.txt')
            $plan = {
                param([string[]]$Extra)
                $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments (@('-RepoRoot', $root, '-Path', 't', '-ListOnly') + $Extra)
                $run.ExitCode | Should -Be 0 -Because $run.Output
                @([regex]::Matches($run.Output, '(?m)^Would run: t/(\w+)\.Tests\.ps1') | ForEach-Object { $_.Groups[1].Value })
            }

            & $plan @('-ExcludeFile', 'split.Tests.ps1') | Should -Be @('a', 'b', 'c')
            & $plan @('-IncludeFile', 'split.Tests.ps1', '-Shards', '3', '-Shard', '2', '-SplitFile', 'split.Tests.ps1') | Should -Be @('split')
        }

        It 'plans the split file in every share and first, when no timing file knows it' -Tag '#165' {
            $root = New-SplitTree -Log (Join-Path ([IO.Path]::GetTempPath()) 'unused.txt')

            $plans = foreach ($share in 1, 2) {
                $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments @('-RepoRoot', $root, '-Path', 't', '-Shards', '2', '-Shard', "$share", '-SplitFile', 'split.Tests.ps1', '-ListOnly')
                $run.ExitCode | Should -Be 0 -Because $run.Output
                , @([regex]::Matches($run.Output, '(?m)^Would run: t/(\w+)\.Tests\.ps1') | ForEach-Object { $_.Groups[1].Value })
            }

            $plans[0] | Should -Be @('split', 'a', 'c')
            $plans[1] | Should -Be @('split', 'b')
        }
    }

    Context 'the order of the files' {
        BeforeAll {
            function New-OrderTree {
                $log = Join-Path ([System.IO.Path]::GetTempPath()) ('pester-parallel-order-' + [guid]::NewGuid().ToString('n') + '.txt')
                $tree = @{}
                foreach ($n in 'a', 'b', 'c') {
                    $tree["t/$n.Tests.ps1"] = "Describe '$n' { It 'logs' { Add-Content -LiteralPath '$log' -Value '$n' } }"
                }
                return [pscustomobject]@{ Root = (New-TestTree $tree); Log = $log }
            }

            function Invoke-Ordered {
                param($Tree)
                $command = "& '$($script:Tool)' -RepoRoot '$($Tree.Root)' -Path 't' -ThrottleLimit 1; exit `$LASTEXITCODE"
                $out = & pwsh -NoProfile -Command $command 2>&1 | Out-String
                $code = $LASTEXITCODE
                $order = if (Test-Path -LiteralPath $Tree.Log) { @(Get-Content -LiteralPath $Tree.Log) } else { @() }
                Remove-Item -LiteralPath $Tree.Log -ErrorAction SilentlyContinue
                [pscustomobject]@{ Code = $code; Output = $out; Order = $order }
            }

            function Get-Plan {
                param($Tree, [string[]]$Extra = @())
                $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments (@('-RepoRoot', $Tree.Root, '-Path', 't', '-ListOnly') + $Extra)
                $order = @([regex]::Matches($run.Output, '(?m)^Would run: t/(\w)\.Tests\.ps1') | ForEach-Object { $_.Groups[1].Value })
                [pscustomobject]@{ Code = $run.ExitCode; Output = $run.Output; Order = $order }
            }

            function Set-Times {
                param($Tree, [hashtable]$Times)
                $file = Join-Path $Tree.Root 'temp' 'pester-times.json'
                New-Item -ItemType Directory -Path (Split-Path $file -Parent) -Force | Out-Null
                $Times | ConvertTo-Json | Set-Content -LiteralPath $file
                return $file
            }
        }

        It 'starts the files in the order it plans, writes the time of each file, and keeps the times of files it did not run' {
            $tree = New-OrderTree
            $file = Set-Times -Tree $tree -Times @{ 't/c.Tests.ps1' = 9; 'other/x.Tests.ps1' = 4 }

            $r = Invoke-Ordered -Tree $tree

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Order | Should -Be @('a', 'b', 'c')
            $times = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
            @($times.Keys | Sort-Object) | Should -Be @('other/x.Tests.ps1', 't/a.Tests.ps1', 't/b.Tests.ps1', 't/c.Tests.ps1')
            $times['other/x.Tests.ps1'] | Should -Be 4
            $times['t/a.Tests.ps1'] | Should -BeGreaterThan 0
        }

        It 'plans the files in alphabetical order without a timing file' {
            (Get-Plan -Tree (New-OrderTree)).Order | Should -Be @('a', 'b', 'c')
        }

        It 'starts the slowest file of the last run first, a file the timing file does not list before the known ones, and keeps the times of files it did not run' {
            $tree = New-OrderTree
            Set-Times -Tree $tree -Times @{ 't/a.Tests.ps1' = 1.5; 't/c.Tests.ps1' = 9 } | Out-Null

            $r = Get-Plan -Tree $tree

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Order | Should -Be @('b', 'c', 'a')
        }

        It 'runs in alphabetical order and does not fail when the timing file cannot be read' {
            $tree = New-OrderTree
            $file = Join-Path $tree.Root 'temp' 'pester-times.json'
            New-Item -ItemType Directory -Path (Split-Path $file -Parent) -Force | Out-Null
            Set-Content -LiteralPath $file -Value 'not json {'

            $r = Get-Plan -Tree $tree

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Order | Should -Be @('a', 'b', 'c')
            $r.Output | Should -Match 'pester-times\.json'
        }

        It 'cuts the shares from the alphabetical list when a timing file is present, so the shares still run each file once' {
            $tree = New-OrderTree
            Set-Times -Tree $tree -Times @{ 't/a.Tests.ps1' = 1; 't/b.Tests.ps1' = 2; 't/c.Tests.ps1' = 3 } | Out-Null

            $first = Get-Plan -Tree $tree -Extra @('-Shards', '2', '-Shard', '1')
            $second = Get-Plan -Tree $tree -Extra @('-Shards', '2', '-Shard', '2')

            $first.Order | Should -Be @('c', 'a') -Because 'share 1 holds the first and third file of the alphabetical list, slowest first'
            $second.Order | Should -Be @('b')
        }

        Context 'a weight list that deals the files to the shares (#175)' {
            BeforeAll {
                function Set-Weights {
                    param($Tree, [hashtable]$Seconds, [double]$Default = 10)
                    $file = Join-Path $Tree.Root 'weights.json'
                    @{ defaultSeconds = $Default; seconds = $Seconds } | ConvertTo-Json | Set-Content -LiteralPath $file
                    return $file
                }

                function Get-Shares {
                    param($Tree, [string]$WeightFile, [int]$Shards = 2)
                    foreach ($share in 1..$Shards) {
                        , @((Get-Plan -Tree $Tree -Extra @('-Shards', "$Shards", '-Shard', "$share", '-WeightFile', $WeightFile)).Order | Sort-Object)
                    }
                }
            }

            It 'puts the two heaviest files in different shares, where every n-th file would put them together' -Tag '#175' {
                $tree = New-OrderTree
                $weights = Set-Weights -Tree $tree -Seconds @{ 't/a.Tests.ps1' = 90; 't/c.Tests.ps1' = 80 } -Default 5

                $shares = Get-Shares -Tree $tree -WeightFile $weights

                $shares[0] | Should -Be @('a')
                $shares[1] | Should -Be @('b', 'c')
            }

            It 'runs each file once over the shares, also when the list names a file that does not exist' -Tag '#175' {
                $tree = New-OrderTree
                $weights = Set-Weights -Tree $tree -Seconds @{ 't/b.Tests.ps1' = 50; 't/gone.Tests.ps1' = 99 }

                $shares = Get-Shares -Tree $tree -WeightFile $weights -Shards 3

                @($shares | ForEach-Object { $_ } | Sort-Object) | Should -Be @('a', 'b', 'c')
                @($shares | Where-Object { $_.Count -eq 0 }) | Should -BeNullOrEmpty
            }

            It 'deals the same shares as every n-th file when no file has a weight' -Tag '#175' {
                $tree = New-OrderTree
                $weights = Set-Weights -Tree $tree -Seconds @{}

                $shares = Get-Shares -Tree $tree -WeightFile $weights

                $shares[0] | Should -Be @('a', 'c')
                $shares[1] | Should -Be @('b')
            }

            It 'keeps the shares of every n-th file, with a note, when the weight list cannot be read' -Tag '#175' {
                $tree = New-OrderTree
                $weights = Join-Path $tree.Root 'weights.json'
                Set-Content -LiteralPath $weights -Value 'not json {'

                $plan = Get-Plan -Tree $tree -Extra @('-Shards', '2', '-Shard', '1', '-WeightFile', $weights)

                $plan.Code | Should -Be 0 -Because $plan.Output
                @($plan.Order | Sort-Object) | Should -Be @('a', 'c')
                $plan.Output | Should -Match 'weights\.json'
            }
        }
    }

    It 'gives the test processes of one run their own temp folder, and removes it after the run' {
        $log = Join-Path ([System.IO.Path]::GetTempPath()) ('pester-parallel-temp-' + [guid]::NewGuid().ToString('n') + '.txt')
        $root = New-TestTree @{ 'a/temp.Tests.ps1' = "Describe 't' { It 'logs' { Set-Content -LiteralPath '$log' -Value ([IO.Path]::GetTempPath()) } }" }

        $r = Invoke-Tool -Root $root -Path 'a'

        $r.Code | Should -Be 0 -Because $r.Output
        $runTemp = (Get-Content -LiteralPath $log).Trim()
        Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
        $runTemp | Should -Not -Be ([System.IO.Path]::GetTempPath())
        $runTemp | Should -Match 'pester-run-'
        Test-Path -LiteralPath $runTemp | Should -BeFalse
    }

    Context 'only the tests of the changed files, with -Changed' {
        BeforeAll {
            function New-ChangedTree {
                $root = New-TestTree @{
                    'a/Get-One.ps1'       = "'one'"
                    'a/Get-One.Tests.ps1' = "Describe 'one' { It 'one' { 1 | Should -Be 1 } }"
                    'a/Get-Two.ps1'       = "'two'"
                    'a/Get-Two.Tests.ps1' = "Describe 'two' { It 'two' { 1 | Should -Be 1 } }"
                    'a/No-Test.ps1'       = "'none'"
                    'a/notes.md'          = '# notes'
                }
                git -C $root init --quiet
                git -C $root config --local user.email probe@example.invalid
                git -C $root config --local user.name probe
                git -C $root add -A
                git -C $root commit --quiet -m base --no-verify
                return $root
            }

            function Invoke-Changed {
                param([string]$Root)
                $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments @('-RepoRoot', $Root, '-Path', 'a', '-Changed', '-Base', 'HEAD', '-ListOnly')
                [pscustomobject]@{ Code = $run.ExitCode; Output = $run.Output; Files = @([regex]::Matches($run.Output, '(?m)^Would run: (\S+)') | ForEach-Object { $_.Groups[1].Value }) }
            }
        }

        It 'runs only the test file next to a changed script' {
            $root = New-ChangedTree
            Add-Content -LiteralPath (Join-Path $root 'a' 'Get-One.ps1') -Value "'more'"

            $r = Invoke-Changed -Root $root

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Files | Should -Be @('a/Get-One.Tests.ps1')
        }

        Context 'a change that the local run does not follow in full (#181)' {
            BeforeAll {
                # A weight file whose sample is a/Get-Two.Tests.ps1, so a narrow run shows which files it adds.
                function Invoke-Narrow {
                    param([string]$Root, [string[]]$Extra = @())
                    $weights = Join-Path $Root 'weights.json'
                    Set-Content -LiteralPath $weights -Value '{ "defaultSeconds": 10, "seconds": {}, "sample": [ "a/Get-Two.Tests.ps1", "a/gone.Tests.ps1" ] }'
                    $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments (@('-RepoRoot', $Root, '-Path', 'a', '-Changed', '-Base', 'HEAD', '-ListOnly', '-WeightFile', $weights) + $Extra)
                    [pscustomobject]@{ Code = $run.ExitCode; Output = $run.Output; Files = @([regex]::Matches($run.Output, '(?m)^Would run: (\S+)') | ForEach-Object { $_.Groups[1].Value }) }
                }
            }

            It 'runs the sample, not every file, when a changed script has no test file next to it' -Tag '#181' {
                $root = New-ChangedTree
                Add-Content -LiteralPath (Join-Path $root 'a' 'No-Test.ps1') -Value "'more'"

                $r = Invoke-Narrow -Root $root

                $r.Code | Should -Be 0 -Because $r.Output
                $r.Output | Should -Match 'a/No-Test\.ps1 has no test file next to it'
                $r.Output | Should -Match 'The pull request build runs every test file'
                $r.Files | Should -Be @('a/Get-Two.Tests.ps1') -Because 'a sample file that does not exist is left out'
            }

            It 'runs the direct tests and the sample, not every file, when the test runner changes' -Tag '#181' {
                $root = New-ChangedTree
                Set-Content -LiteralPath (Join-Path $root 'a' 'Invoke-PesterParallel.ps1') -Value "'runner'"
                Add-Content -LiteralPath (Join-Path $root 'a' 'Get-One.ps1') -Value "'more'"

                $r = Invoke-Narrow -Root $root

                $r.Code | Should -Be 0 -Because $r.Output
                $r.Output | Should -Match 'Invoke-PesterParallel\.ps1 is the test runner'
                $r.Files | Should -Be @('a/Get-One.Tests.ps1', 'a/Get-Two.Tests.ps1')
            }

            It 'runs the direct tests and the sample when a change reaches more files than -MaxReach' -Tag '#181' {
                $root = New-ChangedTree
                Set-Content -LiteralPath (Join-Path $root 'a' 'Shared.psm1') -Value "function Get-Shared { 'x' }"
                Set-Content -LiteralPath (Join-Path $root 'a' 'Get-One.ps1') -Value "Import-Module (Join-Path `$PSScriptRoot 'Shared.psm1')"
                Set-Content -LiteralPath (Join-Path $root 'a' 'Get-Three.ps1') -Value "Import-Module (Join-Path `$PSScriptRoot 'Shared.psm1')"
                Set-Content -LiteralPath (Join-Path $root 'a' 'Get-Three.Tests.ps1') -Value "Describe 'three' { It 'three' { 1 | Should -Be 1 } }"
                git -C $root add -A
                git -C $root commit --quiet -m readers --no-verify
                Add-Content -LiteralPath (Join-Path $root 'a' 'Shared.psm1') -Value "# changed"

                $wide = Invoke-Narrow -Root $root -Extra @('-MaxReach', '1')
                $narrow = Invoke-Narrow -Root $root

                $wide.Output | Should -Match 'the change reaches 2 test files, more than -MaxReach 1'
                $wide.Files | Should -Be @('a/Get-Two.Tests.ps1')
                $narrow.Files | Should -Be @('a/Get-One.Tests.ps1', 'a/Get-Three.Tests.ps1') -Because 'below the limit the readers still run'
            }
        }

        It 'compares with origin/<github.trunk> from aisdlc.json when -Base is not given' -Tag '#90' {
            $root = New-ChangedTree
            Set-Content -LiteralPath (Join-Path $root 'aisdlc.json') -Value '{ "github": { "trunk": "develop" } }'
            git -C $root add -A
            git -C $root commit --quiet -m config --no-verify
            git -C $root update-ref refs/remotes/origin/develop HEAD
            Add-Content -LiteralPath (Join-Path $root 'a' 'Get-Two.ps1') -Value "'more'"

            $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments @('-RepoRoot', $root, '-Path', 'a', '-Changed', '-ListOnly')

            $run.ExitCode | Should -Be 0 -Because $run.Output
            $run.Output | Should -Match 'against origin/develop'
            $run.Output | Should -Match 'Would run: a/Get-Two\.Tests\.ps1'
        }

        It 'runs no test and passes when only files that are not scripts changed' {
            $root = New-ChangedTree
            Add-Content -LiteralPath (Join-Path $root 'a' 'notes.md') -Value 'more'

            $r = Invoke-Changed -Root $root

            $r.Code | Should -Be 3 -Because $r.Output
            $r.Output | Should -Match 'Not applicable: no changed script'
        }
    }

    Context 'the tests that a changed module or data file reaches, with -Changed (#93)' {
        BeforeAll {
            function New-ReachTree {
                $root = New-TestTree @{
                    'a/Helper.psm1'         = "function Get-X { 1 }"
                    'a/Wrapper.psm1'        = "Import-Module (Join-Path `$PSScriptRoot 'Helper.psm1')"
                    'a/Use-Wrapper.ps1'     = "Import-Module (Join-Path `$PSScriptRoot 'Wrapper.psm1')"
                    'a/Use-Wrapper.Tests.ps1' = "Describe 'w' { It 'w' { 1 | Should -Be 1 } }"
                    'a/Read-Data.ps1'       = "Get-Content (Join-Path `$PSScriptRoot 'rules.json')"
                    'a/Read-Data.Tests.ps1' = "Describe 'd' { It 'd' { 1 | Should -Be 1 } }"
                    'a/Other.ps1'           = "'other'"
                    'a/Other.Tests.ps1'     = "Describe 'o' { It 'o' { 1 | Should -Be 1 } }"
                    'a/rules.json'          = '{}'
                    'a/apm.yml'             = "name: a`nversion: 1.0.0`n"
                }
                git -C $root init --quiet
                git -C $root config --local user.email probe@example.invalid
                git -C $root config --local user.name probe
                git -C $root add -A
                git -C $root commit --quiet -m base --no-verify
                return $root
            }

            function Invoke-Reach {
                param([string]$Root, [string[]]$Extra = @('-Changed'))
                $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments (@('-RepoRoot', $Root, '-Path', 'a', '-Base', 'HEAD', '-ListOnly') + $Extra)
                [pscustomobject]@{ Code = $run.ExitCode; Output = $run.Output; Files = @([regex]::Matches($run.Output, '(?m)^Would run: (\S+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object) }
            }
        }

        It 'follows a changed module through the modules and scripts that import it, to their tests' -Tag '#93' {
            $root = New-ReachTree
            Add-Content -LiteralPath (Join-Path $root 'a' 'Helper.psm1') -Value '# more'

            $r = Invoke-Reach -Root $root

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Files | Should -Be @('a/Use-Wrapper.Tests.ps1')
        }

        It 'runs the tests of the scripts that name a changed data file' -Tag '#93' {
            $root = New-ReachTree
            Set-Content -LiteralPath (Join-Path $root 'a' 'rules.json') -Value '{ "x": 1 }'

            $r = Invoke-Reach -Root $root

            $r.Files | Should -Be @('a/Read-Data.Tests.ps1')
        }

        It 'runs no test and exits 3 for a page or an apm.yml that changes only its version' -Tag '#93' {
            $root = New-ReachTree
            Set-Content -LiteralPath (Join-Path $root 'a' 'apm.yml') -Value "name: a`nversion: 1.0.1`n"
            Set-Content -LiteralPath (Join-Path $root 'a' 'notes.md') -Value '# notes'

            $r = Invoke-Reach -Root $root

            $r.Code | Should -Be 3 -Because $r.Output
        }

        It 'runs every test file with -ChangedOutsideCi in GitHub Actions, and the reached ones outside it' -Tag '#93' {
            $root = New-ReachTree
            Add-Content -LiteralPath (Join-Path $root 'a' 'Other.ps1') -Value "'more'"

            $local = Invoke-Reach -Root $root -Extra @('-ChangedOutsideCi')
            $saved = $env:GITHUB_ACTIONS; $env:GITHUB_ACTIONS = 'true'
            try { $ci = Invoke-Reach -Root $root -Extra @('-ChangedOutsideCi') }
            finally { $env:GITHUB_ACTIONS = $saved }

            $local.Files | Should -Be @('a/Other.Tests.ps1')
            $ci.Files | Should -HaveCount 3
        }
    }

    Context 'the test files of changed scripts under .apm, with -Changed (#45)' {
        BeforeAll {
            function New-MirrorTree {
                $root = New-TestTree @{
                    'core/.apm/skills/x/scripts/Get-One.ps1'        = "'one'"
                    'core/tests/skills/x/scripts/Get-One.Tests.ps1' = "Describe 'one' { It 'one' { 1 | Should -Be 1 } }"
                    'core/.apm/skills/x/scripts/Get-Two.ps1'        = "'two'"
                    'core/tests/skills/x/scripts/Get-Two.Tests.ps1' = "Describe 'two' { It 'two' { 1 | Should -Be 1 } }"
                    'core/.apm/skills/x/scripts/No-Test.ps1'        = "'none'"
                    'tools/Get-Tool.ps1'                            = "'tool'"
                    'tools/Get-Tool.Tests.ps1'                      = "Describe 'tool' { It 'tool' { 1 | Should -Be 1 } }"
                }
                git -C $root init --quiet
                git -C $root config --local user.email probe@example.invalid
                git -C $root config --local user.name probe
                git -C $root add -A
                git -C $root commit --quiet -m base --no-verify
                return $root
            }

            function Invoke-MirrorChanged {
                param([string]$Root, [string[]]$Path)
                $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments @('-RepoRoot', $Root, '-Path', $Path, '-Changed', '-Base', 'HEAD', '-ListOnly')
                [pscustomobject]@{ Code = $run.ExitCode; Output = $run.Output; Files = @([regex]::Matches($run.Output, '(?m)^Would run: (\S+)') | ForEach-Object { $_.Groups[1].Value }) }
            }
        }

        It 'runs the test file in the mirrored tests folder of a changed script under .apm' {
            $root = New-MirrorTree
            Add-Content -LiteralPath (Join-Path $root 'core' '.apm' 'skills' 'x' 'scripts' 'Get-One.ps1') -Value "'more'"

            $r = Invoke-MirrorChanged -Root $root -Path 'core', 'tools'

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Files | Should -Be @('core/tests/skills/x/scripts/Get-One.Tests.ps1')
        }

        It 'runs every test file when a changed script under .apm has no test file in the tests folder' {
            $root = New-MirrorTree
            Add-Content -LiteralPath (Join-Path $root 'core' '.apm' 'skills' 'x' 'scripts' 'No-Test.ps1') -Value "'more'"

            $r = Invoke-MirrorChanged -Root $root -Path 'core', 'tools'

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Output | Should -Match 'core/\.apm/skills/x/scripts/No-Test\.ps1 has no test file'
            $r.Files | Should -HaveCount 3
        }

        It 'runs the test file next to a changed script in tools' {
            $root = New-MirrorTree
            Add-Content -LiteralPath (Join-Path $root 'tools' 'Get-Tool.ps1') -Value "'more'"

            $r = Invoke-MirrorChanged -Root $root -Path 'core', 'tools'

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Files | Should -Be @('tools/Get-Tool.Tests.ps1')
        }

        It 'runs a changed test file in the tests folder itself' {
            $root = New-MirrorTree
            Add-Content -LiteralPath (Join-Path $root 'core' 'tests' 'skills' 'x' 'scripts' 'Get-Two.Tests.ps1') -Value '# more'

            $r = Invoke-MirrorChanged -Root $root -Path 'core'

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Files | Should -Be @('core/tests/skills/x/scripts/Get-Two.Tests.ps1')
        }
    }

    It 'writes each failure as a GitHub Actions error annotation with -Ci' {
        $root = New-TestTree @{ 'a/bad.Tests.ps1' = $script:Fail }

        $r = Invoke-Tool -Root $root -Path 'a' -Ci

        $r.Code | Should -Be 1
        $r.Output | Should -Match '::error file=a/bad\.Tests\.ps1,title=Pester::a/bad\.Tests\.ps1: f\.fails on purpose'
        $r.Output | Should -Match '(?m)^File times:\s*$' -Because 'CI lists every file time, so the weight list can be checked (#181)'
        $r.Output | Should -Match '(?m)^\s+\d+[.,]\ds  a/bad\.Tests\.ps1'
    }

    It 'writes the coverage of the scripts next to each test file with -CoverageFile, merged over the test files' {
        $root = New-TestTree @{
            'a/Get-Answer.ps1'          = "param([switch]`$Other)`nif (`$Other) {`n    'other'`n}`nelse {`n    'answer'`n}"
            'a/Answer.Tests.ps1'        = "Describe 'a' { It 'answers' { & (Join-Path `$PSScriptRoot 'Get-Answer.ps1') | Should -Be 'answer' } }"
            'a/Other.Tests.ps1'         = "Describe 'o' { It 'answers other' { & (Join-Path `$PSScriptRoot 'Get-Answer.ps1') -Other | Should -Be 'other' } }"
            'b/Untested.ps1'            = "'never run'"
            'b/Nothing.Tests.ps1'       = $script:Pass
        }
        $file = Join-Path $root 'out' 'coverage.xml'

        # In this process, so the coverage of this repository measures the runner too.
        $out = & $script:Tool -RepoRoot $root -Path 'a', 'b' -ThrottleLimit 4 -CoverageFile $file *>&1 | Out-String

        $LASTEXITCODE | Should -Be 0 -Because $out
        $out | Should -Match 'Coverage: \d+ of \d+ line\(s\) covered'
        [xml]$xml = Get-Content -LiteralPath $file -Raw
        @($xml.coverage.file.path) | Should -Be @('a/Get-Answer.ps1', 'b/Untested.ps1')
        $answer = $xml.coverage.file | Where-Object path -eq 'a/Get-Answer.ps1'
        @($answer.lineToCover | Where-Object covered -eq 'false').Count | Should -Be 0 -Because 'one test file ran the if branch and the other the else branch'
        ($xml.coverage.file | Where-Object path -eq 'b/Untested.ps1').lineToCover.covered | Should -Be 'false'
        @(Get-ChildItem -LiteralPath $root -Recurse -File -Filter 'coverage*.xml' | Where-Object FullName -ne $file).Count | Should -Be 0 -Because 'the Pester report of each process is removed'
    }

    It 'writes no coverage file without -CoverageFile' {
        $root = New-TestTree @{ 'a/Get-Answer.ps1' = "'answer'"; 'a/one.Tests.ps1' = $script:Pass }

        $r = Invoke-Tool -Root $root -Path 'a'

        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Not -Match 'Coverage:'
        @(Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.xml').Count | Should -Be 0
    }
}
