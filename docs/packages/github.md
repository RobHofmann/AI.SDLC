---
units:
  - packs/github
---

# github

The `github` package supports opening, updating, checking, and reviewing pull requests on GitHub, and the GitHub Actions workflows of a repository.

## What it contains

### Skills

- `fix-pr-feedback` resolves pull request feedback from human reviews, bots, `gitleaks`, and SonarCloud.
- It fixes the findings, then `wrap-up` records the lessons before any thread is resolved.
- It waits for the checks of the pull request, then fixes findings and pushes changes.
- It repeats this loop until no bot finding remains open.
- It lives at `packs/github/.apm/skills/fix-pr-feedback/SKILL.md`.
- `github-pull-requests` explains how to open and check pull requests with the GitHub CLI (`gh`).
- It covers `gh auth status`, description handling, read-back checks, and pull request updates.
- It also covers the review threads of a pull request, read and resolved through the GraphQL API.
- It lives at `packs/github/.apm/skills/github-pull-requests/SKILL.md`.
- `write-pipeline` writes the GitHub Actions workflows of a repository in the shared layout.
- It runs only when a person calls it by name, and it loads `github-actions-conventions`.
- The files go on a branch named with the issue number. `wrap-up` commits them and runs the pre-flight; then the skill pushes and opens or updates the pull request.
- It lives at `packs/github/.apm/skills/write-pipeline/SKILL.md`, with its patterns in `references/`.
- `github-actions-conventions` is a knowledge skill: the layout and rules of a workflow. These are the files, the triggers, the read rights and the actions pinned to a full commit SHA. They also cover the pull request workflow with the composite action of the core.
- It applies to every change to workflow YAML, and it lives at `packs/github/.apm/skills/github-actions-conventions/SKILL.md`.

### Configuration and guidance

- `apm.yml` lives at `packs/github/apm.yml`.
- `gates.json` lives at `packs/github/.apm/skills/github-pull-requests/gates.json`.
- `delivery-metrics.md` asks whether the workflow delivers.
- It lives at `packs/github/.apm/skills/github-pull-requests/references/delivery-metrics.md`.

### Scripts

Scripts live under `packs/github/.apm/skills/github-pull-requests/scripts`.

- `Get-PrMetrics.ps1` reports weekly pull request metrics for how quickly changes reach `main`.
- `Get-PullRequestFeedback.ps1` reports whether the checks of a pull request are complete, and which review threads are open. After the wait it reads the annotations of the head commit once. So a warning on a check that passed, such as an advisory gate, reaches the feedback loop. It reads every run of a check, because a rerun of the failed jobs copies a passed job without its annotations. It skips a check that failed or still runs, and lists the same warning on the same line once. With `-Wait` it polls every 20 seconds. It also reads the workflow runs of the head commit. It stays `pending` while one is queued or still runs, because a queued run has no check yet. When no check has registered on the new commit yet, it waits 3 minutes before it says `ready`, with a note that no check ran. With `-Wait` those 3 minutes count from the start of the wait when the commit is older, such as after a rebase.
- `Initialize-GitHub.ps1` is the GitHub setup step used by `Install-AiSdlc.ps1`. It checks that `gh` is installed and signed in (`gh auth status`), and only advises. The allow rules of the pull request scripts and the `gh` calls are in the `allow` list of `gates.json`, which `Sync-AllowRules.ps1` of the core writes. Only the `pwsh -NoProfile -File` and `pwsh` forms are allowed, because a direct PowerShell call could pass a script block to a test-seam parameter. The direct forms are in `retiredAllow`, so an update removes them from a consumer.
- `New-PullRequest.ps1` creates a GitHub pull request as a draft, with a complete description that starts with a `## Before you publish` block. Then it asks Copilot for the first review, unless `-SkipCopilotReview` is passed ([ADR 0024](../adrs/0024-the-agent-opens-a-draft-pull-request-and-the-person-publishes-it.md)).
- `PullRequestDescription.psm1` passes a pull request description to `gh` through a file and checks that it arrived intact. `Add-PrPublishCheck` puts the `## Before you publish` block at the top of a draft description, once. The block sends the person to the "For you" list ([ADR 0035](../adrs/0035-an-agent-marks-a-criterion-done-on-recorded-proof.md)). An update of the description replaces an older text of the block, and keeps the lines under it, such as `Fixes #n` (#199). When a person edited the block, its end is not known. Then the update removes the text up to the next heading, but keeps each line that links an issue.
- `Request-CopilotReview.ps1` asks Copilot for a review with `gh pr edit --add-reviewer @copilot`. It asks when 20 or more lines changed since the commit Copilot last reviewed. It also asks when there is no Copilot review yet, when it cannot count, or with `-Force`. Binary files do not count, and a failed request is a warning. It reads the request back, because gh exits 0 even when GitHub drops it.
- `PullRequestFeedback.psm1` provides shared helpers for the pull request feedback loop.
- `Test-TreeTested.ps1` says whether a passing pull request run of a workflow already tested a tree. It writes `tested=true` or `tested=false` to the step output and always exits 0. A run from a fork does not count. With `-Step` it also writes `step=true` when that run ran a step whose name starts with the given text. That step must pass in every job that has it. A job can pass while it skips its main step, so a passing run alone does not prove the step ran. The pull request workflow of AI.SDLC uses it to skip the jobs that would test a tree again on a push to main ([ADR 0033](../adrs/0033-a-test-run-is-not-repeated-for-the-same-change.md)).
- `Set-BranchRuleset.ps1` sets the ruleset on the default branch: a pull request and the required status checks, and no force push or deletion. It asks for no approval, because the owner's merge is the approval. Pass more than one check as separate values to keep a comma in a check name. It also turns on the repository setting `delete_branch_on_merge`, so GitHub deletes the head branch of a merged pull request, and reads it back (#176). The handbook page `orchestration.md` says how the agent removes the local branch and its worktree after the merge.
- `Reply-PullRequestThread.ps1` replies to a pull request review thread. It resolves the thread only when a bot opened it, such as SonarQube Cloud, gitleaks or Copilot. A thread a person opened stays open for that person. `Get-PullRequestFeedback.ps1` marks a thread `Answered` when the signed-in `gh` login replied last and did not start it. So a bot thread the agent left for the person does not keep the loop going, but a reply from another person does.
- `Update-PullRequest.ps1` changes only the title or description of an existing pull request. On a draft it keeps the `## Before you publish` block at the top. It never publishes a draft.
- `Wait-WorkflowRun.ps1` waits for one or more workflow runs that are not pull request checks. It returns `ready` with each result. It polls every 20 seconds and fits one call in a ten-minute shell limit.

### Tests

Each test is `<Name>.Tests.ps1` under `packs/github/tests/skills/github-pull-requests/scripts`, at the path of its script under `.apm/` ([ADR 0015](../adrs/0015-the-tests-of-a-shared-package-live-outside-the-installed-package.md)).

## Dependencies

The pull request workflow uses the GitHub CLI (`gh`), signed in with the owner's own account. GitHub then sees the owner as the author, so the owner cannot approve; the owner's merge is the approval. The agent never merges on its own judgement. The agent opens a draft, and the person publishes it with Ready for review. An agent merge or publish runs only after the developer approves it in the permission prompt.

`github-pull-requests` reads the repository from `github.repository` in `aisdlc.json`, or from the git remote when it is empty.

`fix-pr-feedback` runs after `implement` opens a pull request and review results become available.

`fix-pr-feedback` calls `wrap-up` after it fixes the findings and before it pushes. `wrap-up` runs `capture-learning`, through its pull request entry, on the review while no thread is resolved yet. Then it commits and runs the pre-flight.

Use `wrap-up`, which runs `run-preflight`, for local gates instead of `fix-pr-feedback`.

Use `implement` to author changes instead of `fix-pr-feedback`.

## Related

- [How AI.SDLC is built](../overview.md) - where this pack sits among the packages.
- [core](core.md) - the package every repository installs next to this one.
- [github-issues](github-issues.md) - the tracker pack every repository installs next to this one.
- [Index](../index.md) - every page of this layer.
