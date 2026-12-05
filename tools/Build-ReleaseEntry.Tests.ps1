#requires -Version 7.4

Describe 'Build-ReleaseEntry' -Tag '#190' {
    BeforeAll {
        $script:Tool = Join-Path $PSScriptRoot 'Build-ReleaseEntry.ps1'
        Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', 'core', 'tests', 'skills', 'ai-sdlc-gates', 'scripts', 'DocToolTestHarness.psm1')) -Force

        function Initialize-ReleaseRepo {
            param(
                [string]$Changelog,
                [string[]]$Tags = @('v2.0.0'),
                [string]$Version = '2.0.0',
                [hashtable]$Fragments = @{}
            )
            $root = Join-Path ([System.IO.Path]::GetTempPath()) ('release-entry-' + [guid]::NewGuid().ToString('n'))
            foreach ($package in 'core', 'packs/github') {
                New-Item -ItemType Directory -Path (Join-Path $root $package) -Force | Out-Null
                Set-Content -LiteralPath ([IO.Path]::Combine($root, $package, 'apm.yml')) -Value @("name: ai-sdlc-$(Split-Path $package -Leaf)", "version: `"$Version`"", 'description: A package.')
            }
            New-Item -ItemType Directory -Path (Join-Path $root 'changelog.d') -Force | Out-Null
            Set-Content -LiteralPath ([IO.Path]::Combine($root, 'changelog.d', 'README.md')) -Value 'How to write a fragment.'
            foreach ($name in $Fragments.Keys) { [IO.File]::WriteAllText([IO.Path]::Combine($root, 'changelog.d', $name), $Fragments[$name]) }
            [IO.File]::WriteAllText((Join-Path $root 'CHANGELOG.md'), $Changelog)
            & git -C $root init --quiet
            if ($LASTEXITCODE -ne 0) { throw 'git could not start the test repository' }
            & git -C $root -c user.name=t -c user.email=t@example.org commit --quiet --allow-empty -m 'Start for #1'
            if ($LASTEXITCODE -ne 0) { throw 'git could not commit in the test repository' }
            foreach ($tag in $Tags) {
                & git -C $root tag $tag
                if ($LASTEXITCODE -ne 0) { throw "git could not tag $tag" }
            }
            return $root
        }

        function Invoke-Tool {
            param([string]$Root)
            $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments @('-RepoRoot', $Root, '-Date', '2026-12-24')
            [pscustomobject]@{
                Code      = $run.ExitCode
                Output    = $run.Output
                Changelog = [IO.File]::ReadAllText((Join-Path $Root 'CHANGELOG.md')).Replace("`r`n", "`n")
                Versions  = @('core', 'packs/github' | ForEach-Object { (Select-String -LiteralPath ([IO.Path]::Combine($Root, $_, 'apm.yml')) -Pattern '^version: "(.*)"$').Matches[0].Groups[1].Value })
                Left      = @(Get-ChildItem -LiteralPath (Join-Path $Root 'changelog.d') -File | ForEach-Object Name)
            }
        }

        $script:Released = "# Changelog`n`nPreamble.`n`n## v2.0.0 - 2026-12-01`n`nThis release raises X, because it is a complete overhaul.`n`n- An old note (#1).`n"
        $script:Fix = "Raises Z, because it fixes a gate.`n`n- A gate reads the right file (#42).`n"
        $script:Feature = "Raises Y, because it adds a tool.`n`n- A new tool joins the notes. It has a second line`n  that continues the item (#43).`n`nWhat a consumer does when it takes this release:`n`n- Run the new tool once.`n"
    }

    AfterAll {
        Get-ChildItem ([System.IO.Path]::GetTempPath()) -Filter 'release-entry-*' -Directory -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'writes a new entry after a released heading, with the highest part, every item in issue order and the steps' {
        $root = Initialize-ReleaseRepo -Changelog $script:Released -Fragments @{ '43.md' = $script:Feature; '42.md' = $script:Fix }

        $r = Invoke-Tool $root

        $r.Code | Should -Be 0 -Because $r.Output
        $expected = "# Changelog`n`nPreamble.`n`n## v2.1.0 - 2026-12-24`n`nThis release raises Y, because it adds a tool.`n`n- A gate reads the right file (#42).`n- A new tool joins the notes. It has a second line`n  that continues the item (#43).`n`nWhat a consumer does when it takes this release:`n`n- Run the new tool once.`n`n## v2.0.0 - 2026-12-01`n`nThis release raises X, because it is a complete overhaul.`n`n- An old note (#1).`n"
        $r.Changelog | Should -Be $expected
        $r.Versions | Should -Be @('2.1.0', '2.1.0')
        $r.Left | Should -Be @('README.md')
    }

    It 'raises <Part> from 2.0.0 to <Expected>' -ForEach @(
        @{ Part = 'Z'; Expected = '2.0.1' }
        @{ Part = 'Y'; Expected = '2.1.0' }
        @{ Part = 'X'; Expected = '3.0.0' }
    ) {
        $root = Initialize-ReleaseRepo -Changelog $script:Released -Fragments @{ '42.md' = "Raises $Part, because of a reason.`n`n- A note (#42).`n" }

        $r = Invoke-Tool $root

        $r.Code | Should -Be 0 -Because $r.Output
        $r.Changelog | Should -Match "(?m)^## v$([regex]::Escape($Expected)) - 2026-12-24$"
        $r.Versions | Should -Be @($Expected, $Expected)
    }

    It 'adds to the open entry when the newest heading has no tag, and raises its version for a higher part' {
        $open = "# Changelog`n`n## v2.0.1 - 2026-12-20`n`nThis release raises Z, because it fixes a gate.`n`n- A gate reads the right file (#42).`n`n## v2.0.0 - 2026-12-01`n`nThis release raises X, because it is a complete overhaul.`n"
        $root = Initialize-ReleaseRepo -Changelog $open -Version '2.0.1' -Fragments @{ '43.md' = $script:Feature }

        $r = Invoke-Tool $root

        $r.Code | Should -Be 0 -Because $r.Output
        $r.Changelog | Should -Match '(?s)^# Changelog\n\n## v2\.1\.0 - 2026-12-24\n\nThis release raises Y, because it adds a tool\.\n\n- A gate reads the right file \(#42\)\.\n- A new tool joins the notes\.'
        $r.Changelog | Should -Match '(?s)What a consumer does when it takes this release:\n\n- Run the new tool once\.\n\n## v2\.0\.0 - '
        $r.Changelog | Should -Not -Match 'v2\.0\.1'
        $r.Versions | Should -Be @('2.1.0', '2.1.0')
    }

    It 'keeps the version and the reason of the open entry when a fragment raises a lower part, and joins the steps' {
        $open = "# Changelog`n`n## v2.1.0 - 2026-12-20`n`nThis release raises Y, because it adds a tool.`n`n- A new tool (#43).`n`nWhat a consumer does when it takes this release:`n`n- Run the new tool once.`n`n## v2.0.0 - 2026-12-01`n`nThis release raises X, because it is a complete overhaul.`n"
        $fix = "Raises Z, because it fixes a gate.`n`n- A gate reads the right file (#44).`n`nWhat a consumer does when it takes this release:`n`n- Run the gate again.`n"
        $root = Initialize-ReleaseRepo -Changelog $open -Version '2.1.0' -Fragments @{ '44.md' = $fix }

        $r = Invoke-Tool $root

        $r.Code | Should -Be 0 -Because $r.Output
        $r.Changelog | Should -Match '(?s)## v2\.1\.0 - 2026-12-24\n\nThis release raises Y, because it adds a tool\.\n\n- A new tool \(#43\)\.\n- A gate reads the right file \(#44\)\.\n\nWhat a consumer does when it takes this release:\n\n- Run the new tool once\.\n- Run the gate again\.\n\n## v2\.0\.0'
        $r.Versions | Should -Be @('2.1.0', '2.1.0')
    }

    It 'stops and changes nothing when changelog.d holds no fragment' {
        $root = Initialize-ReleaseRepo -Changelog $script:Released

        $r = Invoke-Tool $root

        $r.Code | Should -Be 1
        $r.Output | Should -Match 'Nothing to release'
        $r.Changelog | Should -Be $script:Released
        $r.Versions | Should -Be @('2.0.0', '2.0.0')
    }

    It 'stops and changes nothing when a fragment breaks the format' {
        $root = Initialize-ReleaseRepo -Changelog $script:Released -Fragments @{ '42.md' = $script:Fix; '43.md' = "- A note with no reason (#43).`n" }

        $r = Invoke-Tool $root

        $r.Code | Should -Be 1
        $r.Output | Should -Match '43\.md: the first line is not'
        $r.Changelog | Should -Be $script:Released
        $r.Left | Should -Be @('42.md', '43.md', 'README.md')
    }
}
