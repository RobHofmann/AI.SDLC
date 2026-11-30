#requires -Version 7.4
BeforeAll { $script:ScriptFolder = $PSScriptRoot -replace '(?<=[\\/])tests(?=[\\/]skills[\\/][^\\/]+[\\/]scripts$)', '.apm' }

Describe 'Invoke-IssuePreflight' {
    BeforeAll {
        $script:ScriptUnderTest = Join-Path -Path $script:ScriptFolder -ChildPath 'Invoke-IssuePreflight.ps1'
        $script:NoGh = 'gh-absent-for-test'
    }

    It 'returns one NEEDS-GH row and runs nothing when gh cannot read issues' {
        $rows = @(& $script:ScriptUnderTest -RepoRoot $TestDrive -GhCommand $script:NoGh 6>$null)

        $rows.Count | Should -Be 1
        $rows[0].Check | Should -Be 'IssueContract (story + ADR)'
        $rows[0].Status | Should -Be 'NEEDS-GH'
    }

    Context 'on a git branch, without gh' {
        BeforeAll {
            $script:Repo = Join-Path $TestDrive 'repo'
            New-Item -ItemType Directory -Path $script:Repo -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $script:Repo 'aisdlc.json') -Value '{ "tracker": { "repository": "contoso/portal" } }'
            git -C $script:Repo init -q -b main 2>$null
            git -C $script:Repo -c user.name=t -c user.email=t@example.com add . 2>$null
            git -C $script:Repo -c user.name=t -c user.email=t@example.com commit -q -m init 2>$null

            $script:SavedKey = [Environment]::GetEnvironmentVariable('PR_STORY_KEY')
            [Environment]::SetEnvironmentVariable('PR_STORY_KEY', $null)
        }

        AfterAll {
            [Environment]::SetEnvironmentVariable('PR_STORY_KEY', $script:SavedKey)
        }

        It 'returns a FAIL row that names the branch, for a branch with no story key' {
            git -C $script:Repo checkout -q -B feature/no-key 2>$null

            $rows = @(& $script:ScriptUnderTest -RepoRoot $script:Repo -GhCommand $script:NoGh 6>$null)

            $rows.Count | Should -Be 1
            $rows[0].Status | Should -Be 'FAIL'
            $rows[0].Detail | Should -Match 'feature/no-key'
            $rows[0].Detail | Should -Match 'PR_STORY_KEY'
            $rows[0].Detail | Should -Match 'title or body'
        }

        It 'returns a SKIP row on main when git.allowTrunkPush is on, and a FAIL row when it is off' {
            git -C $script:Repo checkout -q -B main 2>$null
            $rows = @(& $script:ScriptUnderTest -RepoRoot $script:Repo -GhCommand $script:NoGh 6>$null)
            $rows[0].Status | Should -Be 'FAIL'

            $config = Join-Path $script:Repo 'aisdlc.json'
            $saved = Get-Content -LiteralPath $config -Raw
            try {
                Set-Content -LiteralPath $config -Value '{ "tracker": { "repository": "contoso/portal" }, "git": { "allowTrunkPush": true } }'
                $rows = @(& $script:ScriptUnderTest -RepoRoot $script:Repo -GhCommand $script:NoGh 6>$null)
                $rows.Count | Should -Be 1
                $rows[0].Status | Should -Be 'SKIP'
                $rows[0].Detail | Should -Match 'git.allowTrunkPush'

                git -C $script:Repo checkout -q -B feature/no-key 2>$null
                $rows = @(& $script:ScriptUnderTest -RepoRoot $script:Repo -GhCommand $script:NoGh 6>$null)
                $rows[0].Status | Should -Be 'FAIL' -Because 'the setting only covers main and master'
            }
            finally { Set-Content -LiteralPath $config -Value $saved -NoNewline }
        }

        Context 'on an update branch (#114)' {
            BeforeAll {
                $script:Update = Join-Path $TestDrive 'update-repo'
                New-Item -ItemType Directory -Path $script:Update -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $script:Update 'aisdlc.json') -Value '{ "tracker": { "repository": "contoso/portal", "acceptedRepositories": ["contoso/ai-sdlc"] } }'
                git -C $script:Update init -q -b main 2>$null
                git -C $script:Update -c user.name=t -c user.email=t@example.com add . 2>$null
                git -C $script:Update -c user.name=t -c user.email=t@example.com commit -q -m init 2>$null
                git -C $script:Update update-ref refs/remotes/origin/main HEAD
                $script:Commit = { param($Branch, $Message)
                    git -C $script:Update checkout -q -B $Branch origin/main 2>$null
                    Set-Content -LiteralPath (Join-Path $script:Update "$([guid]::NewGuid().ToString('n')).txt") -Value 'x'
                    git -C $script:Update add . 2>$null
                    git -C $script:Update -c user.name=t -c user.email=t@example.com commit -q -m $Message 2>$null
                }
            }

            It 'returns a SKIP row that names the accepted repository, when a commit of an ai-sdlc-v branch refers to its story' {
                & $script:Commit 'ai-sdlc-v2.0.1' "Take the shared AI-SDLC at v2.0.1`n`nRefs contoso/ai-sdlc#42"

                $rows = @(& $script:ScriptUnderTest -RepoRoot $script:Update -GhCommand $script:NoGh 6>$null)

                $rows.Count | Should -Be 1
                $rows[0].Status | Should -Be 'SKIP'
                $rows[0].Detail | Should -Match 'contoso/ai-sdlc#42'
                $rows[0].Detail | Should -Match 'tracker.acceptedRepositories'
            }

            It 'still fails an ai-sdlc-v branch whose commits refer to a repository that is not accepted, or to no story' {
                & $script:Commit 'ai-sdlc-v2.0.2' "Take the shared AI-SDLC at v2.0.2`n`nRefs contoso/elsewhere#42"
                @(& $script:ScriptUnderTest -RepoRoot $script:Update -GhCommand $script:NoGh 6>$null)[0].Status | Should -Be 'FAIL'

                & $script:Commit 'ai-sdlc-v2.0.3' 'Take the shared AI-SDLC at v2.0.3'
                @(& $script:ScriptUnderTest -RepoRoot $script:Update -GhCommand $script:NoGh 6>$null)[0].Status | Should -Be 'FAIL'
            }

            It 'still fails another branch with no story key, even when a commit refers to an accepted story' {
                & $script:Commit 'feature/no-key' "A change`n`nRefs contoso/ai-sdlc#42"

                @(& $script:ScriptUnderTest -RepoRoot $script:Update -GhCommand $script:NoGh 6>$null)[0].Status | Should -Be 'FAIL'
            }
        }

        It 'returns NEEDS-GH for a branch that names a story key' {
            git -C $script:Repo checkout -q -B 1234-a-change 2>$null

            $rows = @(& $script:ScriptUnderTest -RepoRoot $script:Repo -GhCommand $script:NoGh 6>$null)

            $rows.Count | Should -Be 1
            $rows[0].Status | Should -Be 'NEEDS-GH'
        }
    }

    Context 'with gh signed in' {
        BeforeAll {
            $script:Skills = Join-Path $TestDrive 'skills'
            $script:Copy = Join-Path $script:Skills 'check-pr-contract' 'scripts'
            $gates = Join-Path $script:Skills 'ai-sdlc-gates' 'scripts'
            New-Item -ItemType Directory -Path $script:Copy, $gates -Force | Out-Null
            Copy-Item -LiteralPath $script:ScriptUnderTest -Destination $script:Copy
            $realGates = Join-Path $script:ScriptFolder '..' '..' 'ai-sdlc-gates' 'scripts'
            if (-not (Test-Path -LiteralPath $realGates)) { $realGates = Join-Path $script:ScriptFolder '..' '..' '..' '..' '..' '..' 'core' '.apm' 'skills' 'ai-sdlc-gates' 'scripts' }
            Copy-Item -LiteralPath (Join-Path $realGates 'AiSdlcConfig.psm1') -Destination $gates

            $script:FakeGh = Join-Path $TestDrive 'fake-gh.ps1'
            Set-Content -LiteralPath $script:FakeGh -Value 'exit 0'
        }

        It 'reads <Status> when the contract check exits <Code>' -ForEach @(
            @{ Code = 0; Status = 'PASS' }
            @{ Code = 1; Status = 'FAIL' }
            @{ Code = 2; Status = 'REVIEW' }
        ) {
            Set-Content -LiteralPath (Join-Path $script:Copy 'Check-PrStoryContract.ps1') -Value "exit $Code"

            $rows = @(& (Join-Path $script:Copy 'Invoke-IssuePreflight.ps1') -RepoRoot $TestDrive -GhCommand $script:FakeGh 6>$null)

            $rows.Count | Should -Be 1
            $rows[0].Status | Should -Be $Status
        }
    }

    It 'is the preflight the github-issues pack declares' {
        $manifest = Get-Content -LiteralPath (Join-Path $script:ScriptFolder '..' 'gates.json') -Raw | ConvertFrom-Json
        $manifest.package | Should -Be 'github-issues'
        $manifest.preflight | Should -Be 'scripts/Invoke-IssuePreflight.ps1'
    }
}
