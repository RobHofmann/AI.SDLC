# AI-SDLC orchestration

How the work runs between two human checkpoints. It says which steps run on their own and where a person
decides. It also says when the loop stops to ask, and how the steps hand work to agents. This is the
operational companion to [the lifecycle](README.md#the-lifecycle) and [the skills](README.md#the-skills)
in the handbook README. Read those for *what* the phases and steps are, and this for *how* they are run.

## Two human checkpoints, and the loop between them

A person decides at two points: Checkpoint Alpha and Checkpoint Bravo. Everything between them runs on
its own. A human checkpoint is not a gate. A gate is a script that checks one rule the same way each
time; at a checkpoint, a person judges the content.

| Checkpoint | When | The person reviews | The person confirms |
|---|---|---|---|
| Alpha: document ready | A story, epic, PRD, research synthesis, hypothesis, journey or triage result is finished | The full draft, the persona questions and answers, the open questions, the `draft-reviewer` result | Creating or updating the named GitHub issues and comments. A document for the repository waits for Checkpoint Bravo, in the pull request |
| Bravo: change ready | Every local check is green, and the loop has pushed the story branch and opened or updated the pull request | The pull request: the diff, the "For you" list and the rest of the evidence record in its description | Approving and merging it, or sending it back with review comments |

Up to Checkpoint Bravo nothing waits for a person. `wrap-up` commits, and the loop pushes the story branch and
opens or updates the pull request on its own. It never pushes to `main` or `master` on its own judgement. The agent never approves,
votes on or completes a pull request. It never merges one or publishes a draft on its own judgement. It never closes an issue or changes its `refined` label (clause C09). After the
review, `fix-pr-feedback` fixes the findings, runs every check again and pushes the update, which
comes back to Checkpoint Bravo.

### One confirmation for the GitHub issue writes of a run

A new GitHub issue always waits for the person's go on its content at Checkpoint Alpha. An
update to an existing item needs a go as well, but only one per run:

1. The run collects every update it wants to make: a description made true, the PR link, an ADR
   backlink, an issue link or a comment. It writes none of them yet.
2. At the end of the run it shows them all as one diff, grouped per item. When the run also reaches
   Checkpoint Alpha, the list joins that confirmation. Otherwise it goes with the hand-over at Checkpoint Bravo.
3. One go writes every update in the list. Each write is read back.

An update that comes up after the go waits for the next list; it never gets a prompt of its own. The
go covers only the updates the list showed, never closing an issue (C09).

The title and the description of the pull request belong to the agent. It writes them when it opens
the pull request. It updates them at any time with no prompt, so they always say what the branch
holds. The person reviews both at Checkpoint Bravo. The pull request skill of the installed pack has a script
for this. That script can change only the title and the description, never a status or a vote.

### Toward Checkpoint Alpha

1. The duplicate scan runs first. `grilling` looks up the facts that the code, the docs, the ADRs and
   the linked work items hold, through a sub-agent.
2. `grilling` runs as a panel: the `draft-reviewer` agent of the github-issues pack (Product Manager, QA and
   Analyst), the `architect` agent, and the `security-reviewer` agent (Lead). The
   main thread voices UX, and any role whose agent is not installed.
3. A fact the substrate holds is looked up, not asked. Each decision goes to the person in rounds,
   each with a recommended answer that "yes" accepts. An open decision always gets a round before the
   draft, also in a skill that stops at Checkpoint Alpha. When there is none, Checkpoint Alpha says so
   and why. A round is a stop, not a gate. When the person says "draft now", the rest go into an "Open
   questions" list in the draft, answered at Checkpoint Alpha. `grilling` ends with a docs impact. On a
   story branch, `write-docs` applies it. When the issue is created, or when it exists but the run is on
   another branch, `write-story` posts it after the confirmation as one `📚 Docs impact YYYY-MM-DD HH:mm`
   comment. With no issue and no branch, nothing is written.
4. After drafting, `draft-reviewer` reviews the draft blind, whatever its type, so the author does
   not grade its own draft. Without the github-issues pack, the author checks the draft against its node
   template and says so at Checkpoint Alpha.

### Toward Checkpoint Bravo

1. The `substrate-walker` agent builds the context.
2. The `architect` agent writes the plan on Opus, and the main session saves it.
3. The branch is created. Then the `builder` agent builds test-first on Sonnet, from the plan and the
   context block. Where it cannot run or cannot write files, the main session builds.
4. The tests and the local gates run until green.
5. Two reviews run side by side, each in its own agent, so neither sees the other's reasoning. The
   spec review of the `spec-reviewer` agent asks whether the change is the right thing. It compares
   the diff with the approved issue and the governing ADRs. The session reads the issue with `gh` and
   passes it in, because the agent has no shell. The review agents `code-reviewer` and `test-analyzer`
   ask whether it is built right. Each one reads the convention skills of the changed files from the
   table in `code-conventions`. The spec review belongs to `implement`; `refactor` keeps the
   behaviour, so it runs only the code review. `security-reviewer` joins when the diff touches a security area. These are
   auth, RBAC, secrets, network access, workflow secrets and variables, outbound calls, JS interop,
   request logging, deserialization of outside data and error responses. So is a change that builds a
   query, command or filter from input: SQL, a shell or process argument, an OData or search filter.
   This is the one list of the security areas; the skills link here. Where the agents cannot run, the skill reviews the diff itself. Nothing is committed before `wrap-up`, so the diff comes from the working
   tree: `git add --intent-to-add .`, then `git diff $(git merge-base origin/main HEAD)`.
6. The findings are fixed and checked again.
7. The evidence record is written. Then `wrap-up` runs, the single owner of the steps that finish a
   change. It searches the repository for what the change left behind. It updates both doc layers
   through `write-docs`, which ends with the `docs-reviewer` agent, and runs the ADR check through
   `write-adr`. It brings the story and the pull request contract in line and runs the lessons step.
8. `wrap-up` commits, then runs `run-preflight` on that commit. The loop runs none of the steps of
   `wrap-up` itself, before or after it. A commit is not a sign-off. A green run writes a receipt for the
   tree in the receipt folder (`paths.preflightReceipts` in `aisdlc.json`, `temp/preflight` by
   default); the push hook refuses a commit without one. Then the loop proves each criterion on that
   commit and marks it, as [Done or For you](#done-or-for-you) says. After that the loop pushes the story branch and opens or
   updates the pull request, with the evidence record as its description. The PR link on the story
   joins the one list of issue updates for the run.
9. The loop works the pull request feedback through `fix-pr-feedback`. It waits for the PR checks and
    for the review bots the repository runs. It fixes each failed check and each open thread,
    and pushes. It repeats until the checks pass and no bot thread is open. A bot thread that the
    agent answered and left open for the person on purpose does not count. The bot review of the
    latest commit must also raise nothing new.
10. Checkpoint Bravo: a person reviews the pull request. The hand-over asks the person to read the
    changed code and to do the steps in the "For you" list of the evidence record.

### The start condition

A build starts on its own only from a story a person has refined: the `refined` label and a
`size:<n>` label. A story without both stops the build at once, and the run says what is missing.

## Stop and ask

These are exceptions, not gates. The loop stops, says why, and waits when:

1. the story is unclear in a way that changes behaviour, and the substrate does not settle it;
2. a reviewer or the plan marks a break of a constitution clause, an ADR or a convention
   `[HIGH][DESIGN]` (item 6). Then only a design change can fix it. Any other break is not a stop. The
   loop fixes it and goes on, as the severity scale in [code-conventions](/.claude/skills/code-conventions/SKILL.md) says;
3. the loop does not converge. The same check fails after 3 fix attempts, or there is no progress across
   2 review rounds. Or it would need a fourth review round;
4. the story itself needs more than the plan names. A finding that has nothing to do with the story is
   not a stop. The agent drafts a new story for it and leaves the code alone
   ("Scope: two cases" in [code-conventions](/.claude/skills/code-conventions/SKILL.md));
5. it needs a secret, a new permission, anything in production, a deployment or a dangerous command.
   A dangerous command is a force push, skipping the hooks, `gh workflow run` or a `gh ... delete`.
   So is a role assignment, a secret in a secret store, a destructive git command, or a script that
   migrates stored data. See [where the gates are enforced](#where-the-gates-are-enforced);
6. a reviewer or the plan marks a finding `[HIGH][DESIGN]`: it is HIGH, and it needs a design change;
7. the pull request loop would need a fourth bot review round, or its wait passes 45 minutes;
8. in `implement`, the plan adds product code only so a test can reach it. Examples are a new
   interface or wrapper with one real user, a public or virtual member, or a constructor parameter
   that only a test passes. A seam should exist already; ask the person before the code changes shape
   for a test;
9. in `implement`, the `Proof:` line of the plan names no test, no agent check and no step for a
   person for an acceptance criterion. Then nothing shows that the change does what the story asks, so the loop opens no pull
   request and says so;
10. in `implement`, the plan points to a pull request above the size limit of the repository
    (`pullRequest.sizeLimit` in `aisdlc.json`, clause C14). The loop proposes a split into smaller
    stories, each with its own criteria, before it writes code. With no limit set, this is not a stop.

A new ADR that follows an existing pattern does not stop the loop.

## Step-by-step mode

`/implement <n> manual` runs the same loop, but stops for the person at four points. This is the
step-by-step mode. It is a test of the loop: the person sees where extra code starts, and corrects it
at that step. Each stop holds for every change, a small one too: no size rule skips the walk, the plan
or a stop.

1. After the walk: the person checks the context block, and the nearest examples it names.
2. After the plan: the person reads the approach, and confirms each seam and where the tests go,
   before any test is written.
3. Before the code of each test: the main session builds itself, one test at a time. It shows the
   failing test and waits before it writes the code that makes it pass.
4. Before the review fixes: the person sees both review reports and picks what to fix.

Without `manual` the loop runs on its own, and stops only on the stop list above.

## The evidence record

The evidence record is the pull request description. It is drafted in the git-ignored `temp/` folder
and holds:

- **For you**, the first section of the record: each criterion that needs a person, and each step to try the change;
- **Acceptance criteria**: each criterion that is Done, with its proof;
- every check result;
- the spec review and the code review as two separate reports, never merged into one list, each
  finding marked fixed or declined with the reason;
- the ADRs written;
- each waiver, a `No-Test`, `No-Docs` or `No-ADR` trailer, with its reason and the agent that agreed:
  `test-analyzer` for `No-Test`, `docs-reviewer` for `No-Docs` and `architect` for `No-ADR`;
- the model of the session, and the model of each agent step: the walk, the plan, the build and each
  review;
- what was not checked, for example "not deployed to dev";
- whether each review ran in an agent or inline;
- a **Merge danger** part: the door and the blast radius, as below.

### Done or For you

The description shows every acceptance criterion of every story it carries exactly once (clause C09,
ADR 0035). It is either Done with its proof, or in the "For you" list. The status lives here only: an
agent never ticks or edits a criterion in the issue for it.

```markdown
## For you

- #42 AC-4: open the orders page as a guest. Expect: the sign-in page.
- Read the changed code, first `src/Orders/OrderGuard.cs`.

## Acceptance criteria

- #42 AC-1: Done. Test: `tests/Orders/OrderGuardTests.cs` :: `Denies_A_Guest`
- #42 AC-2: Done. Test: `tests/Orders/OrderGuardTests.cs` :: `Allows_The_Owner`
- #42 AC-3: Done. Agent check: a general agent ran `contoso orders --help`. Result: the text names the guest rule.
```

- **One line per criterion.** It starts with the issue key and the number of the criterion. The key may
  be left out when the pull request carries one story. A criterion with two tests names both, each as
  `path` :: `name`, with a comma between them. The headings stay word for word, because
  `Check-CriteriaProof.ps1` (github-issues pack) reads them.
- **Done on a test** needs three things. `test-analyzer`, which did not build the change, reported that
  the test asserts the criterion. The named test ran and passed on the final change. The pre-flight is
  green. A scoped pre-flight does not run every test, so run the named tests as well. A skipped test proves
  nothing.
- **Done on an agent check** is for a criterion that no test can prove. An agent that can run commands
  and did not build the change does the check. The line names the agent, the check and the result.
  `test-analyzer` has no shell, so the `Proof:` line of the plan picks the agent. An agent never checks what
  only a person can judge, such as a look, a wording or a choice.
- **Everything else goes to "For you"**, with the step to take and the result to expect. That holds for
  a criterion whose proof failed, and for one that no second agent could check. When the review ran
  inline, nobody but the builder linked the tests to the criteria. So every criterion then goes to
  "For you", with its test named in the step.
- **Every criterion Done** still leaves a "For you" section. It says so, and names what stays: read the
  code, publish and merge. A Done never publishes, merges or closes anything.
- **A later push can break a proof.** After each push that changes code or tests, run the named tests
  again. When a named test changed, ask `test-analyzer` again whether it asserts the criterion. It runs on
  Opus. In Claude Code pass model `opus`. In Copilot always pass the `model` argument of the task tool, with
  the newest Opus in its model list. Repeat an
  agent check when the push changed what it looked at. Then correct the description. A proof that no longer holds moves the criterion to "For you".

### Merge danger

The Merge danger part tells the person at Checkpoint Bravo how careful the merge must be:

```markdown
## Merge danger

**Door:** one-way or two-way

<optional: why>

**Blast radius:** <one word>

<optional: what the merge could break>
```

A two-way door can be walked back: a revert undoes it. A one-way door cannot, for example a data
migration, a deleted resource, a published contract or a change of a secret. A pull request that is
cheap to roll back is lower risk. The blast radius is how far the change can reach, such as one page,
every consumer of an API, or a shared workflow. Think of every way the merge could hurt, not only the
one the change is about.

Declined findings are recorded so the person at Checkpoint Bravo sees the triage instead of doing it. An AI review
in the pipeline that posted findings with no triage was removed for that reason: the person had to sort
every finding again.

The Merge danger part comes from the `pr` skill in [mattpocock/skills](https://github.com/mattpocock/skills)
(MIT licence, Copyright (c) 2026 Matt Pocock). That skill credits the `show-me` skill of Dex Horthy,
Humanlayer ([humanlayer/skills](https://github.com/humanlayer/skills), MIT licence).

## Where the gates are enforced

The gates live in the skills and in this page, not in permission rules. Copilot CLI does not read the
`permissions` block of `.claude/settings.json`. A probe in a throwaway repository on 2026-09-23 showed
that its own tool approvals decide. Claude Code does apply the rules. One rule set that only one
tool follows gives the two tools different behaviour, so the settings hold no ask or deny rule.

What stays in `.claude/settings.json` is not enforcement:

- **allow:** the commands each installed package lists in its `gates.json`, which
  `Sync-AllowRules.ps1` writes ([layout](layout.md#allow-rules-come-from-the-packages)). A repository
  may add its own rules. An allow rule only saves a person from a prompt per command.
- **the push hook** `.claude/skills/ai-sdlc-hooks/scripts/Deny-IncompletePush.ps1`, which both tools run.
  It asks the developer before a plain push to `main` or `master`, including a bare push while on `main`.
  It refuses a push that may rewrite `main`, such as a force push or a delete (ADR 0030). A repository that
  sets `git.allowTrunkPush` in `aisdlc.json` may update `main` with a plain push and no prompt, never a force
  push or a delete. The other checks still run on that push. It also refuses a
  push that leaves tests or docs behind, and asks before a push whose commit has no green pre-flight receipt. A refusal wins over an ask. A push
  that sends nothing new needs no receipt. Each pushed ref is a delete, or its commit is already on
  the remote it goes to. A release tag is an example. The hook looks the receipt up for the commit of
  each pushed ref, not for `HEAD`. It also refuses a push it cannot check. That covers a matching or
  wildcard push, and a push that can reach `main` through `push.default`, `remote.<name>.push` or
  `remote.<name>.mirror`, or through `branch.<name>.merge`. It covers any `git -c` or `--config-env`
  option, a commit it cannot tell, and two repositories in one command. It refuses any push while `aisdlc.json` or a hook
  module is broken. After such a refusal the agent stops and asks the person. It gives the push command
  in a code block the person can run. Only a person pushes with `--no-verify`. A branch policy on `main` should refuse a direct push on the server
  as well.

The commands that must never run unseen are on the stop list above, item 5:

- a force push, and a push or commit that skips the hooks;
- `gh workflow run` and any `gh ... delete`;
- role assignments, secrets and keys in a secret store, deployments and app config;
- the destructive git commands (`reset --hard`, `clean`, `branch -D`, a forced switch);
- any script that migrates stored data.

The agent stops and asks in chat before any of them. Voting on or completing a pull request is never done by an agent. A merge, a publish of a draft and a push to `main` need the developer's approval of that one action in the permission prompt. A go in the chat never counts (clause C09, ADR 0030).

On GitHub the agent opens the pull request with the owner's `gh` login. So GitHub sees the owner as
the author, and the owner cannot approve it. So the ruleset on the default branch asks for a pull
request and the required status checks, with zero required approvals. The owner's merge is the
approval. The hook `Deny-AgentMerge` asks before `gh pr merge` and a `gh api` call to a merge endpoint,
so the agent merges only when the developer clicks to approve it. Where no prompt can show, such as a run
with `-p`, the tool refuses the ask (ADR 0030).

The agent opens every pull request as a draft, with a `## Before you publish` block at the top of the
description (ADR 0024). At Checkpoint Bravo the person checks the draft, clicks Ready for review, then
merges. The same hook asks before `gh pr ready` and the `markPullRequestReadyForReview` mutation, so
the agent publishes a draft only when the developer approves that one command.

The loop asks Copilot for a review at set moments, with `Request-CopilotReview.ps1`. It asks right
after it opens the pull request. It asks again after its own push, when 20 or more lines changed since
the commit that Copilot last reviewed. A smaller push asks for no new round. A failed request is a warning.

## The issue status

The agent moves the status of an issue in one way only: the in-review label (`tracker.inReviewLabel`,
`in-review` by default), through the `move-story` skill of the github-issues pack (ADR 0022). It adds
the label when the person says the draft is published and GitHub shows the pull request open and no
longer a draft. It never moves a closed issue, and a failed move is a warning. The merge closes the
issue through `Fixes #n`; the agent never closes or reopens an issue.

## The pull request feedback loop

When the github pack is installed, two scripts in
`.claude/skills/github-pull-requests/scripts/` run the loop, and a third waits for any other
workflow run. All three use the `gh` login (`gh auth status`):

| Script | What it does |
|---|---|
| `Get-PullRequestFeedback.ps1 -Wait` | Waits for the PR checks and the review bots, then lists the open review threads and comments by source: a bot (a login that ends in `[bot]`, such as `sonarqubecloud[bot]`), gitleaks or a person. It also lists the annotations of the checks that passed, such as the warnings of an advisory gate. With `-ReturnOnReview` it returns `review` as soon as the bot threads of the round are there, so the loop fixes them while the checks run |
| `Reply-PullRequestThread.ps1` | Answers a review thread and resolves a thread a bot started; it never resolves a thread a person started (C09) |
| `Wait-WorkflowRun.ps1 -Wait` | Waits for any other workflow run, such as a release, and stops when a run waits for a person's approval |

A bot finding is fixed, or declined with the reason in the reply and in the evidence record. A person's
thread gets a reply that names the fix, and that person resolves it at Checkpoint Bravo.

### Several pull requests that wait to merge

Several open pull requests often add to one untagged version in `CHANGELOG.md`, so each merge makes the
next one conflict. Agree the merge order with the person once. The person merges (C09). After each
merge, the agent rebases only the pull request that merges next. It runs the pre-flight on it, pushes it
and works its checks until they are green. It leaves the later ones as they are. Each of them would
need a rebase again after the next merge, and each push starts a full CI run for nothing. A pull
request built on the branch of another one gets its rebase only after that base has merged. On a
conflict in the changelog, keep the lines of `main` first. Add the own lines under the same version
heading, above the consumer steps of that version.

Push one branch at a time. A run of the pull request workflow takes many runners, and an account runs only
a few jobs at once. So two runs at the same time make each other wait. Push the next branch only after the
run of the last push has finished, and after the run that a merge to `main` starts. When the person asks
for one combined change, put the work in one pull request instead of several small ones.

### After a merge: remove the branch

GitHub deletes the head branch of a merged pull request when the repository setting
`delete_branch_on_merge` is on. `Set-BranchRuleset.ps1` of the github pack turns it on. The local side
is the agent's step. When the person says a pull request is merged, the agent fetches with `--prune`.
Then it removes the worktree it made for that branch, and deletes the local branch with `git branch -d`.
After a squash merge, `git branch -d` refuses, because `main` holds a new commit and not the commits of
the branch. Then the agent reads the pull request with `gh pr view <n> --json state,headRefOid`. Only
when the state is `MERGED` and the branch tip is the `headRefOid` does it delete that one branch with
`git branch -D`. A branch with other commits, or one that another session or worktree uses, stays. The
agent then names the branch and says why it stays. A worktree with uncommitted changes stays too; the
agent never forces its removal. The agent never deletes a remote branch on its own: GitHub does that on
the merge, and the person decides about any other one (C09).

## Hand-offs to agents

A workflow skill hands review and context work to one of the agents in `.claude/agents/`. Claude Code,
Copilot CLI and Copilot in VS Code all read that folder. Neither tool promises to start an agent, so
every hand-off names the fallback in the next sentence:

> Hand the review to the `code-reviewer` agent on Opus. In Claude Code pass model `opus`. In Copilot
> always pass the `model` argument of the task tool, with the newest Opus in its model list. If you
> cannot run agents, load the `code-conventions` skill and the convention skills of the changed files,
> and do the review yourself.

In GitHub Copilot CLI the model in the hand-off is not optional. When the call passes no model, the agent
runs on the model of the session, and nothing warns about it. So every hand-off keeps the words "always
pass the `model` argument". A shorter sentence failed in most test runs. No hand-off names a version
number, so both tools use the newest model that the install offers. The tests are in
[pattern.md](pattern.md#the-model-of-each-step).

One agent comes from a pack: `draft-reviewer` from the github-issues pack. In a repository without
that pack the agent is not there, so the skill takes the fallback in the same way. The review agents
`spec-reviewer`, `code-reviewer`, `test-analyzer` and `security-reviewer` are in core, so every
repository has them.

Every agent is read-only except `builder`, which writes code and tests and nothing else. A reviewer
that can write is no longer independent. The builder exists so the build step runs on a chosen model,
whatever the model of the session is. The skill that called an agent does every other write, and the
evidence record says whether each step ran in an agent or inline. The shape of an agent is in
[pattern.md](pattern.md#the-agent-shape). Each agent names its model, `opus` or `sonnet`, and each hand-off names
it too. The table and the reason, also for the skills, are in
[pattern.md](pattern.md#the-model-of-each-step). The session model matters less now: Sonnet is enough
for the main session, because the heavy steps run on their own model.

## Parallel vs sequential: the independence rule

Two steps may run side by side only when they are really independent:

- neither consumes the other's output, and
- they do not write the same artifact (file, spec, or work item).

Independent, for example:

- `write-research-summary` and `draw-customer-journey` - different artifacts, no data dependency.
- `code-reviewer` and `test-analyzer` on the same diff - both only read.
- implementing two separate end-to-end slices of one story.

Dependent, so they run one after the other, for example:

- `write-api-spec` (dotnet pack) then `implement` - the build consumes the spec.
- the build of `implement` then `wrap-up`, whose pre-flight runs the tests on the new code.
- any two steps that write the same file or the same GitHub issue.

The phase order (discovery, elaboration, create, mature) is itself a sequence. Work runs side by side
*within* a phase or across really independent branches, never by skipping a dependency. On a tool
that cannot run agents side by side, the same steps run one after the other and give the same result.

## Aggregation and failure

When steps run side by side, the orchestrator waits for all of them. Then it reports each result (done,
blocked, or needs a decision) and the one next step. A blocked or failed step is reported with its
reason, never dropped. A failure that hits the stop list stops the loop; any other failure is fixed
inside the loop and recorded in the evidence record.

## Related

- [README.md](README.md#the-lifecycle) - the phases and the skills this runs over.
- [pattern.md](pattern.md) - the workflow, knowledge and agent shapes.
- [personas.md](personas.md) - the roles the agents speak for.
- [artifact-graph.md](artifact-graph.md) - the edges `guide-me` reads to decide what is next.
- [constitution.md](constitution.md) - clause C09, the sign-off that stays with a person.
- [Your first story](first-story.md) - what a person checks at Checkpoint Alpha and Checkpoint Bravo, on a first small story.
