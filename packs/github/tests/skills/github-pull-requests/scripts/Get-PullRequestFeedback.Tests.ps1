#requires -Version 7.4

BeforeAll { $script:ScriptFolder = $PSScriptRoot -replace '(?<=[\\/])tests(?=[\\/]skills[\\/][^\\/]+[\\/]scripts$)', '.apm' }

Describe 'Get-PullRequestFeedback' {
    BeforeAll {
        $script:ScriptUnderTest = Join-Path -Path $script:ScriptFolder -ChildPath 'Get-PullRequestFeedback.ps1'

        function global:gh {
            $global:FeedbackTest.Calls.Add(($args -join ' '))
            $global:LASTEXITCODE = 0
            $line = $args -join ' '
            if ($global:FeedbackTest.Fail) {
                Write-Error 'HTTP 401: Bad credentials' -ErrorAction Continue
                $global:LASTEXITCODE = 1
                return
            }
            if ($line -match '^pr view') {
                if ($global:FeedbackTest.LaterPr.Count -gt 0 -and @($global:FeedbackTest.Calls | Where-Object { $_ -match '^pr view' }).Count -gt 1) {
                    return $global:FeedbackTest.LaterPr.Dequeue()
                }
                return $global:FeedbackTest.Pr
            }
            if ($line -match '^api \S+/commits/\S+/check-runs') {
                if ($global:FeedbackTest.FailCheckRuns) {
                    Write-Error 'HTTP 500: Server error' -ErrorAction Continue
                    $global:LASTEXITCODE = 1
                    return
                }
                return $global:FeedbackTest.CheckRuns
            }
            if ($line -match '^api \S+/actions/runs ') {
                if ($global:FeedbackTest.FailRuns) {
                    Write-Error 'HTTP 500: Server error' -ErrorAction Continue
                    $global:LASTEXITCODE = 1
                    return
                }
                if ($global:FeedbackTest.LaterRuns.Count -gt 0 -and @($global:FeedbackTest.Calls | Where-Object { $_ -match '^api \S+/actions/runs ' }).Count -gt 1) {
                    return $global:FeedbackTest.LaterRuns.Dequeue()
                }
                return $global:FeedbackTest.Runs
            }
            if ($line -match '^api \S+/check-runs/(\d+)/annotations') {
                if ($global:FeedbackTest.FailAnnotations) {
                    Write-Error 'HTTP 500: Server error' -ErrorAction Continue
                    $global:LASTEXITCODE = 1
                    return
                }
                return $global:FeedbackTest.Annotations[$Matches[1]]
            }
            if ($line -match '^api graphql' -and $line -match 'cursor=(\S+)') { return $global:FeedbackTest.ThreadPages[$Matches[1]] }
            if ($line -match '^api graphql') { return $global:FeedbackTest.Threads }
        }

        function New-PrJson {
            param([object[]]$Checks, [string]$CommittedDate = '2026-09-23T10:00:00Z')
            ConvertTo-Json -Depth 8 -InputObject @{
                number            = 42
                headRefOid        = 'head1'
                commits           = @(@{ oid = 'head1'; committedDate = $CommittedDate })
                statusCheckRollup = @($Checks)
            }
        }

        function New-Check {
            param([string]$Status = 'COMPLETED', [string]$Conclusion = 'SUCCESS')
            @{ __typename = 'CheckRun'; name = 'build-and-test'; status = $Status; conclusion = $Conclusion; detailsUrl = 'https://github.com/contoso/portal/actions/runs/11/job/12' }
        }

        function New-ThreadsJson {
            param([object[]]$Threads = @(), [object[]]$Comments = @(), [string]$NextCursor = '')
            $pageInfo = @{ hasNextPage = [bool]$NextCursor; endCursor = $(if ($NextCursor) { $NextCursor } else { $null }) }
            ConvertTo-Json -Depth 12 -InputObject @{ data = @{ repository = @{ pullRequest = @{ reviewThreads = @{ pageInfo = $pageInfo; nodes = @($Threads) }; comments = @{ nodes = @($Comments) } } } } }
        }

        function New-Thread {
            param([string]$Id, [string]$Login, [string]$Type, [string]$Content)
            @{ id = $Id; isResolved = $false; isOutdated = $false; path = 'src/a.cs'; line = 3
                comments = @{ nodes = @(@{ author = @{ __typename = $Type; login = $Login }; body = $Content; createdAt = '2026-09-23T10:05:00Z'; originalCommit = @{ oid = 'head1' } }) }
            }
        }

        function New-CheckRunsJson {
            param([object[]]$Runs = @())
            ConvertTo-Json -Depth 8 -InputObject @{ total_count = @($Runs).Count; check_runs = @($Runs) }
        }

        function New-CheckRun {
            param([long]$Id, [string]$Name = 'build-and-test', [string]$Conclusion = 'success', [int]$Count = 1)
            @{ id = $Id; name = $Name; status = 'completed'; conclusion = $Conclusion; output = @{ annotations_count = $Count } }
        }

        function New-RunsJson {
            param([string[]]$Status = @())
            ConvertTo-Json -Depth 5 -InputObject @{ total_count = @($Status).Count; workflow_runs = @($Status | ForEach-Object { @{ id = 21; name = 'pr'; head_sha = 'head1'; status = $_ } }) }
        }

        function New-AnnotationsJson {
            param([object[]]$Items)
            ConvertTo-Json -Depth 5 -InputObject @($Items)
        }

        function New-Annotation {
            param([string]$Path = 'tools/Get-X.ps1', [int]$Line = 69, [string]$Message = 'C13: PSUseSingularNouns (Warning): x')
            @{ path = $Path; start_line = $Line; end_line = $Line; annotation_level = 'warning'; title = ''; message = $Message }
        }

        function Invoke-Feedback {
            param([hashtable]$Extra = @{})
            $out = & $script:ScriptUnderTest -PullRequestId 42 -Repository 'contoso/portal' @Extra 2>&1 | Out-String
            [pscustomobject]@{ Code = $LASTEXITCODE; Output = $out }
        }
    }

    BeforeEach {
        $global:FeedbackTest = @{
            Calls   = [System.Collections.Generic.List[string]]::new()
            Fail    = $false
            Pr      = New-PrJson -Checks @(New-Check)
            LaterPr = [System.Collections.Generic.Queue[string]]::new()
            Threads = New-ThreadsJson
            ThreadPages = @{}
            CheckRuns   = New-CheckRunsJson
            Annotations = @{}
            FailCheckRuns = $false
            FailAnnotations = $false
            Runs      = New-RunsJson
            LaterRuns = [System.Collections.Generic.Queue[string]]::new()
            FailRuns  = $false
        }
    }

    AfterAll {
        Remove-Item -Path Function:\gh -ErrorAction SilentlyContinue
        Remove-Variable -Name FeedbackTest -Scope Global -ErrorAction SilentlyContinue
    }

    It 'reads the checks with gh pr view and the threads with gh api graphql' {
        $r = Invoke-Feedback

        $r.Code | Should -Be 0
        $calls = $global:FeedbackTest.Calls
        @($calls | Where-Object { $_ -match '^pr view 42 --repo contoso/portal --json number,headRefOid,commits,statusCheckRollup$' }).Count | Should -Be 1
        @($calls | Where-Object { $_ -match '(?s)^api graphql -f query=.*reviewThreads.* -F owner=contoso -F name=portal -F number=42$' }).Count | Should -Be 1
    }

    It 'is ready when every check is done' {
        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        $report.State | Should -Be 'ready'
        $report.HeadCommit | Should -Be 'head1'
        $report.Checks[0].RunId | Should -Be 11
    }

    It 'counts a skipped or neutral check as passed' {
        $global:FeedbackTest.Pr = New-PrJson -Checks @((New-Check -Conclusion 'SKIPPED'), (New-Check -Conclusion 'NEUTRAL'))

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        @($report.Checks | Where-Object Status -EQ 'pass').Count | Should -Be 2
    }

    It 'is ready with a note when no check ran on a head commit older than the grace period' {
        $global:FeedbackTest.Pr = New-PrJson -Checks @()

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        $report.State | Should -Be 'ready'
        $report.Note | Should -Match 'No check ran on the head commit'
    }

    It 'is pending, not ready, when no check has registered yet on a new head commit' {
        $global:FeedbackTest.Pr = New-PrJson -Checks @() -CommittedDate (Get-Date).ToUniversalTime().ToString('o')

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        $report.State | Should -Be 'pending'
        $report.Note | Should -BeNullOrEmpty
    }

    It 'keeps polling with -Wait until the first check registers and is done' {
        $now = (Get-Date).ToUniversalTime().ToString('o')
        $global:FeedbackTest.Pr = New-PrJson -Checks @() -CommittedDate $now
        $global:FeedbackTest.LaterPr.Enqueue((New-PrJson -Checks @(New-Check -Status 'QUEUED' -Conclusion '') -CommittedDate $now))
        $global:FeedbackTest.LaterPr.Enqueue((New-PrJson -Checks @(New-Check) -CommittedDate $now))

        $report = (Invoke-Feedback -Extra @{ Wait = $true; PollSeconds = 0; TimeoutMinutes = 1 }).Output | ConvertFrom-Json

        $report.State | Should -Be 'ready'
        @($report.Checks).Count | Should -Be 1
        @($global:FeedbackTest.Calls | Where-Object { $_ -match '^pr view' }).Count | Should -Be 3
    }

    It 'returns ready with a note once the grace period passes with still no check' {
        $global:FeedbackTest.Pr = New-PrJson -Checks @() -CommittedDate (Get-Date).ToUniversalTime().ToString('o')

        $report = (Invoke-Feedback -Extra @{ Wait = $true; PollSeconds = 0; TimeoutMinutes = 1; NoCheckGraceMinutes = 0.01 }).Output | ConvertFrom-Json

        $report.State | Should -Be 'ready'
        $report.Note | Should -Match 'No check ran on the head commit'
    }

    It 'is pending, not ready, when a run of the head commit is queued and no check shows yet' {
        $global:FeedbackTest.Pr = New-PrJson -Checks @()
        $global:FeedbackTest.Runs = New-RunsJson -Status 'queued'

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        $report.State | Should -Be 'pending'
        $report.Note | Should -BeNullOrEmpty
        @($global:FeedbackTest.Calls | Where-Object { $_ -eq 'api repos/contoso/portal/actions/runs -X GET -f head_sha=head1 -f per_page=100' }).Count | Should -Be 1
    }

    It 'is pending when the checks shown have passed but another run of the head commit is still in progress' {
        $global:FeedbackTest.Runs = New-RunsJson -Status 'completed', 'in_progress'

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        $report.State | Should -Be 'pending'
    }

    It 'keeps polling with -Wait while a run of the head commit is queued, and is ready once its checks are done' {
        $global:FeedbackTest.Pr = New-PrJson -Checks @()
        $global:FeedbackTest.Runs = New-RunsJson -Status 'queued'
        $global:FeedbackTest.LaterPr.Enqueue((New-PrJson -Checks @(New-Check)))
        $global:FeedbackTest.LaterRuns.Enqueue((New-RunsJson -Status 'completed'))

        $report = (Invoke-Feedback -Extra @{ Wait = $true; PollSeconds = 0; TimeoutMinutes = 1 }).Output | ConvertFrom-Json

        $report.State | Should -Be 'ready'
        @($global:FeedbackTest.Calls | Where-Object { $_ -match '^pr view' }).Count | Should -Be 2
    }

    It 'counts the no-check grace from the start of the wait when the head commit is older' {
        $global:FeedbackTest.Pr = New-PrJson -Checks @()
        $global:FeedbackTest.LaterPr.Enqueue((New-PrJson -Checks @(New-Check)))

        $report = (Invoke-Feedback -Extra @{ Wait = $true; PollSeconds = 0; TimeoutMinutes = 1 }).Output | ConvertFrom-Json

        $report.State | Should -Be 'ready'
        $report.Note | Should -BeNullOrEmpty
        @($global:FeedbackTest.Calls | Where-Object { $_ -match '^pr view' }).Count | Should -Be 2
    }

    It 'exits 2 and prints no report when the workflow runs cannot be read' {
        $global:FeedbackTest.FailRuns = $true

        $r = Invoke-Feedback

        $r.Code | Should -Be 2
        $r.Output | Should -Not -Match '"State"'
    }

    It 'reads every page of review threads when GitHub has more than one page' {
        $global:FeedbackTest.Threads = New-ThreadsJson -Threads @(New-Thread -Id 'T1' -Login 'a-reviewer' -Type 'User' -Content 'one') -NextCursor 'page2'
        $global:FeedbackTest.ThreadPages['page2'] = New-ThreadsJson -Threads @(New-Thread -Id 'T2' -Login 'a-reviewer' -Type 'User' -Content 'two')

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        @($report.OpenThreads.Id) | Should -Be @('T1', 'T2')
        @($global:FeedbackTest.Calls | Where-Object { $_ -match '(?s)^api graphql .* -f cursor=page2$' }).Count | Should -Be 1
    }

    It 'lists the open threads by source' {
        $global:FeedbackTest.Threads = New-ThreadsJson -Threads @(
            (New-Thread -Id 'T1' -Login 'review-helper' -Type 'Bot' -Content 'bug')
            (New-Thread -Id 'T2' -Login 'a-reviewer' -Type 'User' -Content 'rename')
            (New-Thread -Id 'T3' -Login 'github-actions' -Type 'Bot' -Content 'gitleaks found a secret')
        )

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        @($report.OpenThreads).Count | Should -Be 3
        ($report.OpenThreads | Where-Object Id -EQ 'T3').Kind | Should -Be 'gitleaks'
        ($report.OpenThreads | Where-Object Id -EQ 'T3').Author | Should -Be 'github-actions[bot]'
        $report.Summary | Should -Match '3 open thread'
    }

    It 'lists a bot comment since the head commit, such as a quality gate summary' {
        $global:FeedbackTest.Threads = New-ThreadsJson -Comments @(@{ id = 'C1'; author = @{ __typename = 'Bot'; login = 'sonarqubecloud' }; body = 'Quality Gate failed on sonarcloud.io'; createdAt = '2026-09-23T10:20:00Z' })

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        $report.BotComments[0].Kind | Should -Be 'sonarcloud'
        $report.Summary | Should -Match '1 new bot comment'
    }

    It 'polls again with -Wait until the checks are no longer pending' {
        $global:FeedbackTest.Pr = New-PrJson -Checks @(New-Check -Status 'IN_PROGRESS' -Conclusion '')
        $global:FeedbackTest.LaterPr.Enqueue((New-PrJson -Checks @(New-Check)))

        $report = (Invoke-Feedback -Extra @{ Wait = $true; PollSeconds = 0; TimeoutMinutes = 1 }).Output | ConvertFrom-Json

        $report.State | Should -Be 'ready'
        @($global:FeedbackTest.Calls | Where-Object { $_ -match '^pr view' }).Count | Should -Be 2
    }

    It 'exits 2 and prints no report when gh fails' {
        $global:FeedbackTest.Fail = $true

        $r = Invoke-Feedback

        $r.Code | Should -Be 2
        $r.Output | Should -Not -Match '"State"'
    }

    It 'lists the warnings of a passed check with file, line, level, message and check name, and counts them' {
        $global:FeedbackTest.CheckRuns = New-CheckRunsJson -Runs @(New-CheckRun -Id 11 -Name 'gates')
        $global:FeedbackTest.Annotations['11'] = New-AnnotationsJson -Items @(New-Annotation)

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        @($report.Annotations).Count | Should -Be 1
        $report.Annotations[0].Path | Should -Be 'tools/Get-X.ps1'
        $report.Annotations[0].Line | Should -Be 69
        $report.Annotations[0].Level | Should -Be 'warning'
        $report.Annotations[0].Message | Should -Be 'C13: PSUseSingularNouns (Warning): x'
        $report.Annotations[0].Check | Should -Be 'gates'
        $report.Annotations[0].Kind | Should -Be 'annotation'
        $report.Summary | Should -Match '; 1 annotation\(s\)$'
    }

    It 'lists a warning once when two checks report it on the same line' {
        $global:FeedbackTest.CheckRuns = New-CheckRunsJson -Runs @((New-CheckRun -Id 11 -Name 'job-a'), (New-CheckRun -Id 12 -Name 'job-b'))
        $global:FeedbackTest.Annotations['11'] = New-AnnotationsJson -Items @(New-Annotation -Path '.github' -Line 2 -Message 'Node.js 20 is deprecated')
        $global:FeedbackTest.Annotations['12'] = New-AnnotationsJson -Items @(New-Annotation -Path '.github' -Line 2 -Message 'Node.js 20 is deprecated')

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        @($report.Annotations).Count | Should -Be 1
        $report.Annotations[0].Check | Should -Be 'job-a'
        $report.Summary | Should -Match '; 1 annotation\(s\)$'
    }

    It 'reads the check runs of the head commit once, also when -Wait polls the checks several times' {
        $now = (Get-Date).ToUniversalTime().ToString('o')
        $global:FeedbackTest.Pr = New-PrJson -Checks @(New-Check -Status 'IN_PROGRESS' -Conclusion '') -CommittedDate $now
        $global:FeedbackTest.LaterPr.Enqueue((New-PrJson -Checks @(New-Check -Status 'IN_PROGRESS' -Conclusion '') -CommittedDate $now))
        $global:FeedbackTest.LaterPr.Enqueue((New-PrJson -Checks @(New-Check) -CommittedDate $now))

        $null = Invoke-Feedback -Extra @{ Wait = $true; PollSeconds = 0; TimeoutMinutes = 1 }

        $runCalls = @($global:FeedbackTest.Calls | Where-Object { $_ -match 'check-runs' })
        $runCalls.Count | Should -Be 1
        $runCalls[0] | Should -Be 'api repos/contoso/portal/commits/head1/check-runs?filter=all&per_page=100&page=1'
        @($global:FeedbackTest.Calls | Where-Object { $_ -match '^pr view' }).Count | Should -BeGreaterThan 1
    }

    It 'reads no annotation of a failed check' {
        $global:FeedbackTest.CheckRuns = New-CheckRunsJson -Runs @((New-CheckRun -Id 11 -Conclusion 'failure'), (New-CheckRun -Id 12 -Name 'other'))
        $global:FeedbackTest.Annotations['11'] = New-AnnotationsJson -Items @(New-Annotation -Message 'from the failed run')
        $global:FeedbackTest.Annotations['12'] = New-AnnotationsJson -Items @(New-Annotation -Message 'from the passed run')

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        @($report.Annotations.Message) | Should -Be @('from the passed run')
        @($global:FeedbackTest.Calls | Where-Object { $_ -match '/check-runs/11/annotations' }).Count | Should -Be 0
        @($global:FeedbackTest.Calls | Where-Object { $_ -eq 'api repos/contoso/portal/check-runs/12/annotations?per_page=100&page=1' }).Count | Should -Be 1
    }

    It 'exits 2 and prints no report when the check runs cannot be read' {
        $global:FeedbackTest.FailCheckRuns = $true

        $r = Invoke-Feedback

        $r.Code | Should -Be 2
        $r.Output | Should -Not -Match '"State"'
    }

    It 'exits 2 and prints no report when the annotations of a check cannot be read' {
        $global:FeedbackTest.CheckRuns = New-CheckRunsJson -Runs @(New-CheckRun -Id 11)
        $global:FeedbackTest.FailAnnotations = $true

        $r = Invoke-Feedback

        $r.Code | Should -Be 2
        $r.Output | Should -Not -Match '"State"'
    }

    It 'reads no check run when the pull request reports no head commit' {
        $global:FeedbackTest.Pr = ConvertTo-Json -Depth 8 -InputObject @{ number = 42; headRefOid = ''; commits = @(); statusCheckRollup = @(New-Check) }

        $report = (Invoke-Feedback).Output | ConvertFrom-Json

        @($report.Annotations).Count | Should -Be 0
        @($global:FeedbackTest.Calls | Where-Object { $_ -match 'check-runs' }).Count | Should -Be 0
    }
}
