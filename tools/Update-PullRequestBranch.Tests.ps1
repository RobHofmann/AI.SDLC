#requires -Version 7.4

Describe 'Update-PullRequestBranch' {
    BeforeAll {
        $script:Tool = Join-Path $PSScriptRoot 'Update-PullRequestBranch.ps1'
        Import-Module (Join-Path $PSScriptRoot '..' 'core' 'tests' 'skills' 'ai-sdlc-gates' 'scripts' 'DocToolTestHarness.psm1') -Force
        $script:TempRoot = Join-Path ([IO.Path]::GetTempPath()) ('update-pr-branch-' + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $script:TempRoot -Force | Out-Null
        $script:Manifest = 'core/.apm/skills/ai-sdlc-gates/sync-manifest.json'

        # A fake apm: its install writes apm.lock.yaml from the sync manifest, as the real lock holds the hash of it.
        $script:FakeApm = Join-Path $script:TempRoot 'fake-apm.ps1'
        [IO.File]::WriteAllText($script:FakeApm, @'
if ($args[0] -ne 'install') { exit 0 }
Add-Content -LiteralPath (Join-Path $PWD 'apm.log') -Value 'install'
$manifest = Get-Content -LiteralPath (Join-Path $PWD 'core/.apm/skills/ai-sdlc-gates/sync-manifest.json') -Raw
[IO.File]::WriteAllText((Join-Path $PWD 'apm.lock.yaml'), "lock of: $($manifest.Trim())`n")
exit 0
'@)

        function Invoke-Git {
            # The git arguments come as $args, so an option such as -A never binds to a parameter here.
            $root = $args[0]
            $gitArgs = @($args | Select-Object -Skip 1)
            $out = & git -C $root @gitArgs 2>&1
            if ($LASTEXITCODE -ne 0) { throw "git $($gitArgs -join ' ') failed: $out" }
            return $out
        }

        function Write-RepoFile {
            param([string]$Root, [string]$Path, [string]$Text)
            $full = Join-Path $Root $Path
            New-Item -ItemType Directory -Path (Split-Path -Parent $full) -Force | Out-Null
            [IO.File]::WriteAllText($full, $Text.Replace("`r`n", "`n"))
        }

        # The generators as small stubs: the sync manifest lists the files under src/, and apm.lock.yaml
        # follows it. Each commit of a change runs them, as a change in AI.SDLC does.
        function Update-Generated {
            param([string]$Root)
            Invoke-ScriptInProcess -Path (Join-Path $Root 'tools' 'Update-SyncManifest.ps1') -Arguments @('-RepoRoot', $Root) | Out-Null
            $manifest = (Get-Content -LiteralPath (Join-Path $Root $script:Manifest) -Raw).Trim()
            [IO.File]::WriteAllText((Join-Path $Root 'apm.lock.yaml'), "lock of: $manifest`n")
        }

        function Save-Commit {
            param([string]$Root, [string]$Message)
            Update-Generated -Root $Root
            Invoke-Git $Root add -A | Out-Null
            Invoke-Git $Root commit --quiet -m $Message | Out-Null
        }

        # A small clone: main with a changelog whose newest heading v1.1.0 has no tag, and the branch 1-change.
        function New-Repo {
            $root = Join-Path $script:TempRoot ('repo-' + [guid]::NewGuid().ToString('n'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            Invoke-Git $root init --quiet -b main | Out-Null
            Invoke-Git $root config user.email probe@example.invalid | Out-Null
            Invoke-Git $root config user.name probe | Out-Null
            Invoke-Git $root config core.autocrlf false | Out-Null
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..' '.gitattributes') -Destination (Join-Path $root '.gitattributes')
            Write-RepoFile $root 'CHANGELOG.md' "# Changelog`n`n## v1.1.0 - 2026-03-01`n`nThis release raises Y, because it adds a thing.`n`n- The first line (#1).`n`n## v1.0.0 - 2026-02-01`n`n- An old line.`n"
            Write-RepoFile $root 'src/a.txt' "first`n"
            Write-RepoFile $root 'tools/Update-SyncManifest.ps1' "param([string]`$RepoRoot)`n`$files = @(Get-ChildItem -LiteralPath (Join-Path `$RepoRoot 'src') -File | ForEach-Object Name | Sort-Object) -join ','`n`$path = Join-Path `$RepoRoot '$script:Manifest'`nNew-Item -ItemType Directory -Path (Split-Path -Parent `$path) -Force | Out-Null`n[IO.File]::WriteAllText(`$path, `"files: `$files``n`")`nexit 0`n"
            Write-RepoFile $root 'tools/Update-SkillCatalog.ps1' "param([string]`$RepoRoot)`nAdd-Content -LiteralPath (Join-Path `$RepoRoot 'generators.log') -Value 'skill catalog'`nexit 0`n"
            Write-RepoFile $root 'tools/Build-GateCatalog.ps1' "param([string]`$RepoRoot)`nAdd-Content -LiteralPath (Join-Path `$RepoRoot 'generators.log') -Value 'gate catalog'`nexit 0`n"
            Write-RepoFile $root '.gitignore' "generators.log`napm.log`n"
            Save-Commit $root 'Start for #1'
            Invoke-Git $root tag v1.0.0 HEAD~0 | Out-Null
            Invoke-Git $root checkout --quiet -b 1-change | Out-Null
            return $root
        }

        function Add-ChangelogLine {
            param([string]$Root, [string]$Line, [string]$After = '- The first line (#1).')
            $path = Join-Path $Root 'CHANGELOG.md'
            $text = [IO.File]::ReadAllText($path)
            [IO.File]::WriteAllText($path, $text.Replace("$After`n", "$After`n$Line`n"))
        }

        function Invoke-Update {
            param([string]$Root, [string[]]$Extra = @())
            $arguments = @('-RepoRoot', $Root, '-Base', 'main', '-NoFetch') + $Extra
            $run = Invoke-WithInProcessCommand -Script @{ apm = $script:FakeApm } -ScriptBlock { Invoke-ScriptInProcess -Path $script:Tool -Arguments $arguments }
            [pscustomobject]@{ Code = $run.ExitCode; Output = $run.Output }
        }

        function Test-RebaseInProgress {
            param([string]$Root)
            $merge = "$(git -C $Root rev-parse --git-path rebase-merge)".Trim()
            Test-Path -LiteralPath (Join-Path $Root $merge)
        }
    }

    AfterAll {
        Remove-Item -LiteralPath $script:TempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'rebases two changelog lines under the same heading without a conflict, and keeps both (AC-1)' -Tag '#166' {
        $root = New-Repo
        Add-ChangelogLine $root '- The branch line (#2).'
        Save-Commit $root 'Branch line for #2'
        Invoke-Git $root checkout --quiet main | Out-Null
        Add-ChangelogLine $root '- The main line (#3).'
        Save-Commit $root 'Main line for #3'
        Invoke-Git $root checkout --quiet 1-change | Out-Null

        $r = Invoke-Update $root

        $r.Code | Should -Be 0 -Because $r.Output
        $changelog = Get-Content -LiteralPath (Join-Path $root 'CHANGELOG.md')
        $changelog | Should -Contain '- The branch line (#2).'
        $changelog | Should -Contain '- The main line (#3).'
        Invoke-Git $root merge-base --is-ancestor main HEAD | Out-Null
        Test-RebaseInProgress $root | Should -BeFalse
    }

    It 'takes the main side of a conflict in generated files, runs the generators and commits what they change (AC-2)' -Tag '#166' {
        $root = New-Repo
        Write-RepoFile $root 'src/branch.txt' "branch`n"
        Save-Commit $root 'Branch file for #2'
        Invoke-Git $root checkout --quiet main | Out-Null
        Write-RepoFile $root 'src/main.txt' "main`n"
        Save-Commit $root 'Main file for #3'
        Invoke-Git $root checkout --quiet 1-change | Out-Null

        $r = Invoke-Update $root

        $r.Code | Should -Be 0 -Because $r.Output
        (Get-Content -LiteralPath (Join-Path $root $script:Manifest) -Raw).Trim() | Should -Be 'files: a.txt,branch.txt,main.txt'
        (Get-Content -LiteralPath (Join-Path $root 'apm.lock.yaml') -Raw).Trim() | Should -Be 'lock of: files: a.txt,branch.txt,main.txt'
        @(Get-Content -LiteralPath (Join-Path $root 'apm.log')) | Should -HaveCount 2 -Because 'apm install runs twice'
        @(Get-Content -LiteralPath (Join-Path $root 'generators.log')) | Should -Be @('skill catalog', 'gate catalog')
        @(git -C $root status --porcelain --untracked-files=no) | Should -BeNullOrEmpty
        (git -C $root log -1 --format=%s) | Should -Match '^Regenerate the generated files after the rebase on main'
        Test-RebaseInProgress $root | Should -BeFalse
    }

    It 'stops on a conflict in a file that is not generated, names it, and leaves the rebase in progress (AC-3)' -Tag '#166' {
        $root = New-Repo
        Write-RepoFile $root 'src/a.txt' "branch`n"
        Save-Commit $root 'Branch edit for #2'
        Invoke-Git $root checkout --quiet main | Out-Null
        Write-RepoFile $root 'src/a.txt' "main`n"
        Save-Commit $root 'Main edit for #3'
        Invoke-Git $root checkout --quiet 1-change | Out-Null

        $r = Invoke-Update $root

        $r.Code | Should -Be 1 -Because $r.Output
        $r.Output | Should -Match 'src/a\.txt'
        Test-RebaseInProgress $root | Should -BeTrue
        git -C $root rebase --abort
    }

    It 'refuses a working tree with changes, and changes nothing (AC-4)' -Tag '#166' {
        $root = New-Repo
        Invoke-Git $root checkout --quiet main | Out-Null
        Write-RepoFile $root 'src/main.txt' "main`n"
        Save-Commit $root 'Main file for #3'
        Invoke-Git $root checkout --quiet 1-change | Out-Null
        $head = "$(git -C $root rev-parse HEAD)".Trim()
        Write-RepoFile $root 'src/a.txt' "not committed`n"

        $r = Invoke-Update $root

        $r.Code | Should -Be 2 -Because $r.Output
        $r.Output | Should -Match 'uncommitted'
        "$(git -C $root rev-parse HEAD)".Trim() | Should -Be $head
    }

    Context 'a stacked branch whose base pull request was squash-merged (#173)' {
        BeforeAll {
            # A branch 3-stacked built on 2-base, whose two commits main then holds as one squash commit
            # "(#5)", followed by a change "(#6)" to the same line. Replaying the commits of 2-base would
            # conflict; only the own commit of 3-stacked belongs on main.
            function New-StackedRepo {
                $root = New-Repo
                Invoke-Git $root checkout --quiet -b 2-base main | Out-Null
                Write-RepoFile $root 'src/base.txt' "base one`n"
                Save-Commit $root 'Add the base feature'
                Write-RepoFile $root 'src/base.txt' "base two`n"
                Save-Commit $root 'Polish the base feature'
                Invoke-Git $root checkout --quiet -b 3-stacked | Out-Null
                Write-RepoFile $root 'src/stacked.txt' "stacked`n"
                Save-Commit $root 'Add the stacked change'
                Invoke-Git $root checkout --quiet main | Out-Null
                Write-RepoFile $root 'src/base.txt' "base two`n"
                Save-Commit $root 'Add the base feature (#5)'
                Write-RepoFile $root 'src/base.txt' "base three`n"
                Save-Commit $root 'Change the base line (#6)'
                Invoke-Git $root checkout --quiet 3-stacked | Out-Null
                return $root
            }

            # A fake gh that answers gh pr view <n> --json commits,state from a table, or fails.
            function New-FakeGh {
                param([hashtable]$Pulls, [switch]$Fail)
                $path = Join-Path $script:TempRoot ('gh-' + [guid]::NewGuid().ToString('n') + '.ps1')
                $json = ($Pulls | ConvertTo-Json -Depth 5 -Compress).Replace("'", "''")
                $body = if ($Fail) { "Write-Error 'gh: not signed in'; exit 1" } else { "`$data = '$json' | ConvertFrom-Json -AsHashtable`n`$n = [string]`$args[2]`nif (-not `$data.ContainsKey(`$n)) { exit 1 }`n`$data[`$n] | ConvertTo-Json -Depth 5 -Compress`nexit 0" }
                [IO.File]::WriteAllText($path, $body)
                return $path
            }
        }

        It 'replays only the own commits of the branch, matched by subject when the base was rebased before its merge' -Tag '#173' {
            $root = New-StackedRepo
            $pulls = @{
                '5' = @{ state = 'MERGED'; commits = @(@{ oid = ('f' * 40); messageHeadline = 'Add the base feature' }, @{ oid = ('e' * 40); messageHeadline = 'Polish the base feature' }) }
                '6' = @{ state = 'MERGED'; commits = @(@{ oid = ('d' * 40); messageHeadline = 'Change the base line' }) }
            }

            $r = Invoke-Update $root -Extra @('-GhCommand', (New-FakeGh -Pulls $pulls))

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Output | Should -Match 'Skipping 2 commit\(s\) that main holds as the squash merge of #5'
            @(git -C $root log --format=%s main..HEAD) | Should -Not -Contain 'Add the base feature'
            @(git -C $root log --format=%s main..HEAD) | Should -Contain 'Add the stacked change'
            (Get-Content -LiteralPath (Join-Path $root 'src/base.txt') -Raw).Trim() | Should -Be 'base three'
        }

        It 'matches a long subject that GitHub cut short and ended with an ellipsis' -Tag '#173' {
            $root = New-StackedRepo
            $cut = 'Add the base' + [char]0x2026
            $pulls = @{ '5' = @{ state = 'MERGED'; commits = @(@{ oid = ('f' * 40); messageHeadline = $cut }, @{ oid = ('e' * 40); messageHeadline = 'Polish the base feature' }) } }

            $r = Invoke-Update $root -Extra @('-GhCommand', (New-FakeGh -Pulls $pulls))

            $r.Code | Should -Be 0 -Because $r.Output
            $r.Output | Should -Match 'Skipping 2 commit\(s\)'
        }

        It 'also matches a commit of the merged pull request by its hash' -Tag '#173' {
            $root = New-StackedRepo
            $first = "$(git -C $root rev-parse 3-stacked~2)".Trim()
            $second = "$(git -C $root rev-parse 3-stacked~1)".Trim()
            $pulls = @{ '5' = @{ state = 'MERGED'; commits = @(@{ oid = $first; messageHeadline = 'Another subject' }, @{ oid = $second; messageHeadline = 'Yet another subject' }) } }

            $r = Invoke-Update $root -Extra @('-GhCommand', (New-FakeGh -Pulls $pulls))

            $r.Code | Should -Be 0 -Because $r.Output
            @(git -C $root log --format=%s main..HEAD) | Should -Not -Contain 'Polish the base feature'
        }

        It 'says gh could not read the pull request, and rebases every commit as before' -Tag '#173' {
            $root = New-StackedRepo

            $r = Invoke-Update $root -Extra @('-GhCommand', (New-FakeGh -Pulls @{} -Fail))

            $r.Output | Should -Match 'gh could not read pull request #5'
            $r.Code | Should -Be 1 -Because 'the old commits of the base conflict with main, as before this change'
            Test-RebaseInProgress $root | Should -BeTrue
            git -C $root rebase --abort
        }
    }

    Context 'the changelog check after the union merge (AC-5)' {
        It 'fails when the line of the branch lands under a heading that is already released' -Tag '#166' {
            $root = New-Repo
            Add-ChangelogLine $root '- The branch line (#2).'
            Save-Commit $root 'Branch line for #2'
            Invoke-Git $root checkout --quiet main | Out-Null
            Invoke-Git $root tag v1.1.0 | Out-Null
            Invoke-Git $root checkout --quiet 1-change | Out-Null

            $r = Invoke-Update $root

            $r.Code | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match 'v1\.1\.0 is already released'
        }

        It 'fails when the union merge leaves a version heading twice' -Tag '#166' {
            $root = New-Repo
            Add-ChangelogLine $root "## v1.2.0 - 2026-04-02`n`n- The branch line (#2).`n" -After '# Changelog'
            Save-Commit $root 'Branch version for #2'
            Invoke-Git $root checkout --quiet main | Out-Null
            Add-ChangelogLine $root "## v1.2.0 - 2026-04-01`n`n- The main line (#3).`n" -After '# Changelog'
            Save-Commit $root 'Main version for #3'
            Invoke-Git $root checkout --quiet 1-change | Out-Null

            $r = Invoke-Update $root

            $r.Code | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match 'v1\.2\.0 appears 2 times'
        }

        It 'fails when the newest entry has the consumer steps line twice' -Tag '#166' {
            $root = New-Repo
            $steps = "`nWhat a consumer does when it takes this release:`n`n- Step of the {0}."
            Add-ChangelogLine $root ($steps -f 'branch')
            Save-Commit $root 'Branch step for #2'
            Invoke-Git $root checkout --quiet main | Out-Null
            Add-ChangelogLine $root ('- The main line (#3).' + ($steps -f 'main'))
            Save-Commit $root 'Main step for #3'
            Invoke-Git $root checkout --quiet 1-change | Out-Null

            $r = Invoke-Update $root

            $r.Code | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match 'What a consumer does when it takes this release: appears 2 times'
        }
    }
}
