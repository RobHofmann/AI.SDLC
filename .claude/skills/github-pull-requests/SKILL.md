---
name: github-pull-requests
kind: knowledge
user-invocable: false
description: >
  How a pull request is opened and checked on GitHub: gh auth login, gh and gh api, the helpers
  New-PullRequest.ps1 and Update-PullRequest.ps1, the description traps, the read-back and the link to
  the issue. Use whenever a pull request is opened or updated ("open the PR for my branch", "create
  the pull request"), or when a gh call fails on auth. Do NOT use for the build (implement), the
  review threads (fix-pr-feedback) or the story (write-story).
---

# GitHub pull requests

Use this at the PR preflight and at the end of the loop. `implement`, `refactor`, `fix-pr-feedback`, `adopt-docs`,
`write-platform-note`, `write-pipeline`, `write-prd`, `write-hypothesis`, `draw-customer-journey` and
`write-research-summary` load it before they push, and `fix-bug` through `implement`. After a standalone run, `write-adr`,
`update-constitution`, `write-docs`, `add-gate`, `capture-learning` and `write-api-spec` load it too. The push and the pull request run with no prompt. Checkpoint Bravo is the person's review of the pull request on GitHub ([orchestration.md](/.claude/skills/ai-sdlc-handbook/references/orchestration.md)).
A push to `main` or `master` is refused, unless the repository sets `git.allowTrunkPush` in `aisdlc.json`. The link from the PR to its story is a tracker update, so it joins the
one list of tracker updates for the run. The agent opens the pull request as a draft request for review; it never
publishes, approves, reviews with approval, or merges one (C09, ADR 0024). A hook refuses `gh pr merge`, a merge call
through `gh api`, `gh pr ready` and the `markPullRequestReadyForReview` mutation.

## The constants

- Read the repository from `github.repository` in aisdlc.json (`owner/name`); when it is empty, `gh` reads the git remote.
- Read the main branch from `github.trunk` in aisdlc.json, `main` by default.
- Pass `--repo <owner/name>` on a `gh` command when the repository is set; the scripts do this for you.

## Sign-in and tooling

- Sign in with `gh auth login`. Check it with `gh auth status`. Do not keep a token in a file.
- Use the `gh` CLI: `gh pr`, `gh run`, `gh issue`, and `gh api` for an endpoint with no command of its own,
  such as review threads (GraphQL) or rulesets (REST).
- `scripts/Initialize-GitHub.ps1` is the setup step of this pack. It checks that `gh` is installed and
  signed in, and gives a WARN row with the command to run when it is not. It never fails the setup.
- An auth error (`HTTP 401`, `gh auth login` in the message) means a new `gh auth login`, not a token.

## The preflight and the Copilot review

Before the first code change, check that a working pull request path exists, so the last step cannot
dead-end. `scripts/Request-CopilotReview.ps1 -Id <number>` asks Copilot for a review, after your own push
only. Both are in [the pull request path and the Copilot review](references/pr-path-and-copilot.md).

## Opening the pull request

- Call the helper from PowerShell, not from bash with a `@'...'@` here-string; bash lets the `@` markers slip into the description.
- The helper opens the pull request as a draft (`gh pr create --draft`) and puts a `## Before you publish`
  block at the top of the description, once. The block tells the person to read the code and do the steps
  under "For you" before they publish it. Only the person publishes the draft, with Ready for review (ADR 0024).
  Do not write that block in the description you pass. The helper removes every `## Before you publish`
  section of the caller, but keeps a line such as `Fixes #n` in it, and adds the standard one once.
- Pass the description with `-DescriptionFile temp/pr.md`, the evidence record you wrote in `temp/`. Under
  `pwsh -NoProfile -File` every argument is a string, so a multi-line `-Description` built from a file
  does not work there. Pass `-Description` or `-DescriptionFile`, not both.
- The helper passes the description as a file (`gh pr create --body-file <file>`). It reads the PR back
  with `gh pr view --json`, and throws on a lost line, a cut-off or an empty description.
- Right after the create, the helper asks Copilot for the first review with `Request-CopilotReview.ps1
  -Force`, unless you pass `-SkipCopilotReview`. A failed request is a warning, never a failure.
- The description is the evidence record from `temp/`: the `## For you` list, then each criterion that is
  [Done](/.claude/skills/ai-sdlc-handbook/references/orchestration.md#done-or-for-you), then every check
  result. It also holds every finding, fixed or declined, the ADRs, and what was not checked. It ends with a `## Merge danger` part: the door (one-way or
  two-way) and the blast radius in one word, as the evidence record in orchestration.md shows.
- The description says `Fixes #n` for the story of the branch, so GitHub links the PR to the issue and
  closes it on the merge. The helper reminds you when the line is missing.
- Nothing in the title, description, branch or commits names an AI tool.

## If you call gh directly

- `--body` with one multi-line string can lose lines or quotes on the way through the shell. Use
  `--body-file <file>`, and stay under the 65536 characters that GitHub takes.

## The read-back

Read the PR back with `gh pr view <number> --json number,url,title,body,isDraft` and measure the body in
PowerShell. `gh pr list` shows no body, so it cannot prove anything. An empty, title-length or
first-heading-only description is a hard failure: fix it with `Update-PullRequest.ps1` before you go on.

**The title and the description are the agent's to keep true, at any time, with no prompt.**
`scripts/Update-PullRequest.ps1 -Id <number>` takes `-Title`, `-Description` (or `-DescriptionFile`, for a multi-line text) or both, applies the rules
above, and reads the result back. On a draft it keeps the `## Before you publish` block at the top of a new
description. It passes nothing else to `gh pr edit`, so it can never add a reviewer, change the base or mark
the pull request ready. Keep `gh pr edit` itself behind a prompt. Use it when the
branch has an open pull request already: `New-PullRequest.ps1` only calls `gh pr create`, which fails on a second one.

## After the pull request is open

The PR feedback loop uses two scripts, both signed in through `gh auth login`:

- `Get-PullRequestFeedback.ps1 -Wait` waits for the checks of the head commit (`-ReturnOnReview`: also for a
  bot review thread on that commit). Then it lists the unresolved review threads tagged `sonarcloud`, `gitleaks`,
  `bot` or `human`, the failed checks with their run id, the new bot comments and the check annotations. It reads every page.
  Each thread has `Answered`: the signed-in `gh` login replied last and did not start it.
  It stays `pending` while a run of the head commit is queued or runs. With no check and no open run, it waits 3 minutes (`-NoCheckGraceMinutes`, with `-Wait` from its own start), then says `ready` with a `Note`.
- `Reply-PullRequestThread.ps1` answers a thread through GraphQL. `-Resolve` resolves a thread a bot
  started (`sonarcloud`, `gitleaks` or `bot`); a thread a person started is never resolved (C09).

An author is a bot when its login ends in `[bot]`, such as `github-actions[bot]` or `sonarqubecloud[bot]`.
They and `Wait-WorkflowRun.ps1` share `PullRequestFeedback.psm1`: it makes the `gh` calls and tells which source a
thread came from. For any other workflow run, wait with `Wait-WorkflowRun.ps1 -RunId <ids> -Wait`, never a sleep loop.
It says `approval` when a run waits for a reviewer of an environment; that is a person's step.

Check that the story shows its PR: GitHub links them through `Fixes #n`. Otherwise put the PR URL on the story
through `write-story` in update mode (github-issues pack). The change is not done while the story does not show its PR.

## Sources

- [Delivery metrics](references/delivery-metrics.md) - what `Get-PrMetrics.ps1` counts about the pull requests, and how to read it.
- [The pull request path and the Copilot review](references/pr-path-and-copilot.md) - the preflight before a build, and when Copilot is asked.
- [Orchestration](/.claude/skills/ai-sdlc-handbook/references/orchestration.md) - Checkpoint Bravo, the evidence record and the PR feedback loop.
- [Run pre-flight](/.claude/skills/run-preflight/SKILL.md) - what runs before the push.

## Standing rules

Two rules hold in every run of every skill, and each is defined in one place:

- **Language.** Everything we keep is English, at CEFR B2 sentences and B1 words; chat follows the
  language the user writes in. See [language conventions](/.claude/skills/ai-sdlc-handbook/references/language.md).
- **Autolearn.** A lesson from this session that would change a future run goes to its durable home,
  proposed and never written in silence. See [autolearn](/.claude/skills/ai-sdlc-handbook/references/autolearn.md).
