#requires -Version 7.4

Describe 'Check-ModelVersions' {
    BeforeAll {
        $script:Gate = Join-Path $PSScriptRoot 'Check-ModelVersions.ps1'
        $script:Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $script:Pattern = 'core/.apm/skills/ai-sdlc-handbook/references/pattern.md'
        Import-Module (Join-Path $PSScriptRoot '..' 'core' 'tests' 'skills' 'ai-sdlc-gates' 'scripts' 'DocToolTestHarness.psm1') -Force

        function Invoke-Gate {
            param([hashtable]$Files)
            $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            foreach ($rel in $Files.Keys) {
                $full = Join-Path $root $rel
                New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force | Out-Null
                [IO.File]::WriteAllText($full, $Files[$rel], [Text.UTF8Encoding]::new($false))
            }
            $run = Invoke-ScriptInProcess -Path $script:Gate -Arguments @('-RepoRoot', $root)
            return [pscustomobject]@{ Code = $run.ExitCode; Output = $run.Output }
        }
    }

    Context 'a version number in a shared file' {
        It 'fails on "<Text>"' -Tag '#197' -ForEach @(
            @{ Text = 'on Opus 5.5 (model `opus`)' }
            @{ Text = 'pass `claude-opus-5.5`' }
            @{ Text = 'pass `claude-opus-5-5`' }
            @{ Text = 'pass claude-sonnet-5' }
            @{ Text = 'model: SONNET-5.6' }
            @{ Text = 'on Sonnet v5' }
            @{ Text = 'on Opus version 6' }
            @{ Text = 'on **Opus** 5.6' }
            @{ Text = 'on `opus` 5.6' }
            @{ Text = 'on Opus (5.6)' }
            @{ Text = 'pass claude-3-5-sonnet' }
            @{ Text = 'on Claude 4 Opus' }
            @{ Text = 'on Haiku 5.5' }
            @{ Text = 'on opus5.6' }
        ) {
            $r = Invoke-Gate -Files @{ 'core/.apm/skills/x/SKILL.md' = "# X`n`nHand it to the agent $Text.`n" }
            $r.Code | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match '(?m)^  core/\.apm/skills/x/SKILL\.md:3  '
            $r.Output | Should -Match 'FIX: '
        }

        It 'names an agent file of a pack' -Tag '#197' {
            $r = Invoke-Gate -Files @{ 'packs/demo/.apm/agents/y.agent.md' = "Runs on Opus 5.5.`n" }
            $r.Code | Should -Be 1
            $r.Output | Should -Match 'packs/demo/\.apm/agents/y\.agent\.md:1'
        }

        It 'fails when a line break splits the name and the version' -Tag '#197' {
            (Invoke-Gate -Files @{ 'core/.apm/skills/x/SKILL.md' = "Hand it over on Opus`n   5.5 today.`n" }).Code | Should -Be 1
            (Invoke-Gate -Files @{ 'core/.apm/skills/x/SKILL.md' = "Hand it over on Opus`r`n5.5 today.`r`n" }).Code | Should -Be 1
        }
    }

    Context 'good input' {
        It 'passes on "<Text>"' -Tag '#197' -ForEach @(
            @{ Text = 'on Opus. In Claude Code pass model `opus`.' }
            @{ Text = 'with the newest Sonnet in its model list' }
            @{ Text = 'Magnum opuses 3 and 4' }
            @{ Text = "on Opus`n2. Then the next step" }
            @{ Text = 'on Opus - 3 findings' }
            @{ Text = 'on Opus (3 runs)' }
            @{ Text = '| `opus` | 5 agents |' }
            @{ Text = 'run it on Opus. 3 rules apply' }
            @{ Text = 'gave Opus the right answer in 6 of 6 runs' }
        ) {
            $r = Invoke-Gate -Files @{ 'core/.apm/skills/x/SKILL.md' = "$Text`n" }
            $r.Code | Should -Be 0 -Because $r.Output
        }

        It 'does not read a file that no package installs' -Tag '#197' {
            $r = Invoke-Gate -Files @{ 'core/.apm/skills/x/SKILL.md' = "x`n"; 'core/tests/x.md' = "Opus 5.5`n"; 'docs/x.md' = "Opus 5.5`n" }
            $r.Code | Should -Be 0 -Because $r.Output
        }
    }

    Context 'the dated test results of pattern.md' {
        It 'passes on a version in a list under a dated paragraph' -Tag '#197' {
            $text = "Why, tested on 2026-10-06:`n`n- It runs claude-opus-5-5`n  and Opus 5.5.`n`n- A second item on Sonnet 5.5.`n"
            $r = Invoke-Gate -Files @{ $script:Pattern = $text }
            $r.Code | Should -Be 0 -Because $r.Output
        }

        It 'fails on a version after the dated list, and names only that line' -Tag '#197' {
            $text = "Why, tested on 2026-10-06:`n`n- It runs Opus 5.5.`n`nHand it over on Opus 5.5.`n`n- A rule on Opus 5.5.`n"
            $r = Invoke-Gate -Files @{ $script:Pattern = $text }
            $r.Code | Should -Be 1
            $r.Output | Should -Match 'pattern\.md:5 '
            $r.Output | Should -Match 'pattern\.md:7 '
            $r.Output | Should -Not -Match 'pattern\.md:3 '
        }

        It 'passes on a dated list with <Mark>' -Tag '#197' -ForEach @(@{ Mark = '*' }, @{ Mark = '1.' }) {
            (Invoke-Gate -Files @{ 'core/.apm/skills/ai-sdlc-handbook/references/pattern.md' = "What it runs, tested on or before 2026-10-26:`n`n$Mark It runs claude-opus-5.5.`n" }).Code | Should -Be 0
        }

        It 'reads a file that is no page' -Tag '#197' {
            (Invoke-Gate -Files @{ 'core/.apm/skills/x/scripts/Start-It.ps1' = "`$model = 'claude-opus-5.5'`n" }).Code | Should -Be 1
        }

        It 'passes only on the one wrong value that the agent gate names as its example' -Tag '#197' {
            $path = 'core/.apm/skills/ai-sdlc-gates/scripts/Check-AgentHygiene.ps1'
            (Invoke-Gate -Files @{ $path = "a near miss such as ``claude-opus-5.5```n" }).Code | Should -Be 0
            (Invoke-Gate -Files @{ $path = "a near miss such as ``claude-opus-5.6```n" }).Code | Should -Be 1
        }

        It 'fails on a dated list in any other file' -Tag '#197' {
            (Invoke-Gate -Files @{ 'core/.apm/skills/x/SKILL.md' = "Why, tested on 2026-10-06:`n`n- It runs Opus 5.5.`n" }).Code | Should -Be 1
        }
    }

    It 'could not check without a core or packs folder, and says how to fix it' -Tag '#197' {
        $r = Invoke-Gate -Files @{ 'README.md' = "x`n" }
        $r.Code | Should -Be 2
        $r.Output | Should -Match 'FIX: '
    }

    It 'does not apply when no shared file is left to read' -Tag '#197' {
        (Invoke-Gate -Files @{ 'core/apm.yml' = "name: x`n" }).Code | Should -Be 3
    }
}

Describe 'The model of each shared hand-off and agent' {
    BeforeAll {
        $script:Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $packages = @(Join-Path $script:Root 'core') + @((Get-ChildItem -LiteralPath (Join-Path $script:Root 'packs') -Directory).FullName)
        $script:Files = @($packages | ForEach-Object { Get-ChildItem -LiteralPath (Join-Path $_ '.apm') -Recurse -File -Filter *.md })
    }

    It 'uses the tested sentence for both tools wherever a hand-off passes a model' -Tag '#197' {
        $handOffs = 0
        foreach ($file in $script:Files) {
            $text = ([IO.File]::ReadAllText($file.FullName) -replace '\r?\n[ \t>]*', ' ') -replace ' {2,}', ' '
            foreach ($match in [regex]::Matches($text, 'In Claude Code pass model `(?<alias>\w+)`\.(?<rest>.{0,140})')) {
                $handOffs++
                $name = @{ opus = 'Opus'; sonnet = 'Sonnet' }[$match.Groups['alias'].Value]
                $name | Should -Not -BeNullOrEmpty -Because "$($file.Name) passes a known short name"
                $match.Groups['rest'].Value | Should -Match ('^' + [regex]::Escape(" In Copilot always pass the ``model`` argument of the task tool, with the newest $name in its model list.")) -Because $file.FullName
            }
            # A sentence for one tool without the sentence for the other is a hand-off that lost a tool.
            ([regex]::Matches($text, 'In Copilot always pass the')).Count | Should -Be ([regex]::Matches($text, 'In Claude Code pass model')).Count -Because $file.FullName
        }
        $handOffs | Should -BeGreaterThan 20
    }

    It 'passes a model in each step that hands work to a shared agent' -Tag '#197' {
        # A step is a paragraph or one list item. It hands over when it names an agent after a handing verb.
        $agents = '(?:architect|blind-judge|builder|code-reviewer|docs-reviewer|draft-reviewer|security-reviewer|spec-reviewer|substrate-walker|test-analyzer)'
        $steps = 0
        foreach ($file in ($script:Files | Where-Object Name -eq 'SKILL.md')) {
            foreach ($step in ([IO.File]::ReadAllText($file.FullName) -split '\r?\n\s*\r?\n|\r?\n(?=\s*(?:\d+\.|[-*])\s)')) {
                $line = $step -replace '\s+', ' '
                if ($line -cnotmatch "\b(?:[Hh]and|[Aa]sk)\b[^.]*(?:to|ask) the ``$agents`` agent|\b[Hh]and the ``$agents`` agent|\bask ``$agents``") { continue }
                $steps++
                $line | Should -Match 'In Copilot always pass the `model` argument' -Because "$($file.FullName): $line"
            }
        }
        $steps | Should -BeGreaterThan 12
    }

    It 'lets every shared agent name the model it runs on' -Tag '#197' {
        $agents = @($script:Files | Where-Object Name -like '*.agent.md')
        $agents.Count | Should -BeGreaterThan 9
        foreach ($agent in $agents) {
            $text = [IO.File]::ReadAllText($agent.FullName)
            $text | Should -Match '(?m)^model: (opus|sonnet)\r?$' -Because $agent.Name
            $text | Should -Match 'Model: <the model you run on>' -Because $agent.Name
        }
    }
}
