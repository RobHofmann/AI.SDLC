#requires -Version 7.4

Describe 'Test-GateOverlapNeeded' {
    BeforeAll {
        $script:Tool = Join-Path $PSScriptRoot 'Test-GateOverlapNeeded.ps1'
        Import-Module (Join-Path $PSScriptRoot '..' 'core' 'tests' 'skills' 'ai-sdlc-gates' 'scripts' 'DocToolTestHarness.psm1') -Force
        $script:TempRoot = Join-Path ([IO.Path]::GetTempPath()) ('overlap-needed-' + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $script:TempRoot -Force | Out-Null

        function Write-RepoFile {
            param([string]$Root, [string]$Path, [string]$Text = "x`n")
            $full = Join-Path $Root $Path
            New-Item -ItemType Directory -Path (Split-Path -Parent $full) -Force | Out-Null
            [IO.File]::WriteAllText($full, $Text)
        }

        # A small clone: a gate skill with one gate, a module and a helper the gate names; a hook skill
        # whose gates.json lists no gate; and a docs page. Its one commit is the base of every case.
        $script:Template = Join-Path $script:TempRoot 'template'
        $t = $script:Template
        Write-RepoFile $t 'core/.apm/skills/ai-sdlc-gates/gates.json' '{ "package": "core", "gates": [ { "name": "A", "script": "scripts/Check-A.ps1" } ] }'
        Write-RepoFile $t 'core/.apm/skills/ai-sdlc-gates/scripts/Check-A.ps1' ". (Join-Path `$PSScriptRoot 'Helper.ps1')`nImport-Module (Join-Path `$PSScriptRoot 'Shared.psm1')`n"
        Write-RepoFile $t 'core/.apm/skills/ai-sdlc-gates/scripts/Helper.ps1'
        Write-RepoFile $t 'core/.apm/skills/ai-sdlc-gates/scripts/Shared.psm1'
        Write-RepoFile $t 'core/.apm/skills/ai-sdlc-gates/scripts/Other.ps1'
        Write-RepoFile $t 'core/.apm/skills/ai-sdlc-gates/scripts/rules.json'
        Write-RepoFile $t 'core/.apm/skills/ai-sdlc-hooks/gates.json' '{ "package": "core", "gates": [] }'
        Write-RepoFile $t 'core/.apm/skills/ai-sdlc-hooks/scripts/Deny-X.ps1'
        Write-RepoFile $t 'core/tests/skills/ai-sdlc-gates/scripts/GateOverlapTestHarness.psm1'
        Write-RepoFile $t 'core/tests/skills/ai-sdlc-gates/scripts/Check-A.Tests.ps1'
        Write-RepoFile $t 'docs/page.md'
        Write-RepoFile $t 'aisdlc.json' '{ }'
        Write-RepoFile $t '.github/workflows/pr.yml' "name: pr`n"
        Write-RepoFile $t 'tools/Test-GateOverlapNeeded.ps1'
        git init --quiet -b main $t
        git -C $t config user.email probe@example.invalid
        git -C $t config user.name probe
        git -C $t add -A
        git -C $t commit --quiet -m 'Start for #1'

        function Invoke-Case {
            param([string[]]$Change, [string[]]$Delete = @(), [string]$Base = 'main')
            $root = Join-Path $script:TempRoot ('case-' + [guid]::NewGuid().ToString('n'))
            git clone --quiet $script:Template $root 2>$null
            git -C $root config user.email probe@example.invalid
            git -C $root config user.name probe
            git -C $root checkout --quiet -b 2-change
            foreach ($path in $Change) { Write-RepoFile $root $path "changed`n" }
            foreach ($path in $Delete) { git -C $root rm --quiet -- $path }
            git -C $root add -A
            git -C $root commit --quiet -m 'Change for #2'
            $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments @('-RepoRoot', $root, '-Base', $Base)
            [pscustomobject]@{ Code = $run.ExitCode; Output = $run.Output }
        }
    }

    AfterAll {
        Remove-Item -LiteralPath $script:TempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'says the overlap test is needed (exit 0) when the change touches <Path>' -Tag '#169' -ForEach @(
        @{ Path = 'core/.apm/skills/ai-sdlc-gates/scripts/Check-A.ps1' }
        @{ Path = 'core/.apm/skills/ai-sdlc-gates/scripts/Helper.ps1' }
        @{ Path = 'core/.apm/skills/ai-sdlc-gates/scripts/Shared.psm1' }
        @{ Path = 'core/.apm/skills/ai-sdlc-gates/scripts/rules.json' }
        @{ Path = 'core/.apm/skills/ai-sdlc-gates/gates.json' }
        @{ Path = 'core/.apm/skills/ai-sdlc-hooks/gates.json' }
        @{ Path = 'core/tests/skills/ai-sdlc-gates/scripts/GateOverlapTestHarness.psm1' }
        @{ Path = 'aisdlc.json' }
        @{ Path = '.github/workflows/pr.yml' }
        @{ Path = 'tools/Test-GateOverlapNeeded.ps1' }
    ) {
        $r = Invoke-Case -Change $Path

        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match ([regex]::Escape($Path))
    }

    It 'says the overlap test is not needed (exit 3) when the change touches only <Path>' -Tag '#169' -ForEach @(
        @{ Path = 'docs/page.md' }
        @{ Path = 'core/.apm/skills/ai-sdlc-hooks/scripts/Deny-X.ps1' }
        @{ Path = 'core/.apm/skills/ai-sdlc-gates/scripts/Other.ps1' }
        @{ Path = 'core/tests/skills/ai-sdlc-gates/scripts/Check-A.Tests.ps1' }
    ) {
        $r = Invoke-Case -Change $Path

        $r.Code | Should -Be 3 -Because $r.Output
        $r.Output | Should -Match 'no gate'
    }

    It 'counts a deleted gate script as a gate change' -Tag '#169' {
        $r = Invoke-Case -Change @() -Delete 'core/.apm/skills/ai-sdlc-gates/scripts/Check-A.ps1'

        $r.Code | Should -Be 0 -Because $r.Output
    }

    It 'exits 2 when git cannot read the change, so the workflow runs the overlap test' -Tag '#169' {
        $r = Invoke-Case -Change 'docs/page.md' -Base 'no-such-ref'

        $r.Code | Should -Be 2 -Because $r.Output
    }
}
