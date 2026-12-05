---
story: "#181"
phase: governance
step: write-adr
intent:
  assumption: "the pull request build runs every test file, so a local run that is narrow loses no fault, it only finds some of them later"
  decision-drivers:
    - "a pre-flight that ran every test file took 9 to 10 minutes, measured three times on 2026-12-04 and 2026-12-05"
    - "after each rebase the pre-flight checked the whole branch again, though the change itself had passed"
    - "a push to main tested the tree that its pull request run had just tested, and took runners from the next pull request"
relates:
  preflight: core/.apm/skills/ai-sdlc-gates/scripts/Invoke-Preflight.ps1
  receipt: core/.apm/skills/ai-sdlc-gates/scripts/PreflightReceipt.psm1
  runner: tools/Invoke-PesterParallel.ps1
  tested: packs/github/.apm/skills/github-pull-requests/scripts/Test-TreeTested.ps1
  workflow: .github/workflows/pr.yml
  scope: docs/adrs/0020-a-local-run-checks-what-the-change-touches.md
because:
  preflight: "leaves the tests out after a rebase of the same change"
  receipt: "Find-RebasedReceipt finds the green receipt of the same patch"
  runner: "keeps the local run to the direct tests and a sample when a change reaches far"
  tested: "says whether a passing pull request run already tested a tree"
  workflow: "skips the jobs that would test a tree again on a push to main"
  scope: "this record narrows the local run that ADR 0020 set up"
---

# ADR 0033: A test run is not repeated for the same change

**Status:** Accepted
**Date:** 2026-12-05
**Supersedes:** none
**Superseded by:** none

## Context

[ADR 0020](0020-a-local-run-checks-what-the-change-touches.md) made the local run check what the change
touches, and the pull request build check everything. Three cases still ran the same tests again:

- A change to the test runner, or one that reached many test files, made the pre-flight run all 149 files:
  9 to 10 minutes on a 16-core computer.
- After a rebase on a newer main, the green receipt of the branch was no longer in the history of HEAD.
  So the pre-flight checked the whole branch again, though its change had passed.
- A merged pull request that was up to date with main gave main the tree its own pull request run had
  tested. The run of the push to main tested that tree again and took runners from the next pull request.

## Decision

- **The local run stays narrow.** `tools/Invoke-PesterParallel.ps1 -Changed` then runs the direct tests of
  the changed files and a fixed sample, not every file. That happens when the test runner changes, when a
  changed script has no test, or when a change reaches more than 25 test files. A deleted file no longer makes the tests run in full.
- **A green pre-flight survives a rebase.** `Find-RebasedReceipt` finds a passing receipt whose change has
  the same `git patch-id` as HEAD, on an older main. `Invoke-Preflight.ps1` then leaves the tests out and
  writes the receipt; the gates still run. Main only changes through pull requests with green required
  checks, so the commits a rebase brings in have passed CI.
- **A push to main does not test a tested tree again.** `Test-TreeTested.ps1` (github pack) finds a passing
  pull request run of the same tree, and the workflow then skips its test and gate jobs. A run from a fork
  does not count. The "Gate overlap" jobs skip only when that run also ran the overlap step and it passed
  in every share (#183). A pull request that left the overlap test out still gets it on main, as #169 set.

## Consequences

- A push waits about a minute on the pre-flight in nearly every case.
- Some faults show up in the pull request build, about 4 minutes after the push, not before it. These are
  a fault that only the full suite finds, and a fault that only shows when the rebased change meets the
  new main.
- The receipt of the push hook no longer always means that the tests ran on this exact commit. It means
  that they ran on this change, and the pull request build runs them on this commit.
- A push to main that merged an up-to-date pull request uses 1 runner for a few seconds instead of 17.

## Alternatives considered

- **Keep the full local run for a runner change.** Rejected: it cost 9 to 10 minutes each time, and CI
  runs the same files minutes later.
- **Reuse a receipt only when the tree is the same.** Rejected: a rebase always gives a new tree, so this
  would never apply.
- **Turn off the push trigger of the workflow.** Rejected: main would then have no run at all for a merge
  that was not up to date, and no "Gate overlap" run.

## Sources

- The measured pre-flights and CI runs in issue #181, PR #179 and PR #170.
- [Git patch-id](https://git-scm.com/docs/git-patch-id): a stable id for the same change at other line numbers.
- [GitHub REST API, workflow runs](https://docs.github.com/en/rest/actions/workflow-runs): the runs of a
  workflow by event and status, with their head commit.
