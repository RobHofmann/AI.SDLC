---
name: implement
kind: workflow
phase: create
persona: Developer
description: >
  The one way a change to product code is built, from a refined story to a tested pull request: walk,
  plan, branch, test-first build, agent review, wrap-up, push and the PR, then a loop on checks and
  bot threads until Checkpoint Bravo. Use whenever a request means writing or changing code:
  "implement #42", "add a field to the order", "build this". Do NOT use for a change with no code, a
  pure refactor (refactor), or to triage a bug (fix-bug).
---

# Implement (the build loop)

Owned by the **Developer** persona. Called as `/implement <n>`, or `/implement <n> manual` to stop
for the person at each main step. `<n>` is the issue number.

This skill is a lead, not a performer. It runs the build loop and hands each step to the skill or
agent that owns it. The main session walks, plans through the `architect` agent, builds through the
`builder` agent and reviews through the review agents. Then it runs `wrap-up`, which owns the docs,
the ADR check, the story, the lessons, the commit and the pre-flight. Then it pushes and opens or updates the pull
request itself. Each agent runs on its own model, so the session model matters
less: Sonnet is enough for the main session. It stops for a person only on the stop list, or at Checkpoint Bravo, the review of the pull
request it opened. The gates, the stop list and
the evidence record are defined once in
[orchestration.md](/.claude/skills/ai-sdlc-handbook/references/orchestration.md); this file follows them.

## Standing rules

Two rules hold in every run of every skill, and each is defined in one place:

- **Language.** Everything we keep is English, at CEFR B2 sentences and B1 words; chat follows the
  language the user writes in. See [language conventions](/.claude/skills/ai-sdlc-handbook/references/language.md).
- **Autolearn.** A lesson from this session that would change a future run goes to its durable home,
  proposed and never written in silence. See [autolearn](/.claude/skills/ai-sdlc-handbook/references/autolearn.md).

## The one entry for code

Every change to product code that adds or changes behaviour enters here. That is a plain request, a
`guide-me` report whose next step is the build, or a bug that `fix-bug` framed. A change that keeps the behaviour
enters through `refactor`. Do not edit product code inline from another skill or a plain request. The first usage report found this skill named by 16
others and run twice, while `wrap-up`, the repair for a change that skipped it, ran seven times.

## Start condition

Read the story first, with `gh issue view <n> --json title,body,state,labels,comments`. The loop runs
on its own only when the issue is open and carries the `refined` label and a `size:<n>` label.
Without both, stop and say what is missing: a story nobody refined has no agreed scope.
With no user story at all, run `write-story` first; it ends at Checkpoint Alpha. The same condition holds
for a bug that `fix-bug` hands over: a person refines the issue.

**Step-by-step mode:** with `manual`, the loop stops for the person at four points. It stops after
the walk, after the plan to confirm the seams, before the code of each test, and before the review
fixes. In step 5 the main session builds itself, one test at a time, instead of the `builder` agent.
The stops are in [orchestration.md](/.claude/skills/ai-sdlc-handbook/references/orchestration.md#step-by-step-mode).
Without `manual` the loop runs on its own as below, and stops only on the stop list.

**Every change gets a plan.** No size of change skips a step or a stop. The plan step is where the
seams, the reuse and the test class are decided, so it runs for a one-line fix too. For a small change
the plan may be a few lines in this thread. Only the story file depends on size (step 1).

## The loop

1. **Walk.** Hand the context walk to the `substrate-walker` agent on Sonnet. In Claude Code pass model `sonnet`.
   In Copilot always pass the `model` argument of the task tool, with the newest Sonnet in its model list.
   If you cannot run agents, run
   `walk-substrate` yourself. When the block says the agent could not read every comment, read them
   as `walk-substrate` says before the plan. Reuse a context block this thread already has. For a story of about 5
   points or more, or one that touches more than one component, write `docs/stories/<KEY>.md` (the issue number without `#`, such as `docs/stories/42.md`) from
   `references/story-context-template.md`. Link it from the area page it changes, and run `Build-DocsIndex.ps1`.
2. **Plan.** Hand the context block to the `architect` agent on Opus, to write the plan. In Claude Code pass model `opus`.
   In Copilot always pass the `model` argument of the task tool, with the newest Opus in its model list.
   The plan opens with the approach: in a few sentences, what the change does
   technically, where, the main design choice and why. Then it names the files to change, and every member of any closed set the change
   branches on. It also names the seams the tests go through, the test class each touched type's tests
   go in, and the reuse the walk found. A seam adds no product code (stop list). The agent returns the plan as text. Save it where the
   plan lives: the `## Tasks` section of `docs/stories/<KEY>.md` when the story has that file,
   otherwise this thread. If you cannot run agents, load `adr-conventions`, write the plan yourself
   and check it against the ADRs. A conflict with an ADR or clause that only a design change solves is
   a `[HIGH][DESIGN]` finding, so it is a stop. The build fixes any other break in step 5. When the `Size:` line of the plan is above the
   size limit (`pullRequest.sizeLimit` in aisdlc.json), stop before step 3. Propose a split into smaller
   stories, each with its own criteria, for `write-story`. With no limit set, go on.
3. **Branch.** Create the branch named for the story key (`42-short-name`) from an up-to-date base, unless you are
   already on it. Use `git switch --no-track -c <branch> <base>` so the new branch does not track the base.
   On its first push, use `git push --set-upstream origin <branch>`.
   Check that its upstream is `origin/<branch>`, never the base branch.
   Never build on `main`. Load the pull request skill of the installed pack
   (`github-pull-requests` in the github pack) and run its preflight now, so Checkpoint Bravo cannot
   dead-end.
4. **Contract.** When the change touches an HTTP surface, run `write-api-spec` (dotnet pack)
   before the code. Otherwise, or when that skill is not installed, say that no contract was written.
5. **Build test-first.** Hand the plan and the context block to the `builder` agent
   on Sonnet. In Claude Code pass model `sonnet`.
   In Copilot always pass the `model` argument of the task tool, with the newest Sonnet in its model list.
   It writes the failing test, sees it fail and makes it
   pass, then reports what it changed and the test result. Read its report and the diff before the
   next step. If you cannot run agents, or the agent cannot write files (as in Copilot CLI with
   `copilot -p`), do the build in this session. In that case, load
   [code-conventions](/.claude/skills/code-conventions/SKILL.md) and the convention skills of the files
   you touch, from its table of skills by file type. Then follow the builder's steps yourself. A "New
   story" draft in the report goes to the run's list of issue updates for `write-story`. Either way, tag
   each new test with the story key. Keep the build green with no new analyzer warnings on changed
   projects.
6. **Check.** Run the tests that map to the changed files, and
   `pwsh .claude/skills/ai-sdlc-gates/scripts/Invoke-LocalGates.ps1 -SkipTests`, until green. A changed test
   file runs itself. A changed script runs the test file next to it, and a changed project runs its test
   project. Run the full test command instead (`commands.test` in aisdlc.json) when a changed
   code file maps to no test. Do the same when a shared module or the test runner changed. The full pre-flight runs
   once inside `wrap-up` at step 11, with the full test run, the analyzer rules, the coverage ratchet and
   gitleaks. So nothing that the build loop leaves out reaches the push untested.
7. **Review.** Nothing is committed yet, so build the diff from the working tree. Run
   `git add --intent-to-add .`, so new files show, then write
   `git diff $(git merge-base origin/main HEAD)` to `temp/review.diff`, since the reviewers have no
   shell. Read the issue with `gh issue view <n> --json title,body,comments`, since the reviewers cannot.
   Then run two reviews side by side, each in its own agent:
   - **Spec.** Hand the `spec-reviewer` agent the diff, the title, body and comments of the issue, and
     the governing ADRs from the context block. It runs on Opus. In Claude Code pass model `opus`.
     In Copilot always pass the `model` argument of the task tool, with the newest Opus in its model list.
     It reports missing, unasked and wrong behaviour.
   - **Standards.** Hand the diff, with the story key, its acceptance criteria and the governing ADRs
     from the context block, to `code-reviewer`
     and `test-analyzer`. Both run on Sonnet. In Claude Code pass model `sonnet`.
     In Copilot always pass the `model` argument of the task tool, with the newest Sonnet in its model list.
     Each reads the convention skills of the changed files from the table in `code-conventions`.
     When the diff touches a security area, add `security-reviewer` on Opus. In Claude Code pass model `opus`.
     In Copilot always pass the `model` argument of the task tool, with the newest Opus in its model list.
     [The review step of orchestration.md](/.claude/skills/ai-sdlc-handbook/references/orchestration.md) lists the security areas.

   Keep the reports apart: never merge or rerank them into one list. If you cannot run agents, do both
   reviews yourself. Answer the three questions of the `spec-reviewer` agent as one report. Then load
   `code-conventions`, the convention skills of the changed files and each topic skill that fits, such
   as `blazor-authorization`, and review the diff as another. Say in the evidence record that the
   review ran inline. Fix each
   finding or decline it with a reason, then check again. Run `update-constitution` in check mode.
8. **Wrap up and record.** Check that the `Proof:` line of the plan names a test, an agent check or a
   step for a person for each acceptance criterion. When a criterion has none of them, stop and say
   so: nothing shows the change does what the story asks, so no pull request opens.
   Write the pull request description in `temp/` in the evidence record shape
   from orchestration.md. Put every criterion in the "For you" list for now, with its proof or step. The
   description names the model of the session and of each agent step, and keeps the
   spec review and the code review as two reports. Then run `wrap-up`, the single owner of the rest of the change. It searches
   the repository for what the change renamed or removed. It runs `write-docs` for both doc layers,
   with the `docs-reviewer` agent, and the ADR check through `write-adr`. It brings the story and the
   pull request contract in line, and runs the lessons step. It ends by committing and running
   `run-preflight` on that commit, so a green run writes the receipt `temp/preflight/<tree>.json`. Do
   not run any of those steps here, before or after it: a second commit has no receipt, and the push
   hook refuses it.
   After the green pre-flight, prove the criteria on that commit, as
   [Done or For you](/.claude/skills/ai-sdlc-handbook/references/orchestration.md#done-or-for-you) says:
   - **A criterion with a test.** Take the test from the `asserted by` line of the `test-analyzer`
     report and run it. A criterion without that line goes to "For you". When a named test changed after the
     `test-analyzer` report, ask `test-analyzer` again whether the test asserts the criterion. It runs
     on Sonnet. In Claude Code pass model `sonnet`.
     In Copilot always pass the `model` argument of the task tool, with the newest Sonnet in its model list.
   - **A criterion that no test can prove.** Hand the check to the agent the plan names, never to
     `builder`. Give it the criterion and the check, not the result you expect to read.

   Mark a criterion Done only when its proof holds, and move it to the Acceptance criteria section.
   Leave every other criterion in "For you", with the step and the result to expect. The description is
   in the git-ignored `temp/` folder, so the receipt stays valid.
9. **Push, pull request.** Push the story branch that `wrap-up` committed, with
    `git push origin <branch>`. That form, `--set-upstream` and `-u` run without a prompt for a branch
    that starts with the story number, or with the letter start of `tracker.keyPattern`, such as `ABC-`.
    Run the push as its own command, with no pipe, no redirect such as `2>&1` and no command after it.
    Anything after the branch name asks a person, and so does any other push. Open the pull
    request through the pull request skill of the installed pack (`New-PullRequest.ps1` in
    `github-pull-requests`), or update the one that is open (`Update-PullRequest.ps1`). Pass the
    description from step 8 with `-DescriptionFile temp/pr.md`. The script
    opens it as a draft with your own `gh` login, asks Copilot for the first review, and its body says `Fixes #n`. No
    confirmation: Checkpoint Bravo is the review, not the push. Never push to `main` or `master`; the push hook
    refuses it. Check the read-back. Then add the PR URL for the story to the run's list of issue
    updates (`write-story` in update mode, github-issues pack), which the person confirms once.
10. **Work the PR feedback.** Hand the PR to `fix-pr-feedback` (github pack) in loop mode.
    It waits for the PR checks and the review bots. It fixes and pushes until no bot finding
    is open. Then Checkpoint Bravo. The hand-over asks the person to read the changed code and to do
    the steps in the "For you" list. A person checks the draft on GitHub, publishes it with Ready for review,
    and merges it. The merge is the approval; the agent never publishes or merges on its own judgement. When the person says
    the draft is published, run `move-story` (github-issues pack), which adds the in-review label to the open stories.


## Stop and ask

Stop, say why, and wait on any condition on the stop list in orchestration.md:

- an unclear story, or a clause or ADR conflict that only a design change solves (the loop fixes any
  other break);
- no convergence: 3 fix attempts on one check, 2 review rounds without progress, or a fourth round;
- the story needs more than the plan names (a finding outside the story becomes a story draft instead);
- a secret, permission, production, deploy or destructive git need;
- a finding tagged `[HIGH][DESIGN]`;
- a plan that adds product code only to make a test seam;
- a `Proof:` line that names no test, no agent check and no step for a person for an acceptance criterion;
- a plan whose size is above the size limit of the repository (propose a split).

A new ADR that follows an existing pattern is not a stop.

## Guardrails

- **Delegate, do not reimplement.** Each step calls its owning skill or agent. If one is missing, do
  the step yourself and keep the order.
- **Never sign off** ([C09](/.claude/skills/ai-sdlc-handbook/references/constitution.md)). Mark a criterion Done only on the proof of step 8, and never in the issue. Never approve, vote on or complete the pull request, and never merge or publish it on your own judgement. A merge or a publish runs only on the developer's click in the permission prompt; a go in the chat never counts.
- **Never deploy.** A deploy is a human act.
- **Do not skip `wrap-up`.** It holds the docs and the decisions, the two most skipped steps. The push
  deny catches a change without it: run `wrap-up` when it fires, and never skip the push hooks.

## Failure modes

- **The build starts from a story without the `refined` label or a `size:<n>` label** -> the loop guesses at
  scope and asks on every step. Stop at the start condition. Route a story to `write-story`,
  and ask a person to refine a bug issue.
- **An endpoint changed and no spec was written** -> code and contract drift apart. Run
  `write-api-spec` (dotnet pack) at step 4 or say plainly that no HTTP surface moved.
- **A criterion is marked Done on a test that checks something else** -> the person trusts a false Done.
  Only `test-analyzer`, which did not build the change, links a test to a criterion.
- **A reviewer finding is dropped without a word** -> the person at Checkpoint Bravo cannot see the triage.
  That failure ended an automatic AI review in CI. Every declined finding goes in the evidence
  record with its reason.
- **The loop keeps fixing the same check** -> after 3 attempts on one check it stops and asks. A
  fourth review round is a stop, not a retry.
- **The tests are written after the code to match it** -> they encode the bug; the failing test comes first.
- **Coverage drops below the baseline** -> add tests; never move the baseline in the same change.
- **The PR description comes back cut off** -> issue the corrective update (`github-pull-requests`).

## Observable signal

**Positive:** a person acts twice: at Checkpoint Alpha on the story, and at Checkpoint Bravo on an open pull request. That
pull request already carries its tests, both doc layers, its ADRs and an evidence record with every
finding.

**Audit trail:** the branch names the story, and the story names the PR. The evidence record names
each review and whether it ran in an agent or inline.

**Drift signal:** if runs keep stopping on "no convergence", the stop limits or the reviewer agents need
tuning. If the push deny keeps firing, `wrap-up` is being skipped. If rework per pull
request rises in the delivery metrics (`Get-PrMetrics.ps1` in the github pack), the reviewers
are not precise enough.

## Next steps

- At Checkpoint Bravo a person reviews the pull request; `/fix-pr-feedback` (Developer) works the findings
  and pushes the update, which returns to Checkpoint Bravo.
- After merge, `/fix-bug` (PM, Developer) for follow-up defects.
- If a reviewer reworked a lot of the output, `/capture-learning` (Lead), from the pull request.
- Each step skill also runs standalone: `/write-story`, `/write-api-spec`,
  `/write-docs`, `/write-adr`, `/wrap-up`. `/write-story` brings a story in line with what shipped,
  through its update mode.
