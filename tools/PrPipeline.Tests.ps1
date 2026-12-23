#requires -Version 7.4

Describe 'the pull request workflow of AI.SDLC' -Skip:(-not (Get-Module -ListAvailable powershell-yaml)) {
    BeforeAll {
        Import-Module powershell-yaml
        $script:Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $script:Folder = Join-Path $script:Root '.github' 'workflows'
        $script:PrFile = Join-Path $script:Folder 'pr.yml'
        $script:PrText = Get-Content -LiteralPath $script:PrFile -Raw
        $script:Pr = ConvertFrom-Yaml $script:PrText
        $script:Config = Get-Content -LiteralPath (Join-Path $script:Root 'aisdlc.json') -Raw | ConvertFrom-Json

        function Get-MatrixRow {
            param([string]$Job)
            return @($script:Pr.jobs[$Job].strategy.matrix.include)
        }

        function Get-Step {
            param([string]$Job)
            return @($script:Pr.jobs[$Job].steps)
        }
    }

    It 'keeps the workflow under .github/workflows, where GitHub reads it, and nothing in a pipelines folder' {
        Test-Path -LiteralPath $script:PrFile | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:Root 'pipelines') | Should -BeFalse
        @(Get-ChildItem -LiteralPath $script:Root -File -Filter '*.yml' | ForEach-Object Name | Where-Object { $_ -ne 'apm.yml' }) | Should -BeNullOrEmpty
    }

    It 'runs on a pull request to main and on a push to main, and cancels a run that a newer push replaces' {
        $script:Pr.on.pull_request.branches | Should -Be @('main')
        $script:Pr.on.push.branches | Should -Be @('main')
        $script:Pr.concurrency.group | Should -Not -BeNullOrEmpty
        $script:Pr.concurrency['cancel-in-progress'] | Should -BeTrue
    }

    It 'turns MultiCoreJit off for every pwsh of the run, so parallel starts cannot tear its profile file' -Tag '#161' {
        $script:Pr.env.DOTNET_MultiCoreJitMinNumCpus | Should -Be '65535'
    }

    It 'asks for read rights only' {
        $script:Pr.permissions.contents | Should -Be 'read'
        @($script:Pr.permissions.Values | Where-Object { $_ -ne 'read' }) | Should -BeNullOrEmpty
        foreach ($name in $script:Pr.jobs.Keys) { $script:Pr.jobs[$name].Contains('permissions') | Should -BeFalse -Because "job $name takes the read rights of the workflow" }
    }

    It 'runs every job on a GitHub-hosted runner, because a fork could run code on a self-hosted one' {
        foreach ($name in $script:Pr.jobs.Keys) { $script:Pr.jobs[$name]['runs-on'] | Should -Match '^ubuntu-\d' -Because "job $name" }
    }

    It 'pins every third-party action to a full commit SHA with its version in a comment' {
        $uses = @([regex]::Matches($script:PrText, '(?m)^\s*(?:-\s*)?uses:\s*(\S+)(.*)$'))
        $uses | Should -Not -BeNullOrEmpty
        foreach ($u in $uses) {
            $ref = $u.Groups[1].Value
            if ($ref.StartsWith('./')) { continue }
            $ref | Should -Match '^[\w.-]+/[\w./-]+@[0-9a-f]{40}$' -Because "$ref is pinned by SHA"
            $u.Groups[2].Value | Should -Match '#\s*v\d+\.\d+\.\d+' -Because "$ref names its version"
        }
    }

    It 'names only scripts and local actions that exist' {
        $missing = foreach ($m in [regex]::Matches($script:PrText, '\./((?:tools|core|packs)/[^\s"'']+\.ps1)')) {
            if (-not (Test-Path -LiteralPath (Join-Path $script:Root $m.Groups[1].Value))) { $m.Groups[1].Value }
        }
        @($missing) | Should -BeNullOrEmpty
        foreach ($m in [regex]::Matches($script:PrText, '(?m)uses:\s*\./(\S+)')) {
            Test-Path -LiteralPath (Join-Path $script:Root $m.Groups[1].Value 'action.yml') | Should -BeTrue -Because "the workflow uses ./$($m.Groups[1].Value)"
        }
    }

    It 'has the five jobs of AI.SDLC and no SonarCloud job, because AI.SDLC does not install the sonarcloud pack' {
        @($script:Pr.jobs.Keys | Sort-Object) | Should -Be @('ai-sdlc', 'gate-overlap', 'pester', 'test-consumer', 'tested-before')
        $script:PrText | Should -Not -Match '(?i)sonar'
    }

    It 'names in needs only jobs that exist' {
        foreach ($name in $script:Pr.jobs.Keys) {
            foreach ($need in @($script:Pr.jobs[$name].needs | Where-Object { $_ })) { $script:Pr.jobs.Keys | Should -Contain $need -Because "job $name needs $need" }
        }
    }

    It 'runs the shared AI-SDLC step through the composite action of the core, with the private term list from a secret' {
        $steps = Get-Step 'ai-sdlc'
        $steps[0].uses | Should -Match '^actions/checkout@'
        $steps[0].with['fetch-depth'] | Should -Be 0
        $action = @($steps | Where-Object { $_.uses -eq './.claude/skills/ai-sdlc-gates/assets/actions/ai-sdlc-pr' })
        $action | Should -HaveCount 1
        $action[0].with['private-terms'] | Should -Be '${{ secrets.AISDLC_PRIVATE_TERMS }}'
    }

    It 'runs no gate by hand, because the composite action runs every core, pack and repoGate gate once' {
        $script:PrText | Should -Not -Match 'Invoke-Gate\.ps1'
        $packageGates = foreach ($file in Get-ChildItem -LiteralPath (Join-Path $script:Root 'core'), (Join-Path $script:Root 'packs') -Recurse -Force -File -Filter 'gates.json') {
            (Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json).gates | ForEach-Object { Split-Path $_.script -Leaf }
        }
        $scripts = @(@($packageGates) + @($script:Config.repoGates | ForEach-Object { Split-Path $_.script -Leaf }) | Sort-Object -Unique)
        $scripts | Should -Not -BeNullOrEmpty
        $code = ($script:PrText -split "`n" | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
        foreach ($leaf in $scripts) { $code | Should -Not -Match ([regex]::Escape($leaf)) -Because "the composite action already runs $leaf" }
    }

    It 'checks the em-dash and the line citations as blocking repoGates over a wide path' {
        $emDash = @($script:Config.repoGates | Where-Object { $_.script -eq 'core/.apm/skills/ai-sdlc-gates/scripts/Check-DocEmDashes.ps1' })
        $emDash | Should -HaveCount 1
        $emDash[0].mode | Should -Be 'Blocking'
        $emDash[0].clause | Should -Be 'C06'
        @($emDash[0].args.Path | Sort-Object) | Should -Be @('AGENTS.md', 'CHANGELOG.md', 'changelog.d', 'core', 'docs', 'docs-functional', 'packs', 'README.md', 'test-consumers', 'tools' | Sort-Object)
        $lines = @($script:Config.repoGates | Where-Object { $_.script -eq 'core/.apm/skills/ai-sdlc-gates/scripts/Check-DocLineCitations.ps1' })
        $lines | Should -HaveCount 1
        $lines[0].mode | Should -Be 'Blocking'
        $lines[0].clause | Should -Be 'C02'
        @($lines[0].args.Path | Sort-Object) | Should -Be @('AGENTS.md', 'core', 'docs', 'docs-functional', 'packs', 'README.md' | Sort-Object)
    }

    It 'runs the hygiene checks of AI.SDLC as blocking repoGates' -Tag '#197' {
        foreach ($script in 'tools/Check-RetiredSkillNames.ps1', 'tools/Check-ModelVersions.ps1', 'tools/Update-SkillCatalog.ps1', 'tools/Update-SyncManifest.ps1', 'tools/Check-SharedAgentsPartSize.ps1', 'tools/Check-PackageVersion.ps1') {
            $entry = @($script:Config.repoGates | Where-Object { $_.script -eq $script })
            $entry | Should -HaveCount 1 -Because "$script is one repoGate"
            $entry[0].mode | Should -Be 'Blocking'
        }
    }

    It 'checks the reading level of the shared docs from one repoGate only, so the arguments cannot drift' {
        $entry = @($script:Config.repoGates | Where-Object { $_.script -eq 'core/.apm/skills/ai-sdlc-gates/scripts/Check-DocReadingLevel.ps1' })
        $entry | Should -HaveCount 1
        $entry[0].mode | Should -Be 'Blocking'
        $entry[0].args.SentenceScope | Should -Be 'Paragraph'
        $entry[0].args.MaxSentenceWords | Should -Be 25
        @($entry[0].args.Path) | Should -Be @('core', 'packs', 'README.md', 'AGENTS.md', 'docs', 'docs-functional')
        $script:PrText | Should -Not -Match 'Check-DocReadingLevel\.ps1'
    }

    It 'runs the private term gate as a blocking repoGate that fails when the list is missing' {
        $entry = @($script:Config.repoGates | Where-Object { $_.script -eq 'core/.apm/skills/ai-sdlc-gates/scripts/Check-PrivateTerms.ps1' })
        $entry | Should -HaveCount 1
        $entry[0].mode | Should -Be 'Blocking'
        $entry[0].args.Required | Should -BeTrue
        $script:Config.visibility | Should -Be 'public'
        @($script:Config.repoGates | Where-Object { $_.script -match 'Check-NoRepoSpecificText' }) | Should -BeNullOrEmpty
    }

    It 'runs the shares of each Pester folder as 1 to n, so each test file runs once' {
        $rows = Get-MatrixRow -Job 'pester'
        foreach ($group in ($rows | Group-Object { $_.folder })) {
            $shards = @($group.Group | ForEach-Object { [int]$_.shards } | Select-Object -Unique)
            $shards | Should -HaveCount 1 -Because "every share of $($group.Name) names the same number of shares"
            @($group.Group | ForEach-Object { [int]$_.shard } | Sort-Object) | Should -Be @(1..$shards[0]) -Because "the shares of $($group.Name) are 1 to $($shards[0])"
        }
    }

    It 'runs the tests of every top folder with tests in the Pester job, and not again as a repoGate' {
        $tested = @(Get-MatrixRow -Job 'pester' | ForEach-Object { $_.folder } | Sort-Object -Unique)
        $withTests = @('core', 'packs', 'tools' | Where-Object { Get-ChildItem -LiteralPath (Join-Path $script:Root $_) -Recurse -Force -File -Filter '*.Tests.ps1' -ErrorAction SilentlyContinue | Select-Object -First 1 })
        $tested | Should -Be $withTests
        @($script:Config.repoGates | Where-Object { $_.script -eq 'tools/Invoke-PesterParallel.ps1' }) | Should -BeNullOrEmpty -Because 'the shared job runs the repoGates, so a Pester repoGate would run the tests twice'
    }

    It 'runs core in seven shares, and lets its two slowest files split their blocks over the shares' -Tag '#186' {
        @(Get-MatrixRow -Job 'pester' | Where-Object { $_.folder -eq 'core' }) | Should -HaveCount 7
        $run = @(Get-Step 'pester' | Where-Object { $_.run -match 'Invoke-PesterParallel\.ps1' })
        $run[0].run | Should -Match '-SplitFile Deny-IncompletePush\.Tests\.ps1,Invoke-Preflight\.Tests\.ps1 '
        foreach ($file in 'core/tests/skills/ai-sdlc-hooks/scripts/Deny-IncompletePush.Tests.ps1', 'core/tests/skills/ai-sdlc-gates/scripts/Invoke-Preflight.Tests.ps1') {
            $text = Get-Content -LiteralPath (Join-Path $script:Root $file) -Raw
            $text | Should -Match 'ShareTestHarness\.psm1' -Because "$file reads AISDLC_TEST_SHARD through the harness"
            $text | Should -Match 'Test-InTestShare' -Because "$file runs only the blocks of its share"
        }
    }

    It 'uploads the coverage of every Pester share, under a name per share and attempt' {
        $steps = Get-Step 'pester'
        $run = @($steps | Where-Object { $_.run -match 'Invoke-PesterParallel\.ps1' })
        $run | Should -HaveCount 1
        $run[0].run | Should -Match '-CoverageFile "\$env:RUNNER_TEMP/coverage/coverage\.xml"'
        $run[0].run | Should -Match '-Ci'
        $upload = @($steps | Where-Object { $_.uses -match '^actions/upload-artifact@' })
        $upload | Should -HaveCount 1
        $upload[0].with.path | Should -Be '${{ runner.temp }}/coverage'
        $upload[0].with.name | Should -Be 'coverage-${{ matrix.folder }}-${{ matrix.shard }}-${{ github.run_attempt }}'
        $upload[0].if | Should -Be '${{ !cancelled() }}'
    }

    It 'installs and upgrades each test consumer, with the history and the tags for the upgrade' {
        $steps = Get-Step 'test-consumer'
        $steps[0].with['fetch-depth'] | Should -Be 0 -Because 'the upgrade starts from the previous release tag'
        $runs = @($steps | Where-Object { $_.run -match 'tools/Test-Consumers\.ps1' })
        $runs | Should -HaveCount 2
        $runs[0].run | Should -Not -Match '-Upgrade'
        $runs[0].run | Should -Match '-Name \$\{\{ matrix\.fresh \}\} ' -Because 'an unquoted list such as bicep-only,setup-script reaches the script as an array'
        $runs[0].Contains('if') | Should -BeFalse
        $runs[1].run | Should -Match '-Name \$\{\{ matrix\.upgrade \}\} -Upgrade ' -Because 'a quoted list such as platform,bicep-only reaches the script as one name, which matches no consumer (#186)'
        $runs[1].if | Should -Be '${{ !cancelled() }}' -Because 'the upgrade still runs when the fresh pass fails, so one run shows both'
        foreach ($run in $runs) { $run.run | Should -Match '-PackageTests ConsumerFiles -Ci$' -Because 'the copied tests that only repeat the Pester shares do not run again (#169)' }
        @($steps | Where-Object { $_.run -match 'Install-Apm\.ps1' }) | Should -HaveCount 1
    }

    It 'installs gitleaks in each test consumer job before the test consumers run, because their gates include the C03 secret scan' {
        $steps = Get-Step 'test-consumer'
        $install = @(for ($i = 0; $i -lt $steps.Count; $i++) { if ($steps[$i].run -match 'Install-Gitleaks\.ps1') { $i } })
        $install | Should -HaveCount 1
        $steps[$install[0]].Contains('if') | Should -BeFalse -Because 'both passes need gitleaks'
        $first = @(for ($i = 0; $i -lt $steps.Count; $i++) { if ($steps[$i].run -match 'tools/Test-Consumers\.ps1') { $i } })[0]
        $install[0] | Should -BeLessThan $first
    }

    It 'installs gitleaks in the core Pester shares before the tests, because the gate overlap test runs the C03 secret scan' -Tag '#143' {
        $steps = Get-Step 'pester'
        $install = @(for ($i = 0; $i -lt $steps.Count; $i++) { if ($steps[$i].run -match 'Install-Gitleaks\.ps1') { $i } })
        $install | Should -HaveCount 1
        $steps[$install[0]].if | Should -Be "`${{ matrix.folder == 'core' }}"
        $run = @(for ($i = 0; $i -lt $steps.Count; $i++) { if ($steps[$i].run -match 'Invoke-PesterParallel\.ps1') { $i } })[0]
        $install[0] | Should -BeLessThan $run
    }

    It 'runs the gate overlap test in its own job in four shares, and leaves it out of the Pester shares' -Tag '#165', '#169', '#183' {
        $pester = @(Get-Step 'pester' | Where-Object { $_.run -match 'Invoke-PesterParallel\.ps1' })
        $pester | Should -HaveCount 1
        $pester[0].run | Should -Match '-ExcludeFile GateOverlap\.Tests\.ps1(\s|$)'
        @($script:Pr.jobs['gate-overlap'].strategy.matrix.shard) | Should -Be @(1, 2, 3, 4)
        $overlap = @(Get-Step 'gate-overlap' | Where-Object { $_.run -match 'Invoke-PesterParallel\.ps1' })
        $overlap | Should -HaveCount 1
        $overlap[0].run | Should -Match '-IncludeFile GateOverlap\.Tests\.ps1 -SplitFile GateOverlap\.Tests\.ps1 -Shards 4 -Shard \$\{\{ matrix\.shard \}\}'
        Test-Path -LiteralPath (Join-Path $script:Root 'core' 'tests' 'skills' 'ai-sdlc-gates' 'scripts' 'GateOverlap.Tests.ps1') | Should -BeTrue -Because 'the split names a file that exists'
    }

    It 'runs the gate overlap test on a pull request only when a gate can change, and on every push it reaches' -Tag '#169' {
        $steps = Get-Step 'gate-overlap'
        $steps[0].with['fetch-depth'] | Should -Be 0 -Because 'the decision compares the change with the base branch'
        $decide = @($steps | Where-Object { $_.id -eq 'decide' })
        $decide | Should -HaveCount 1
        $decide[0].run | Should -Match 'tools/Test-GateOverlapNeeded\.ps1'
        $decide[0].run | Should -Match "EVENT_NAME -ne 'pull_request'"
        $decide[0].run | Should -Not -Match '\$\{\{' -Because 'event values reach the script as environment variables, never pasted into it'
        foreach ($step in @($steps | Select-Object -Skip 2)) { $step.if | Should -Be "`${{ steps.decide.outputs.run == 'true' }}" }
    }

    It 'skips the jobs that test a tree again on a push to main that a pull request run already tested' -Tag '#181', '#183' {
        $check = $script:Pr.jobs['tested-before']
        $check.if | Should -Be "`${{ github.event_name == 'push' }}" -Because 'a pull request always runs every job'
        @($check.steps | Where-Object { $_.run -match 'Test-TreeTested\.ps1 -Workflow pr\.yml -Step "Gate overlap: share" -OutputFile' }) | Should -HaveCount 1
        $check.outputs.tested | Should -Be '${{ steps.check.outputs.tested }}'
        $check.outputs.overlap | Should -Be '${{ steps.check.outputs.step }}'
        foreach ($job in 'pester', 'test-consumer', 'ai-sdlc') {
            $script:Pr.jobs[$job].needs | Should -Be 'tested-before' -Because $job
            $script:Pr.jobs[$job].if | Should -Be "`${{ !cancelled() && needs.tested-before.outputs.tested != 'true' }}" -Because "$job still runs when the check is skipped on a pull request"
        }
        $script:Pr.jobs['gate-overlap'].needs | Should -Be 'tested-before'
        $script:Pr.jobs['gate-overlap'].if | Should -Be "`${{ !cancelled() && needs.tested-before.outputs.overlap != 'true' }}" -Because 'main skips the overlap test only when the pull request run of its tree ran it (#169)'
        @(Get-Step 'gate-overlap' | Where-Object { $_.name -like 'Gate overlap: share*' }) | Should -HaveCount 1 -Because 'Test-TreeTested.ps1 looks for this step by the start of its name'
        Test-Path -LiteralPath (Join-Path $script:Root '.claude' 'skills' 'github-pull-requests' 'scripts' 'Test-TreeTested.ps1') | Should -BeTrue
    }

    It 'gives every job a name without a comma, so the ruleset script takes the required checks as one list' -Tag '#169' {
        $names = foreach ($job in $script:Pr.jobs.Keys) {
            $template = [string]$script:Pr.jobs[$job].name
            $rows = @(Get-MatrixRow -Job $job | Where-Object { $_ })
            if ($rows.Count -eq 0 -and $script:Pr.jobs[$job].strategy.matrix.shard) { $rows = @($script:Pr.jobs[$job].strategy.matrix.shard | ForEach-Object { @{ shard = $_ } }) }
            if ($rows.Count -eq 0) { $template; continue }
            foreach ($row in $rows) {
                $name = $template
                foreach ($key in @($row.Keys)) { $name = $name.Replace("`${{ matrix.$key }}", [string]$row[$key]) }
                $name
            }
        }
        @($names | Where-Object { $_ -match ',' }) | Should -BeNullOrEmpty
        @($names | Where-Object { $_ -ne 'Tested before' }).Count | Should -BeLessOrEqual 20 -Because 'a free account runs 20 jobs at a time, and Tested before ends before the other jobs start (#186)'
    }

    It 'installs every test consumer under test-consumers/ and the setup script fresh, and upgrades each test consumer' {
        $rows = Get-MatrixRow -Job 'test-consumer'
        $consumers = @(Get-ChildItem -LiteralPath (Join-Path $script:Root 'test-consumers') -Directory | ForEach-Object Name | Sort-Object)
        @($rows | ForEach-Object { $_.fresh -split ',' } | Sort-Object) | Should -Be @(@($consumers) + 'setup-script' | Sort-Object)
        @($rows | ForEach-Object { $_.upgrade -split ',' } | Sort-Object) | Should -Be $consumers -Because 'the setup-script consumer has no old version to upgrade from'
    }
}
