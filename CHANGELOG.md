# Changelog

Every release of AI.SDLC gets one entry here, newest first. One tag covers the whole repository, so
one entry covers every package in it. The release steps are in the README.

A pull request writes its note to `changelog.d/<issue>.md`, not to this file. The pull request that
ships a release runs `tools/Build-ReleaseEntry.ps1`, which joins the notes into one entry here and sets
the version (ADR 0034). So the merge is ready to tag, and no second pull request is needed.

Each entry names its issue, as `#42`, and says in one line which part of the version went up and why.

## v2.8.1 - 2026-12-23

This release raises Z, because it fixes a hook and some shared pages.

- The autolearn hook no longer asks for a lesson because of a report from another agent. It removes
  each complete report before it looks for a phrase. A report with no end mark stays. (#202)
- Every shared page now gives the same place for a hypothesis page. The triage review now uses
  normal, with no priority label, as the default. (#202)

## v2.8.0 - 2026-12-23

This release raises Y, because an agent may now mark an acceptance criterion Done.

- Clause C09 is less strict: an agent marks a criterion Done in the pull request on recorded proof. That is a
  passing test that a second agent linked to the criterion, or a check by an agent that did not build the
  change. ADR 0035 records why (#192)
- The evidence record starts with a "For you" list, with only the criteria and steps that need a person. It
  replaces "How to try it". Publish, merge and close stay with the person (#192)
- The new gate `Check-CriteriaProof.ps1` compares the criteria of every story of a pull request with its
  description. It warns when a criterion is left out, and when a Done has no proof. It also warns when a
  named test does not exist or is always skipped. It is Advisory (#193)
- `add-gate` tries ways around a new or changed gate, and good input that it may block, before it shows the
  gate. The list is in `references/ways-around.md` (#194)
- `test-analyzer` reports a new or changed gate or hook with no test for a way around it (#194)
- We compared Sonnet and Opus as the model of `code-reviewer` and `test-analyzer` on five changes with
  known faults. The difference was small. The numbers are in the issue, and #200 holds the choice that
  followed (#195)
- The last risk of a new story, bug or task is the line `Out of scope:`. The readiness check fails a draft
  without it. An existing story without the line can still be built (#196)
- `spec-reviewer` quotes that line when a change builds something that it leaves out (#196)
- No shared agent or skill names a model version any more. Claude Code gets the short name `opus` or
  `sonnet`. In Copilot each hand-off passes the `model` argument with the newest one in its list (#197)
- `tools/Check-ModelVersions.ps1` fails a shared agent or skill that names a model with a version number (#197)
- Every shared agent now names the model it runs on in its output, also the agents that run on Sonnet (#197)
- The "Before you publish" block of a draft pull request sends the person to the "For you" list. It asks them to
  try the change themselves only when that list is missing (#199)
- An update of the description with `Update-PullRequest.ps1` replaces an older text of the block. It keeps the
  lines right under it, such as `Fixes #n` (#199)
- In a block that a person edited, the line that links an issue stays too. A block inside a code fence is an
  example, so it also stays (#199)
- `code-reviewer`, `test-analyzer` and `docs-reviewer` run on Opus, as the other reviewers already do. `builder`
  and `substrate-walker` stay on Sonnet. So another model than the builder reads each change (#200)
- A review costs more, because Opus costs more than Sonnet. There is nothing to set (#200)

What a consumer does when it takes this release:

- Read clause C09 (version 1.6 of the constitution) and agree with it, because it is less strict than before.
- Change your own docs or skills that say an agent never marks a criterion done.
- Expect a warning on each pull request that is open now, because its description has the old form. Put each
  criterion in the new form, or merge it as it is.
- To run on Opus 5.6 and Sonnet 5.6, use Claude Code 2.1.354 or later. An older version still works, but its
  short names give an older model. In some organizations an admin must turn on 5.6 first.
- When 5.6 is not available, do nothing. Some cloud providers stay on an older model. The short names then give
  the newest model that your install offers.

## v2.7.0 - 2026-12-05

This release raises Y, because it adds the tool `tools/Build-ReleaseEntry.ps1`.

- A gate annotation now puts its result before the rule, so it reads as a sentence. An advisory finding
  says "this rule does not hold yet:" and then the gate name, instead of the gate name and "found
  issues". A blocking finding, a gate that could not check and the short summaries follow the same order
  (#188).
- A pull request of AI.SDLC writes its release note to `changelog.d/<issue>.md` and leaves the version
  alone, so two waiting pull requests no longer conflict on them. The pull request that ships a release
  runs `tools/Build-ReleaseEntry.ps1`, which joins the notes into one entry of `CHANGELOG.md` and sets
  the version in every `apm.yml`. `tools/Check-PackageVersion.ps1` fails a fragment that breaks the
  format, and one that would miss the release. ADR 0034 records the change (#190).

## v2.6.0 - 2026-12-05

This release raises Y, because `Test-TreeTested.ps1` gets the new parameter `-Step`.

- A push to main no longer runs the gate overlap test again when a passing pull request run of the
  same tree ran it in every share. `Test-TreeTested.ps1 -Step` (github pack) says whether such a run
  ran a named step and it passed in every job. A pull request that left the test out still gets it on
  main. The `github-actions-conventions` skill says how to use `-Step` (#183).
- The pull request build of AI.SDLC runs the tools tests in two shares and the gate overlap test in
  four, so it holds 20 jobs. `tools/pester-weights.json` now holds the time of every test file from a
  CI run, so the shares take about the same time (#183).
- The push hook `Deny-IncompletePush.ps1` no longer counts `sort` and `uniq` as commands that only read.
  The Unix `sort` can start a program or write a file, and `uniq` writes its second file name. So a
  command with them that names a push now gets the normal push check. `Sort-Object` stays allowed (#185).
- The workflow templates that `Add-AiSdlcConsumer.ps1` writes, and the pull request build of AI.SDLC,
  pin `actions/checkout` v7.0.1, `actions/cache` v6.1.0, `actions/upload-artifact` v7.0.2,
  `actions/setup-dotnet` v6.1.0 and `actions/create-github-app-token` v3.4.0. These run on Node.js 24,
  so a run no longer shows a Node.js 20 warning for them (#186).
- The pull request build of AI.SDLC runs core in seven shares and the six test consumers in four jobs,
  so it still holds 20 jobs at a time. `Deny-IncompletePush.Tests.ps1` and `Invoke-Preflight.Tests.ps1`
  split their top-level blocks over the core shares through the new test helper `ShareTestHarness.psm1`.
  The tests of `Test-TreeTested.ps1` no longer give PSScriptAnalyzer warnings (#186).

What a consumer does when it takes this release:

- Optional: pin the same action versions in your own workflow files, to clear the Node.js 20 warnings.

## v2.5.0 - 2026-12-04

This release raises Y, because it adds a tool that says when a release needs the skill routing evals,
and the pull request feedback loop now reads the check annotations. A consumer with a letter story
key must also set `tracker.keyPattern` to push without a prompt.

- `tools/Get-RoutingEvalChanges.ps1` lists the reasons to run the routing evals since a tag: a skill
  that was added, removed or renamed, a skill description that changed, or a change to the routing
  prompt set. When it finds none, it prints a line that the release can quote. Step 2 of the release
  steps in the README now runs the routing evals locally only when the tool lists a reason. No gate
  and no workflow job runs the evals (#149).
- `powershell-conventions` has a new rule: no `*` or `?` in an argument to a native call that comes
  from a variable or a splat. On Linux, PowerShell expands it into the files of the current folder
  (#149).
- `Get-PullRequestFeedback.ps1` (github pack) also lists the annotations of the checks of the head
  commit, tagged `annotation`, with the path, the line, the level, the message and the check. A check
  that passes can still put a warning on a line, such as an advisory gate, and no thread or failed check
  showed it before. It reads them once after the wait, skips a check that failed or still runs, and lists
  the same warning on the same line once. The summary line counts them. `fix-pr-feedback` fixes an
  annotation on a line the pull request adds, and declines one on older code with a reason in the
  evidence record. An annotation never keeps the loop going (#151).
- The build loop pushes its story branch and opens its pull request with fewer prompts (security, #152).
  `git push -u origin <branch>` now runs without a prompt like `--set-upstream`, with the same ask rules.
  `Sync-AllowRules.ps1` reads the letter start of `tracker.keyPattern`, such as `ABC-` from `ABC-\d+`.
  It writes the three push forms for a branch that starts with it. It writes none for a start shorter
  than 2 characters, or one that does not start with a letter or digit, or does not end in `-` or `_`. It writes none either for a start that `main`,
  `master`, the `github.trunk` branch, `HEAD`, `refs/` or `heads/` could start with. New ask rules ask before
  any option right after `origin`, such as `--mirror`. So no allow rule matches a push to the main
  branch, as #108 asks. `implement`, `refactor` and
  `fix-pr-feedback` ask for the push as its own command, with no pipe and no redirect after it.
- The push hook no longer refuses a command that only names git push as text, such as
  `grep "git push origin main"`, an `echo` or a commit message (security, #155). It allows a command
  only when each of its parts reads, prints or moves between folders, or is `git commit`, `log`,
  `show`, `diff`, `status` or `rev-parse`. Any `$` but `$null`, `::`, backtick, comment, escape, file redirect or
  other command keeps every push check. So a `python` heredoc that names git push is still checked.
- The push hook refuses a push it let through with no check before (security, #157): git called by a
  path, such as `/usr/bin/git`, `\git` or a quoted `git.exe`, and git after a backtick outside single
  quotes. It asks for the plain form. The push check also refuses a process substitution, `<(` or
  `>(`, which could hide a second push. A name that is spliced on purpose stays out of scope, as
  ADR 0030 sets: the hook catches mistakes, and the ruleset and the pre-push hook guard against misuse.
  A backtick in a single-quoted commit message no longer counts against the read-only check.
- The gate runner starts each gate with MultiCoreJit turned off. Gate processes that started side by side
  tore the one shared start-up profile file of pwsh, and the next process that read it crashed with
  `The given assembly name was invalid.` This is an open bug in PowerShell and .NET. The pull request
  workflow turns MultiCoreJit off for every pwsh it starts too (#161).
- `Get-PullRequestFeedback.ps1` (github pack) no longer says `ready` before CI has run on the head
  commit. It also reads the workflow runs of the head commit, and stays `pending` while one is queued
  or still runs, because a queued run has no check yet. With `-Wait`, the grace for a commit with no
  check counts from the start of the wait when that is later than the commit date, so a rebased commit
  gets the full grace (#158).
- The handbook page `orchestration.md` says how the agent handles several pull requests that wait to
  merge: after each merge it rebases, checks and pushes only the next one in line, so no pull request
  is rebased twice and no CI run starts for nothing (#163).
- The pull request build of AI.SDLC takes about half the time (#165). `GateOverlap.Tests.ps1` runs in
  every core Pester share and seeds only the faults of that share, through the new `-SplitFile` of
  `tools/Invoke-PesterParallel.ps1`. `tools/Test-Consumers.ps1` runs the copied tests of a test consumer
  through that runner, each file in its own process. No installed file changes.
- The pull request build of AI.SDLC drops to about 3 minutes (#169). The gate overlap test runs in its
  own job, "Gate overlap", in three shares. On a pull request it runs only when
  `tools/Test-GateOverlapNeeded.ps1` finds a change that can affect a gate; a push to `main` always
  runs it. A test consumer runs only the 4 copied tests that read its files
  (`Test-Consumers.ps1 -PackageTests ConsumerFiles`), and its fresh and upgrade pass share one job. The
  job names change, so the required checks of the ruleset change with them.
- The push hook tests take about half the time (#171). `Deny-IncompletePush.Tests.ps1` runs the
  completeness check in the test process instead of a new pwsh for each push, and one test still runs
  it in a real process. Three test runs that repeated another test are gone.
- The core Pester shares of the pull request build take about the same time (#175). The runner deals the
  test files by the weights in `tools/pester-weights.json`, the heaviest first, each to the lightest share.
  Before, it took every n-th file of the alphabetical list, and one share held five of the slowest files.
- Three more slow test files spend their time on checks (#174). `Initialize-AiSdlc.Tests.ps1` stubs the
  two child scripts where a test does not check them. `New-AiSdlcUpdatePullRequest.Tests.ps1` shares one
  run between tests with the same input. `Check-SharedParts.Tests.ps1` runs the gate once per table,
  with one folder per row. No assertion is gone.
- The same tests no longer run twice for the same change (#181, ADR 0033). The pre-flight leaves the tests
  out after a rebase when a green receipt holds the same change (`Find-RebasedReceipt`, core). A deleted
  file no longer makes the tests run in full. The local test run of AI.SDLC stays narrow for a change to
  the runner or one that reaches more than 25 test files. A push to main skips its test jobs when a
  pull request run already tested the same tree (`Test-TreeTested.ps1`, github pack). The handbook asks
  for one push at a time, and `github-actions-conventions` for testing a tree once.
- A waiting pull request comes up to date with main in one command: `tools/Update-PullRequestBranch.ps1`
  (#166). `.gitattributes` merges `CHANGELOG.md` with the union driver, so two pull requests that add a
  line to the same version no longer conflict. The script takes the main side of a conflict in generated
  files, runs the generators and `apm install` twice, and commits the result. It then checks the merged
  changelog entry, and it stops on a conflict in any other file.
- `tools/Update-PullRequestBranch.ps1` also brings a stacked branch up to date after the pull request it
  was built on was squash-merged (#173). It asks gh for the commits of each pull request that main merged
  since the branch started. It then leaves out the leading commits of the branch that match one by hash
  or by subject, and replays only the rest.
- A merged branch no longer stays behind (#176). `Set-BranchRuleset.ps1` (github pack) also turns on
  `delete_branch_on_merge`, so GitHub deletes the head branch of a merged pull request, and reads it
  back. The handbook page `orchestration.md` says how the agent removes the local branch and its worktree
  after the merge, and when a branch stays.

What a consumer does when it takes this release:

- When your story key starts with letters, such as `ABC-42`, set `tracker.keyPattern` in `aisdlc.json`
  and run `pwsh .claude/skills/ai-sdlc-gates/scripts/Sync-AllowRules.ps1`. Commit `.claude/settings.json`.
- When you change `tracker.keyPattern` later, `Sync-AllowRules.ps1 -Check` reports the old push rule as one
  that no package wrote. Remove it from `.claude/settings.json` by hand.
- With the github pack, run `Set-BranchRuleset.ps1` again with the same checks, so GitHub deletes the head
  branch of a merged pull request:
  `pwsh .claude/skills/github-pull-requests/scripts/Set-BranchRuleset.ps1 -RequiredCheck "<your checks>"`.

## v2.4.0 - 2026-12-02

This release raises Y, because it adds a test that shows one fault fails one shared gate.

- `GateOverlap.Tests.ps1` seeds one known fault for each shared gate in a clean sample repository, and
  runs every shared gate on each fault. It fails when a fault does not fail its own gate, or when it
  fails a second gate too, and it names that gate. A pair of gates that share a fault on purpose is
  listed with its reason. The `add-gate` skill asks for a fault for each new shared gate. The core
  Pester shares install gitleaks, so the secret scan takes part in the test (#143).
- `Check-DocDrift.ps1` no longer reports a broken link in the `relates` block of a story page as
  `[stale]`, because `Check-ArtifactGraph.ps1` already fails it. A page without a story key keeps the
  `[stale]` finding. `GateOverlap.Tests.ps1` now seeds that broken link as the fault of the artifact graph
  gate (#147).

## v2.3.0 - 2026-12-01

This release raises Y, because it changes how the build loop stops and treats bot threads, adds checks
to three gates, and adds four core clauses.

- The build loop stops on a broken clause, ADR or convention only when the fix needs a design change,
  a finding marked `[HIGH][DESIGN]`. It fixes any other break and goes on. It also stops when the
  `Proof:` line of the plan names no test and no check for a criterion. The handbook names the reviewer
  that agrees to each waiver (#133).
- The agent resolves the review thread of any bot, Copilot too, after its reply. A thread a person
  started is never resolved by the agent. `Get-PullRequestFeedback.ps1` marks a thread `Answered`, so a
  bot thread left for the person on purpose does not keep the loop going (#134).
- The C# conventions add three catch rules: no empty catch, no `null` or `default` return in place of
  the failure, and `throw;` instead of `throw ex;` (#136).
- The plan of the `architect` agent has a `Size:` line. The build loop stops before the code when the
  plan points to a pull request above `pullRequest.sizeLimit`, and proposes a split. The evidence
  record has a How to try it part, and the hand-over asks the person to read and try the change (#138).
- The builder and `refactor` record the analyzer warnings before the first edit, by file, rule and
  message, and compare the count per rule and message after. A warning that moved with its code is not new, and a new warning on a
  line the change did not touch is reported, not fixed (#139).
- Each release entry says in one line which part of the version went up and why, and
  `tools/Check-PackageVersion.ps1` fails when the line is missing. The release
  steps in the README run the skill evals before the tag (#142).
- `Check-McpToken.ps1` (sonarcloud pack) also fails a bearer token that is written out on any other
  MCP server. It names the file, the server and the header, never the token, and `-Fix` leaves that
  server to a person (#135).
- `Check-Coverage.ps1` (dotnet pack) is not applicable (exit 3) when `aisdlc.json` names no
  `paths.coverageBaseline` here or at the base, and the pre-flight row is `N/A`. It fails when the change
  removes that setting, so a change cannot turn the ratchet off. A named baseline file that is missing
  is exit 2, could not check, with a FIX line (#137).
- `Check-ApiPascalCase.ps1` (dotnet pack) gives advice, which never fails the gate, on a Newtonsoft.Json
  `JsonProperty` name that is not PascalCase and on serializer setup that renames properties (#141).
- Every gate a package ships names a real clause, never the marker `AI-SDLC` (ADR 0032). The core gets
  four clauses: C15 a change traces to a story, C16 installed shared files stay as shipped, C17 a shared
  skill or agent keeps the shape of its kind, and C18 a public repository holds no private information.
  The blazor pack gets RAZOR-01. A gate in `repoGates` may still name `AI-SDLC`. `GateNames.Tests.ps1`
  fails a shared gate with the marker. `update-constitution` now says a broken clause stops the loop only
  on a `[HIGH][DESIGN]` finding, in line with #133 (#140).

What a consumer does when it takes this release:

- With the sonarcloud pack: when `Check-McpToken.ps1` names a written-out bearer token on another MCP
  server, replace the value with a placeholder such as `Bearer ${MY_SERVER_TOKEN}`, set that variable on
  your own machine, and rotate the token if it was committed.

## v2.2.0 - 2026-12-01

- The version rule changes. A fix raises Z and anything new raises Y, also in `tools/` and also when a
  consumer must act on it. X goes up only for a complete overhaul that its own ADR names. ADR 0031
  records why: a consumer learns what to do from the consumer-step line, not from the number. This
  release was written as v3.0.0 and never tagged, so it ships as v2.2.0. `AGENTS.md` (step 3 of How a
  change moves) states the rule, and `docs-functional/new-version.md` tells a consumer what each part
  of the number means (#130).
- Step 3 of How a change moves in `AGENTS.md` says to run `apm install` twice after a version change.
  With APM 0.31.0 the first run writes the old version into `apm.lock.yaml`, so
  `tools/Check-PackageVersion.ps1` fails until the second run (#132).
- Clause C09 changes, and the agent asks instead of being refused before an action that is hard to undo.
  An agent still never signs off on its own judgement. A merge of a pull request or a publish of a draft
  now needs the developer's explicit approval of that one action, given in the permission prompt; a go
  in the chat never counts. `Deny-AgentMerge.ps1` returns an ask, not a refusal, for `gh pr merge`, a
  merge endpoint, the auto-merge mutation, `gh pr ready` and the publish mutation. The reason names the
  action, and says that an auto-merge runs later. `Deny-IncompletePush.ps1` asks before a plain push to
  `main` or `master` and before a push with no green pre-flight receipt, in one prompt that names every
  reason. It refuses a push that may rewrite `main`, such as a force push or a delete, also under
  `git.allowTrunkPush`, and a plain push under that setting runs with no prompt, as before. Every refusal
  still runs after an ask is found, and a refusal wins. Its notes become a signal: the developer still
  sees the note, and the agent gets the same text, through a new `-SystemMessage` parameter of
  `New-HookContextOutput`. Both hooks write the ask in the shapes Claude Code and Copilot CLI read, and
  never `allow`. Where no prompt can show, such as a `-p` run or the `dontAsk` mode, the tool refuses
  the ask, so the action still does not run (#120).

What a consumer does when it takes this release:

- Tell the team that an agent may now merge a pull request or publish a draft after a click on the
  permission prompt, and that a go in the chat does not count (clause C09). A push to `main` asks too,
  but the git pre-push hook and the branch rules on the server still refuse it unless they allow it.
- Check that nothing answers the permission prompt for a person: a `PermissionRequest` hook, a
  `--permission-prompt-tool` or a `canUseTool` callback. Such a setup can now approve a merge, a
  publish or a push without a click. Remove it, or make it refuse these commands.
- A team that wants no agent merge at all keeps it out with a branch rule on the server, such as a
  required review by another person.

## v2.1.0 - 2026-12-01

- A new PreToolUse hook, `Invoke-GitReadSignal.ps1`, reads `git fetch`, `git log`, `git diff` and
  `git show`. On an option that runs a program or writes a file (`--upload-pack`, `--ext-diff`,
  `--output`, also quoted, joined or shortened), it gives the agent one line of context, and the
  command runs. It gives one line too when it cannot read such a command as plain words. It never
  returns a permission decision. The seven ask rules of #112 for these options go: they move to the
  new `retiredAsk` list, and `Sync-AllowRules.ps1` removes a retired ask rule from `permissions.ask`.
  `Split-ShellWord` moves from `Deny-IncompletePush.ps1` into `HookPayload.psm1`, with a `-Shell`
  parameter, and `Get-ShellName` moves there as `Get-HookShellName` (#116).
- ADR 0030 records when a hook signals, asks or refuses. A signal lets the command run and gives the
  agent one line to check. An ask shows the permission prompt, and the developer's click is the
  approval. A refusal stays only where the hook found a fault the agent can fix, or cannot judge the
  command. The ADR places every current guard and supersedes the refusing parts of ADR 0004, ADR 0006
  and ADR 0024. The first move is the git read signal above; #120 builds the rest (#119).
- `Invoke-LocalGates.ps1` shows the time of each gate in a Time column of the summary, and the total time
  of the run. A gate that takes longer than `gates.slowSeconds` in `aisdlc.json` (30 seconds by default)
  gets a warning that names the gate, its time and the limit. In GitHub Actions the warning is an
  annotation, and the job summary has the Time column too. A slow gate never fails the run. So a slow
  gate, like the private-term gate of #124, shows up on the first run (#126).
- A full gate run is about four times faster. In AI.SDLC, `-SkipTests -All` went from about 45 s to
  about 11 s (#128).
  - `Check-DocReadingLevel.ps1` keeps its verdict per word, and skips the check per deny phrase on a
    line that no deny phrase matches. A line of known easy words is counted in one step. It reports the
    same findings as before, and took 4.6 s instead of 25 s on AI.SDLC.
  - `Invoke-LocalGates.ps1` runs each gate in its own pwsh process. As runspaces in one process, the
    gates barely ran side by side. A gate gets its arguments through a CLIXML file, so a list and a
    switch keep their type.

What a consumer does when it takes this release:

- Nothing by hand: the update runs `Sync-AllowRules.ps1`, which removes the seven git read ask rules
  from `.claude/settings.json`. Commit that file with the update.

## v2.0.2 - 2026-11-30

- `Check-PrivateTerms.ps1` is fast again. It tested every line of every tracked file against every rule,
  one at a time. In AI.SDLC that was 158,545 lines and 107 rules, about 250 seconds, and two gate entries
  ran it. Now it joins the rules into one expression and tests each line once. Only a line that matches
  gets the check per rule, so the findings name the same file, line and rule as before. A rule with a
  backreference or free spacing keeps its own check on every line. The gate now takes about 5 seconds
  there (#124).

## v2.0.1 - 2026-11-29

- The github pack no longer allows a direct call of `New-PullRequest.ps1` or `Update-PullRequest.ps1`
  in PowerShell, such as `./.claude/skills/...`, `& ./...` and `.claude/skills/...`. These scripts have
  `[scriptblock]` test-seam parameters, and a direct call can pass a script block to them. With
  `pwsh -NoProfile -File` every argument is a string, so that form stays allowed. The six rules move to
  `retiredAllow` of the pack, so `Sync-AllowRules.ps1` removes them from `.claude/settings.json`. The
  `.EXAMPLE` blocks of the pull request scripts show the `pwsh -NoProfile -File` form. A test fails on
  any shipped allow rule that runs a `.ps1` file directly in PowerShell. Both scripts now take
  `-DescriptionFile <path>`, because under `-File` a multi-line description cannot be built from a file (#111).
- The core `ask` list now asks before `git fetch --upload-pack`, and before `--ext-diff` and `--output` on
  `git log`, `git diff` and `git show`. These options run a program or write a file. The rules match the
  short prefixes `--upl`, `--ext` and `--out`, because git accepts an unambiguous prefix of a long
  option. The plain read forms stay allowed. A rule reads the command text, so it catches the plain
  spellings only; a spelling that a quote or an escape splits up is left to #116. A program that a git
  config file names, such as a textconv driver, is out of scope (#112).
- `Update-AiSdlc.ps1` no longer stops on a finding that `apm audit --ci` reports in an old git worktree
  under `.claude/worktrees/`. APM 0.31.0 scans those folders and has no option to leave them out. The
  audit now writes a JSON report. When the only failed check is `content-integrity` and every finding lies
  under `.claude/worktrees/`, the update warns and names the worktree. Any other failure still stops (#113).
- The pre-flight row IssueContract is a SKIP, not a FAIL, on an `ai-sdlc-v*` branch. A commit of the
  branch must name its story with `Refs <owner/repo>#<n>`, for a repository in
  `tracker.acceptedRepositories`. Any other branch with no story key still fails. The change is in `Invoke-IssuePreflight.ps1` of the
  github-issues pack (#114).
- The description of an update pull request no longer shows a "From the AI.SDLC changelog" line with an
  empty list. When the release steps move to the comment, the description says so right under its steps
  heading (#115).

## v2.0.0 - 2026-11-27

- The packages no longer ship the Pester tests of their scripts, so an update pull request holds only
  files a consumer runs ([ADR 0015](docs/adrs/0015-the-tests-of-a-shared-package-live-outside-the-installed-package.md), #45).
  The 104 test files and `DocToolTestHarness.psm1` moved from `<package>/.apm/` to `<package>/tests/`,
  at the same path. APM installs only `.apm/`. Each test finds its script under `.apm/` through one
  path swap, and still works when it sits next to an installed script.
- `tools/Update-SyncManifest.ps1` stops on a `*.Tests.ps1` or `*TestHarness.psm1` file under `.apm/`,
  and names the path under `tests/`. The sync manifest lists the names of the kept tests as
  `sharedTests`. `Check-DocDrift.ps1` of the dotnet pack reads that list, so a page that names such a
  test does not count it as a stale file.
- `tools/Invoke-PesterParallel.ps1 -Changed` finds the test of a package script under `tests/`, and
  `tools/PesterCoverage.psm1` measures the scripts under `.apm/` for each moved test.
- `tools/Test-Consumers.ps1` fails when an install puts a test file under `.claude/`. It then copies
  the tests next to the installed scripts of each test consumer and runs them, as before.
- The update pull request says that `.claude/` is a generated copy, reviewed and tested in AI.SDLC.
- The new core skill `code-conventions` holds the code rules for every language once: reuse before you
  build, build only what the story needs, two scope cases, the comment rule of C10 and no new warning.
  It also holds one severity scale, HIGH and MEDIUM, with no LOW. Its page `skills-by-file-type.md`
  names the convention skill of each file type. `csharp-conventions` keeps only the C# and Razor
  rules, and links to it. The `builder` and `architect` agents preload it (#55).
- `code-reviewer`, `test-analyzer` and `security-reviewer` move from the dotnet pack to core, and
  review every language. Each preloads `code-conventions` and reads the rules of each changed file type
  from its table. The C# checks move into `csharp-conventions`, with a new security page, and the
  Razor checks into `razor-conventions`. The dotnet pack ships no agent. The names do not change, so a
  consumer with the dotnet pack gets each agent once, now from core. ADR 0017 records the move (#56).
- `walk-substrate` runs the new `Find-NearestExample.ps1` for a C# or Razor change. It names the test
  class of each touched type and the test doubles of its dependencies, or says "none found". The
  builder reuses, then extends, then writes new code, and reports a `Reused:` line. The plan names
  where the tests of each type go. A plan that adds product code only for a test seam, and a change
  where no criterion maps to a test, are on the stop list (#58).
- The new core agent `spec-reviewer` checks the change against the approved GitHub issue, next to the
  code review. `implement` reads the issue with `gh` and passes it in. The evidence record keeps the two
  reports apart, and `refactor` does not run it. ADR 0016 records the decision (#57).
- `/implement <n> manual` is a step-by-step mode that stops for the person at four points. The light
  path is gone: every change gets a plan, which opens with an `Approach:` line. The evidence record
  names the model of each step (#59).
- An issue body holds conclusions only. Test results, probes and measurements go in one evidence
  comment per run, which starts with `Evidence YYYY-MM-DD HH:mm`. `write-story` shows it at Checkpoint
  Alpha and posts it after the go. `draft-reviewer` fails an evidence comment that holds a requirement
  or a decision. The walk carries it into the context block as context, not as scope. Update mode
  rewrites a section the agent wrote, and only adds to a person's text. The triage comment of
  `fix-bug` keeps its form and holds the investigation (#62).
- A new issue has six sections, goal first, with a budget per section and at most 5 plain criteria
  under `✅ Acceptance Criteria`. An issue in the old form, with `✅ Success Criteria` and an ELI5,
  keeps a limit of 8 criteria and is still read and built as before. `draft-reviewer` fails a section
  over its budget and an issue over the limit. The `architect` plan has a `Proof:` line per criterion.
  `language.md` adds the ASD-STE100 writing rules as a third rule, and clause C11 points to them; the
  constitution is now version 1.1. ADR 0023 records it (#63).
- `grilling` gives every open decision a round before the draft, and the authoring skills ask no
  questions of their own. A question starts with `❓`, lists its choices as bullets and ends with
  `➡️ **Advice:**`. It checks words against the functional glossary and claims against the code, and
  ends with a docs impact. `write-story` posts that as one `📚 Docs impact YYYY-MM-DD HH:mm` comment,
  and `write-docs` applies it as docs scope. The word checks adapt the domain-modeling skill of
  mattpocock/skills (MIT), named in `THIRD-PARTY-NOTICES.md` (#64).
- The agent opens every pull request as a draft, and only the person publishes it. `New-PullRequest.ps1`
  passes `--draft` and puts a `## Before you publish` block at the top of the description.
  `Update-PullRequest.ps1` keeps that block while the pull request is a draft. `Deny-AgentMerge.ps1`
  also refuses `gh pr ready` and the `markPullRequestReadyForReview` mutation. Clause C09 and the
  Checkpoint Bravo text say so, and ADR 0024 records it. A person now clicks Ready for review before the
  merge (#67).
- The new `move-story` skill (github-issues pack) adds the in-review label to the open stories of a pull
  request. It does that only when the person says the draft is published and GitHub shows it is no longer
  a draft. It never moves a closed issue, and a failed move is a warning that the run summary names. The
  label is `tracker.inReviewLabel` in `aisdlc.json`, `in-review` by default, and the skill creates it when
  it is missing. Clause C09 and `orchestration.md` name it as the one status move the agent makes; the
  merge still closes the issue through `Fixes #n`. ADR 0022 records the choice (#69).
- `github-issue-conventions` and `github-pull-requests` move part of their text to a reference page,
  so each stays within 120 lines (#63, #68).
- The new `Request-CopilotReview.ps1` asks Copilot for a review with `gh pr edit --add-reviewer @copilot`.
  `New-PullRequest.ps1` asks for the first review right after the create, unless `-SkipCopilotReview` is
  passed. `fix-pr-feedback` asks again only after its own push, and only when 20 or more lines changed
  since the commit Copilot last reviewed; binary files do not count. A failed request is a warning. The
  script reads the request back, because gh exits 0 even when GitHub drops it, for example when Copilot
  code review is off for the repository (#68).

- The Bicep pre-flight builds the templates of a repository that sits in a git worktree under
  `.claude/worktrees/`. It left out every file whose full path held `.claude`, so it found no template
  and passed. The new `Test-AiSdlcPathExcluded` in `AiSdlcConfig.psm1` judges only the folders inside
  the repository (#88).
- The git hooks find Git LFS the way git does, with `git lfs version`, so a Git LFS in the program
  folder of git counts. The message now says git could not run `git lfs` (#91).
- The update pull request reads the steps for a consumer only under the line
  `What a consumer does when it takes this release:`, and reads `*` items as well as `- ` items.
  `tools/Check-ChangelogConsumerSteps.Tests.ps1` keeps this CHANGELOG in that form (#92).
- The docs index keeps the first sentence of a page whole when it wraps, or when a line starts with a
  code span. `Check-DocSectionRefs.ps1` builds a link anchor the way GitHub does, with `-1` and `-2`
  for a repeated heading. `Check-DocPersonNames.ps1` also finds "Last, First" and a name with a word
  such as "van der". `Check-AgentHygiene.ps1` fails an MCP tool of a connector whose name differs per
  person (#89).
- The edit hooks judge a file in a git worktree under the main checkout on that worktree. They use
  its root, its packs, its allow lists and its `apm.lock.yaml`. The scripts that run stay the hook's
  own (#50).
- Every agent hook command finds its script through `CLAUDE_PROJECT_DIR`, so a `cd` in the session no
  longer turns the hooks off. APM replaces the old commands in `.claude/settings.json` (#51).
- A new git `commit-msg` hook removes a `Co-authored-by` trailer that names a coding tool. A trailer
  that names a person stays, and a commit never fails on it (#53).
- The autolearn hook adds a softer note when the user asks the agent to update its advice. An open
  lesson proposal waits in `temp/autolearn/pending.md`, and the hook names the count on the first
  prompt of a session (#54).
- `Set-SonarMcpToken.ps1` of the sonarcloud pack sets the SonarCloud MCP token once, with hidden input
  and a check against SonarCloud, on Windows, macOS and Linux. The setup and each session say when it
  is missing. Every `apm install` of the shared scripts runs without the token variables, so
  `.mcp.json` keeps its placeholders. ADR 0018 records where the token lives (#84).
- `Update-AiSdlc.ps1` stages `.mcp.json` after the token check passes, and rebuilds and stages the
  index of each doc layer (#85).
- The `sonarqube` MCP server offers only the seven tool groups the skills use, through the header
  `SONARQUBE_TOOLSETS` (#86).

- A gate reports one of four exit codes: 0 pass, 1 finding, 2 could not check, 3 not applicable. Exit 2
  of a Blocking gate now fails the pull request action; a local run and the pre-push hook keep it a
  warning. Exit 3 shows as `N/A` and never blocks, and a crashed Advisory gate is a warning. The agent
  push hook denies only on a finding and shows a note after exit 2. Every gate that passed with
  nothing to check now exits 3, and every exit 2 prints a `FIX:` line. `GateContract.Tests.ps1` runs
  every gate in an empty repository. ADR 0019 supersedes point 1 of ADR 0005 (#46).
  So a pull request from a fork, which gets no secrets, now fails on the private-terms gate. Run
  `Check-PrivateTerms.ps1 -Required` on its branch before the merge.
- `Check-Coverage.ps1` fails when coverage is a point or more above the baseline file and the change
  did not raise it, so a gain is kept. `Invoke-LocalGates.ps1 -SkipScript` leaves a gate out by its
  script name. The gates, the pre-flight and `Invoke-PesterParallel.ps1 -Changed` read the main branch
  from `github.trunk` through `Get-AiSdlcMainBranch`. The new core module `ChangedFiles.psm1` gives one
  list of the files and lines a change touched (#90).
- Every gate is named for what passes, with its clause in its own field: a core clause, a pack clause
  or `AI-SDLC`. Each entry carries a `checks` and a `fix` text. The runner fails an entry without them,
  or with a name used twice, and prints the checks text before the output of a gate that failed.
  `tools/Build-GateCatalog.ps1` writes the shared gate list `references/gate-catalog.md` and
  `docs/gates.md` (#47).
- A gate mode is Blocking, Advisory or Off. A repository sets the mode of a shared gate in `gateModes`
  of its own `aisdlc.json`; the summary shows where each mode comes from, and a weaker mode raises a
  warning. An Off gate runs in no run, hook or pre-flight, and a push hook counts it as Off only once
  the setting is in every pushed commit. The secret scan, the private-terms gate and the sync manifest
  check always run Blocking, whatever `gateModes` or a package entry says (#49).
- `Check-StoryTraits.ps1`, `Check-DocDrift.ps1`, `Check-SpecDrift.ps1` and `Check-StoryBackEdges.ps1`
  judge only the lines a change adds or changes. Older drift is listed as not blocking, and `LEGACY-0`
  never covers added code (#80).
- A gate may name its `inputs` as path globs. A local run then starts it only when the change touches
  one of them, and shows `NOT TOUCHED` otherwise; GitHub Actions and `-All` run every gate. The
  pre-flight measures a scoped run from the last green pre-flight, runs `commands.testChanged` when it
  is set, and runs everything with `-Full`. ADR 0020 (#48).
- `tools/Invoke-PesterParallel.ps1 -Changed` follows a changed module or data file to the tests that
  name it, and exits 3 when no test is reached. `-ChangedOutsideCi` runs every test in GitHub Actions,
  and the pre-flight of AI.SDLC uses it (#93).
- The agent push hook refuses more forms it cannot check: a broken `aisdlc.json` or hook module, a
  matching (`:`) or wildcard refspec, a target such as `HEAD:heads/main`, a bare push that
  `push.default`, `branch.<name>.merge` or a remote push or mirror setting sends to main, and any
  `git -c` or `--config-env` option. It also refuses a push to two repositories, and a push whose commit it cannot tell.
  It checks the receipt of each pushed tip, not of HEAD. No refusal names `--no-verify` as a way past
  (#52).
- A `No-Test: <reason>: <why>` or `No-Docs: <reason>: <why>` commit trailer clears the completeness
  finding for the files of its own commit, and `No-ADR: <why>` clears the missing ADR of a data-model
  change. Each waiver is printed. Only `wrap-up` writes a trailer, after `test-analyzer`,
  `docs-reviewer` or `architect` agrees. C01 names the waiver. ADR 0021 (#60).
- A decision needs an ADR only when it passes three tests: hard to undo, surprising without context,
  and a real trade-off. `adr-conventions` states them once, and the other skills point to them. A new
  gate no longer counts as key by itself (#65).
- The new core skill `powershell-conventions` holds the PowerShell rules: a help block, strict mode
  and Stop, an exit-code check after each native call, fail loudly, splatting and a Pester test per
  script. It follows clause C10, so a comment that says why stays allowed. `add-gate` links it (#70).
- The new core skill `yaml-conventions` holds the rules for any YAML file: spaces and never tabs, one
  key once, quotes on text that looks like a number, the right block scalar and no secrets.
  `github-actions-conventions` links it for the general YAML rules (#74).
- The Blazor rules are split. `blazor-conventions` is renamed to `razor-conventions`, and its page
  `portal-ui.md` is now `razor.md`. The new packs `css` and `javascript` each hold one convention skill,
  so a repository without Blazor can take them. The `blazor` pack lists both as APM dependencies, so a
  Blazor repository gets all three with one line ([ADR 0025](docs/adrs/0025-a-pack-that-needs-another-pack-lists-it-as-an-apm-dependency.md), #75).
  The sync manifest records the dependencies, and `Check-SyncManifest.ps1` counts such a pack as
  installed. `Add-AiSdlcConsumer.ps1` knows both packs. New test consumers: `blazor-only` and
  `javascript-only`.
- `csharp-generation-smells` is renamed to `csharp-conventions`. Its new page `house-style.md` gives
  each house rule an example and two public sources, and `not-decided.md` lists the points of taste
  with the default for a new file. The folders of a new interface, exception and options class come
  from `dotnet.folders` in `aisdlc.json` (#76).
- `csharp-conventions` ships an opt-in `.editorconfig` block, `assets/recommended.editorconfig`. It sets
  fifteen code style rules of the house style to warning, and `code-style-block.md` says how to take
  it (#77).
- Clause C04 says a test proves the team's own logic, not what a framework already does. One
  registration test without the container is the only wiring test
  ([ADR 0026](docs/adrs/0026-a-test-proves-the-teams-own-logic-not-the-frameworks.md)). `csharp.md`
  gets a Test style section, and `test-first-dotnet` and the `test-analyzer` agent follow it (#78).
- A skill description that the model loads has at most 450 characters; `Check-SkillHygiene.ps1` fails
  a longer one. A skill with `disable-model-invocation: true` keeps the 1024 limit. The gate looks for
  `Use when` in the description only. Every shared description was cut, and the new routing prompt set
  in `config/skill-routing-prompts.txt` picked the same skill before and after
  ([ADR 0027](docs/adrs/0027-a-model-visible-skill-description-has-at-most-450-characters.md), #66).

- The comment gate `Check-CommentHygiene.ps1` and its diff module `CodeDiff.psm1` move from the dotnet
  pack to core, so a repository without .NET gets the C10 check too. The C# and Razor entry stays
  Blocking. A second, Advisory entry with `-Language YamlPowerShell` reads the comments on the added
  YAML and PowerShell lines, and reports the same three breaks of C10 (#73).
- New core clause C13: a PowerShell script checks the exit code after each native call, and
  PSScriptAnalyzer reads the lines a change adds. Two Advisory core gates enforce it:
  `Check-NativeExitCode.ps1` (#71) and `Check-ScriptAnalyzer.ps1` (#72). `powershell-conventions`
  states the rule. The constitution is at version 1.2.
- New core clause C14: a pull request carries one story and stays small. The Advisory core gate
  `Check-PrSize.ps1` warns above `pullRequest.sizeLimit`, without the files of
  `pullRequest.sizeExclude` and the installed files. It reads both settings at the merge base (#61).
- `ChangedFiles.psm1` gains `Get-AiSdlcInstalledPath`: the files that `apm.lock.yaml` lists at the base
  commit, which the new change gates skip (#71).
- The bicep pack gains a house style page, a security page, a page of open points and the pack clauses
  BICEP-01 and BICEP-02. The Advisory gate `Check-BicepConventions.ps1` reports a registry module
  pinned to `latest`, and a role ID typed by hand that a file of `bicep.roleLookupFiles` holds (#87).
- The dotnet pack gains the Advisory gate `Check-TestShape.ps1`, which checks the Arrange, Act and
  Assert markers of each xUnit test method a change adds or edits, and the module `CSharpCodeView.psm1` (#79).
- A scoped local pre-flight of the dotnet pack builds and tests only the projects that a change reaches,
  through a temporary solution filter, and skips coverage. `DotnetTestScope.psm1` reads the project
  graph. A shared build file, `-Full` and CI run everything (#81).
- New pack clause DOTNET-03 and two Advisory gates: `Check-ProjectReferenceUse.ps1` warns about an
  added project reference that no code uses, and `Check-ProjectLayerOrder.ps1` about one that does
  not point to a lower layer of the new setting `dotnet.layers`
  ([ADR 0028](docs/adrs/0028-a-repository-sets-its-dotnet-layer-order-and-a-new-reference-points-down.md)).
  The `architect` agent checks each planned reference and writes a `Layers:` line (#82).
- New pack clause DOTNET-04 and the Advisory gate `Check-SharedParts.ps1`: settings through options,
  `HttpClient` from the factory, the credential from `dotnet.credentialHelper` and exceptions from
  `dotnet.baseException`. `AiSdlcConfig.psm1` gains `Resolve-AiSdlcSourceRoot` (#83).
- `Check-ChangeCompleteness.ps1` counts a test only in the test folder that mirrors the changed
  project, or the package `tests/` folder of a script under `.apm/` (ADR 0015). A change in two
  projects needs a test change in both. A deleted file needs no test, but still needs its docs. An ADR
  clears only the doc areas whose paths it names. The gate reads `paths.sourceRoots` next to
  `paths.sourceRoot`. It exits 2 when the change cannot be listed, also when `CHANGED_FILES` is set and
  git cannot read HEAD (#104).
- `Check-PrStoryContract.ps1` counts an ADR only when this pull request adds or changes it. An older
  ADR of the same story no longer clears a new data-model change (#104).
- `Check-DocEmDashes.ps1` also finds the HTML codes that draw an em-dash: the named entity mdash and
  the numeric forms 8212 and hexadecimal 2014. `Check-StoryTraits.ps1` finds a test class inside a
  block namespace. In a local run, `Test-GitleaksBaseline.ps1` also scans the staged files, so a
  secret that is staged but not committed fails the gate (C03, #104).
- `Check-ArtifactGraph.ps1` runs its `because.<edge>` and `intent.assumption` rules in every gate run:
  the core gate entry passes `-Strict` (#104).
- Nine more gates exit 3 when they check nothing: `Check-DocDrift.ps1`, `Check-DocEmDashes.ps1`,
  `Check-DocCoverage.ps1`, `Check-LocalPackages.ps1`, `Check-ArtifactGraph.ps1`, `Check-DocsWiki.ps1`,
  `Check-DocRowContent.ps1`, `Check-RazorConventions.ps1` and `tools/Check-RetiredSkillNames.ps1` (#104).
- Not in this release on purpose (#104):
  - `-ExcludePath` on the em-dash and line-number gates. It only stops a skill fault from failing two
    gates in AI.SDLC itself, and no consumer sees it.
  - Moving the orphan check from `Check-DocsWiki.ps1` to `Build-DocsIndex.ps1 -Check`. Clause C05 names
    `Check-DocsWiki.ps1` as the orphan check, so the move is a clause change.
  - `runsIn`. The code graph gate is Advisory and exits 3 where there is no graph, so a pull request
    build already shows it as not applicable.
  - `blocksAgentPush`. The agent push hook names the completeness gate itself, and no other gate would
    set the flag.
  - `agents.writers`. The writer list in `Check-AgentHygiene.ps1` is a security boundary. A setting in
    `aisdlc.json` would let a pull request give write tools to any agent.
- AI.SDLC sets `paths.sourceRoots` to `core` and `packs` in its own `aisdlc.json`, with `.ps1` and
  `.psm1` as source files (#104). So the completeness gate now runs on every push here. A changed
  script under `.apm/` needs a changed test in the mirrored folder under its package `tests/`.
- Every allow rule for a script names that script exactly (security, #103). `Sync-AllowRules.ps1`
  writes a rule for each gate as its entry runs it: the exact script and the exact arguments, with no
  star. So every gate runs without a prompt, and `Sync-AllowRules.ps1` itself runs without one only
  with `-Check`. A rule with a star glued to a path under `.claude/skills`, such as `scripts/Check-*`
  or `scripts/Run.ps1*`, is never written, and neither is a rule that opens a whole shell. The script
  removes such a wildcard rule from `.claude/settings.json`, and `-Check` reports one. The other
  scripts are listed as `scripts/Run.ps1 *`, which matches the bare command and its arguments only.
- No allow rule lets a push reach the main branch (security, #108). `git push`, `git push origin *`,
  `git push --set-upstream origin *` and `git push -u origin *` are gone. A push runs without a prompt
  only as `git push origin <branch>` or `git push --set-upstream origin <branch>` for a branch that
  starts with a digit, the story number. A new `ask` list in `gates.json` makes any extra argument,
  refspec or shell character after the branch ask a person, and `Sync-AllowRules.ps1` writes it into
  `permissions.ask`. The runner rules `Invoke-LocalGates.ps1 *` and `Invoke-Preflight.ps1 *` are
  replaced by the exact argument sets the skills use, and `Invoke-PesterGate.ps1 *`, which ran any
  test file, is gone. A new `retiredAllow` list names the old rules: the script removes them, and
  `-Check` fails on one. `-Check` also fails on a `git push` rule that no package wrote.
- `Sync-AllowRules.ps1` also removes a rule that names the folder of a retired skill, and `-Check`
  lists it without failing (#105).
- `Get-AiSdlcConfig` refuses a `paths.sourceRoot` or `paths.sourceRoots` folder outside the repository
  or behind a link, also a link that a later `..` hides, so every gate gets a folder inside it
  (security, #105). The push hook names the reason when it refuses on that.
- `Invoke-Gate.ps1` is Blocking when `-Mode` is not given (#105).
- The two Razor gates are one: `Check-RazorConventions.ps1` now also checks that a component attribute
  sits on its own line above its member, and `Check-RazorAttributePlacement.ps1` is gone. The key
  `dotnet.portalAppComponent` is renamed to `dotnet.appComponent`. The Razor rules add the file order,
  the `@code` block and the `EditForm` with a validator (#105).
- DOTNET-02 now asks for the standard status codes: 201 with `Location` for a create, 204 for a
  success without a body, and 4xx through `ProblemDetails` only for a real error
  ([ADR 0029](docs/adrs/0029-standard-status-codes.md), #105).
- `Find-RetiredSkillNames.ps1` reads the paths in a decision record, such as a link target or a
  `relates:` entry, and skips a generated docs index (#105).
- `Add-PrPublishCheck` removes every `## Before you publish` section of the caller, whatever its text,
  up to the next heading of level 1 or 2 (#105).
- `fix-pr-feedback` stops for the person on a fix that would break a house rule or add a package. The
  builder checks the story size first and proposes a split above 5 criteria. `test-first-dotnet` is
  red then green, with the Story trait on each new test method (#105).
- The security areas that call the `security-reviewer` are listed once, in `orchestration.md`, with
  deserialization, error responses and a query, command or filter built from input (#105).
- C04 says that validators stay in the coverage measurement, and that the wiring lines of a mixed file
  need no test of their own; constitution 1.3. The `code-reviewer` notes it (#105).
- The `architect` may run the layer check, with quoted and checked paths and no `cd`, loop or pipe.
  `architect`, `builder`, `docs-reviewer` and `substrate-walker` list the `PowerShell` tool (#105).
- The Bicep pages keep one deployment-name form: the helper, or `deployment().name` with a fixed module
  suffix (#105).
- The `Invoke-PesterGate.ps1` help example has the `checks` and `fix` texts that the runner needs (#105).
- The `full` and `platform` test consumers run the layer gate and the role ID gate as Blocking (#105).
- The source-only allow rule tests skip in an installed consumer, so the test consumers pass (#103).
- No shared example writes a closing keyword with a real-looking issue number. Each one now writes
  `Fixes #n`, which GitHub never links, so a quoted example closes no issue. `language.md` and
  `AGENTS.md` say the form. The new repository gate `tools/Check-ClosingKeywordExamples.ps1` blocks a
  closing keyword with a bare number in a shared file. The history in this file keeps its old
  examples (#99).
- The README, the handbook, the gate skills and the docs say what this release does: exit 3, the three
  gates that always run Blocking, a local run that checks only what a change touches, and `v2.0.0` as
  the pin. The constitution names the McpToken, TestShape, DocRowContent and DocLastChecked gates
  under their clauses, and stays at version 1.3 (#106).
- `powershell-conventions` asks for the story key as a tag on a new Pester `It`.
  `github-actions-conventions` asks for a readiness check instead of a fixed sleep, and for no fixed
  paths (#106).
- `Sync-AllowRules.Tests.ps1` runs git without the global and system git config of the machine, so a
  global ignore rule no longer fails it (#106).
- `AGENTS.md` records the version rule: raise X for any change a consumer must act on. This release
  is v2.0.0, because the gate contract and the renamed skills ask every consumer to act (#106).
- What AI.SDLC does not ship, on purpose (#106):
  - Work tracking and builds on other platforms. AI.SDLC supports GitHub Issues and GitHub Actions
    only, so it has no board, sprint or status settings and no pipeline resources.
  - A house style for other build systems. The two general lessons, a readiness check and no fixed
    paths, are rules in `github-actions-conventions`.
  - Skills and packs that hold the facts of one organisation, such as its platform, its document store,
    its firewall or its resource names, and a deployment skill for one branch.
  - Tools that track consumers. AI.SDLC keeps no list of consumers; each consumer pulls a release, and
    #92 added the reader of the consumer steps.
  - Gates set to Advisory for one consumer, and a test that pins such a list.
  - Research pages per language and for architecture, because they count the code of one
    organisation (#55).
  - A deny list for code names in shared files: the private term list lives outside this repository.
  - Removing the gate entry of `Sync-AllowRules.ps1 -Check`: clause C12 names that check.
  - A warning on a skill description over 6,000 characters: the limit of 450 characters already holds.
  - Renaming `-Strict` to `-FailOnFinding`: a `repoGates` entry that passes `-Strict` would crash. The
    core entry passes `-Strict`, so the extra rules run by default (#104).
  - More core clauses or a Blazor pack clause: a framework rule with no clause carries `AI-SDLC` (#47).
  - A Blocking `Check-TestShape.ps1`: like every new gate of this release, it is Advisory, so it stops
    no push (#79).
  - The gate contract test in a small valid repository: the pull request build of AI.SDLC is the
    valid case, and the test covers the empty repository (#46).
  - A story key only in the branch or the title: a key in the pull request body still counts, because
    GitHub links a pull request to its issue through `Fixes #n` there (ADR 0010).
  - The coverage of `tools/` sent to SonarCloud: AI.SDLC has no SonarCloud project.
  - The completeness skip of a change with only comments or whitespace: a `No-Test` or `No-Docs`
    trailer with the reason `no-behaviour-change` covers such a change (#60).
  - Test speed-ups that copy a shared test tree: they change no behaviour, and
    `tools/Invoke-PesterParallel.ps1` already runs each test file in its own process.
  - A major version only for a full overhaul: see the `AGENTS.md` line above.

What a consumer does when it takes this release:

- The person who reviews a pull request reads each `No-Test`, `No-Docs` and `No-ADR` trailer and its
  reason. The gate prints each waiver it used, but it checks only the form of the reason, never that
  it is true (#60).
- A Blocking gate that exits 2 in your pull request workflow now fails it. Read the first run after
  the update and give each gate what it needs: a full-depth checkout for gitleaks, `paths.sourceRoot`
  and `paths.testRoot` for the .NET gates, `coverage-file` for the coverage gate. You may set another
  gate to Advisory or Off in `gateModes`, and say why in the pull request. Three gates always run
  Blocking, whatever `gateModes` says: the secret scan (gitleaks), the private-terms gate and the
  sync manifest check (#46, #49).
- A plain local pre-flight now checks only what the change touches, and the dotnet pre-flight then
  skips the coverage ratchet. Run `Invoke-Preflight.ps1 -Full` when you need the ratchet before a
  push; the pull request build always runs it (#48, #81).
- On a build runner of your own, install PSScriptAnalyzer 1.21.0 or newer. Without it the
  PSScriptAnalyzer gate exits 2, which is a warning, because the gate is Advisory (#72).
- Write each path glob in `aisdlc.json`, such as the `inputs` of a gate, in the exact case of the
  folder names. A Linux runner matches a glob case by case, so a glob in the wrong case matches no
  file there, and the gate does not start (#48).
- The glossary check of `grilling` reads `glossary.md` in the folder of `paths.functionalDocs`. Add
  that page when you want the check; without it the check is skipped (#64).
- A public repository: a pull request from a fork now fails on the private-terms gate, because it gets
  no secrets. Before you merge one, run `Check-PrivateTerms.ps1 -Required` on its branch with the list.
- Give every entry of your own `repoGates` a `checks` and a `fix` text, and a name that says what
  passes, or the run fails on it. A script or a dashboard that matches an old gate name in an
  annotation must use the new name; `.claude/skills/ai-sdlc-gates/references/gate-catalog.md` lists
  them all.
- When a test of your own pins the gate modes to Blocking and Advisory, let it accept Off.
- After a coverage gain of a point or more, raise `lineCoveragePercent` in the baseline file in the
  same pull request, or the coverage gate fails.
- An agent push that the hook now refuses, such as a bare push with `push.default=matching`, needs the
  plain form `git push <remote> <branch>`.
- Expect a larger update pull request once: it deletes the old test files under `.claude/`. No file
  or setting of your own needs a change for that.
- When one of your own tests checks that a script under `.claude/` has a `.Tests.ps1` file next to it,
  check that only for your own scripts outside `.claude/`. The scripts under `.claude/` no longer come
  with their tests.
- With the sonarcloud pack, each person runs
  `pwsh .claude/skills/sonarcloud-mcp/scripts/Set-SonarMcpToken.ps1` once in their own terminal, then
  restarts the terminal and the tool. On macOS and Linux, add the line it prints to the shell profile.
- Take this release with `New-AiSdlcUpdatePullRequest.ps1` or the update workflow, without
  `AISDLC_SONAR_MCP_TOKEN` set in that shell. An older `Update-AiSdlc.ps1` still writes a set token
  into `.mcp.json`; run `Check-McpToken.ps1 -Fix` before you commit when that happens.
- A repository with its own `sonarqube` entry in `.mcp.json` adds the header `SONARQUBE_TOOLSETS` by
  hand. Each person restarts their tool after the update pull request is merged.
- The update to this release still runs the old `Update-AiSdlc.ps1`, which does not rebuild the docs
  index. On the update branch, run `pwsh .claude/skills/ai-sdlc-gates/scripts/Build-DocsIndex.ps1`
  and commit the index. Then fix any link that `Check-DocSectionRefs.ps1` or any name that
  `Check-DocPersonNames.ps1` now reports.
- After `apm install`, `.claude/settings.json` has the new `Bash|PowerShell` hook block next to the
  old one, so the push check runs twice. Remove the old block, the one without the `*gh* *eady*`
  entries, in the update pull request (#67).
- The agent now opens every pull request as a draft. Click Ready for review before you merge it (#67).
- Two skills are renamed: `blazor-conventions` is now `razor-conventions`, and
  `csharp-generation-smells` is now `csharp-conventions`. A link in your own files to an old folder
  breaks your link gates. Run `pwsh .claude/skills/ai-sdlc-hooks/scripts/Find-RetiredSkillNames.ps1`
  and change each line it lists, in the update pull request (#75, #76).
- A skill of your own whose description the model loads, with more than 450 characters, now fails the
  skill hygiene gate. Cut the description to 450 characters, or set `disable-model-invocation: true`
  when only a person starts the skill (#66).
- With the blazor pack, the css and javascript packs come with it; you add nothing to `apm.yml`. You
  may set `css.tokenPrefix`, `css.colourSchemeFiles` and `javascript.cleanupHelper` in `aisdlc.json`.
  A repository without Blazor can add `packs/css` or `packs/javascript` on its own (#75).
- With the dotnet pack, you may set `dotnet.folders` in `aisdlc.json`, and copy the recommended
  `.editorconfig` block. Read step 3 of its page first when your build turns warnings into errors (#76, #77).
- The comment gate moved: `.claude/skills/dotnet-gates/scripts/Check-CommentHygiene.ps1` is now
  `.claude/skills/ai-sdlc-gates/scripts/Check-CommentHygiene.ps1`. Change any doc, allow rule or
  `gateModes` entry of your own that names the old path or the old gate name (#73).
- Every repository now runs the C# and Razor comment gate, also without the dotnet pack (#73).
- With the dotnet pack, `Check-SharedParts.ps1` exits 2 when `paths.sourceRoot` lies outside the
  repository. Point it at a folder inside the repository (#83).
- You may set `pullRequest.sizeLimit`, `dotnet.layers`, `dotnet.credentialHelper`,
  `dotnet.baseException`, `bicep.roleLookupFiles`, `bicep.registryAlias` and
  `bicep.deploymentNameHelper` in `aisdlc.json`. Without its key, a new gate reports not applicable,
  and the new gates are Advisory, so none of them stops a push. Only `bicep-conventions` reads the two
  last keys (#87).
- Run `pwsh .claude/skills/ai-sdlc-gates/scripts/Sync-AllowRules.ps1` on the update branch and commit
  `.claude/settings.json`. It removes the old `scripts/Check-*` rules. A gate run with other arguments
  than its entry, such as `-Path`, now asks for a prompt, and so does a script of your own with a
  `Check-` name in a shared scripts folder. Add an exact rule of your own when it should not (#103).
- A data-model change now needs an ADR that the same pull request adds or changes, or a `No-ADR`
  trailer. The completeness gate now wants the test in the mirrored test project, and an ADR clears
  only the areas it names. Expect new findings on a branch that relied on the old rules (#104).
- Check your own pages for the HTML codes of an em-dash, and your own ADRs and specs for a missing
  `because` reason or `intent.assumption`. Both gates now fail on them (#104).
- Run `Sync-AllowRules.ps1` on the update branch and commit `.claude/settings.json`. It removes the
  wide push and runner rules and adds the ask rules. Push a story branch as `git push origin <branch>`;
  any other push, a runner call with other options and `Invoke-PesterGate.ps1` now ask for a prompt.
  `-Check` fails on a `git push` allow rule that no package wrote, and `Sync-AllowRules.ps1` warns about it.
  Remove such a wide rule of your own, because a push may then reach `main` without a prompt. Or keep it
  and accept the warning: the gate is Advisory, so it never stops a build (#108).
- Move a `paths.sourceRoot` or `paths.sourceRoots` folder that lies outside the repository, or behind a
  link, to a folder inside it. Every gate that reads the settings now fails until you do (#105).
- When one of your own tests lists each file that `AiSdlcConfig.psm1` reads, such as a test of the
  inputs of a build job, add the new read `Get-Item -LiteralPath $walk` of `Resolve-AiSdlcSourceRoot` (#105).
- A workflow step of your own that calls `Invoke-Gate.ps1` without `-Mode` now blocks. Pass
  `-Mode Advisory` where a warning is enough (#105).
- With the blazor pack, rename `dotnet.portalAppComponent` to `dotnet.appComponent` in `aisdlc.json`.
  The Razor gate exits 2 while the old key is there. A `gateModes` entry or a doc of your own that names
  the attribute placement gate must use the name of the one Razor gate (#105).
- With the dotnet pack, a new endpoint follows the standard status codes of DOTNET-02. A client of
  your own that reads only 200 as a success must accept every 2xx code (#105).


## v1.5.1 - 2026-11-26

- A pull request in AI.SDLC now says `Fixes #42`, so the merge closes its issue. Before, it said
  `Refs #42` and a person closed the issue by hand after the tag. `AGENTS.md` and the Releasing part of
  `README.md` say so. An update pull request in a consumer still says `Refs RobHofmann/AI.SDLC#42` (#9).

## v1.5.0 - 2026-11-26

- `Check-PrivateTerms.ps1` and `Test-GitleaksBaseline.ps1` stop as "not checked" when `-RepoRoot` is
  not an existing folder. They exit 2 in a local run, and 1 in GitHub Actions or, for the private-terms
  gate, with `-Required`. Before, `git -C ''` read the current folder, so a gate could pass on another
  repository (#32).
- `Sync-AllowRules.ps1` only adds a knowledge folder below the parent folder of the repository, or of
  the main checkout in a linked worktree, and reached without a link. It skips the parent folder
  itself, a folder anywhere else such as a network share, and a repository at a drive or share root.
  It prints a FIX line and keeps exit 0, so the setup and the update do not fail. A repository that
  keeps its knowledge folder elsewhere adds it by hand to `.claude/settings.local.json` (#32).
- The new `Get-AiSdlcMainCheckoutRoot` in `AiSdlcConfig.psm1` finds the main checkout of a linked
  worktree. `Get-AiSdlcKnowledgeRoot` and `Sync-AllowRules.ps1` both use it (#32).

## v1.4.5 - 2026-11-26

- A relative `paths.knowledgeRoot` is found from a linked git worktree too. In a worktree under
  `.claude/worktrees/<name>`, `../Knowledge` pointed inside the main clone, so the private-terms gate
  found no list and blocked the pre-flight. The new `Get-AiSdlcKnowledgeRoot` in `AiSdlcConfig.psm1`
  falls back to the folder next to the main checkout, found through `git rev-parse --git-common-dir`.
  A folder next to the worktree still wins. `Check-PrivateTerms.ps1`, `Sync-AllowRules.ps1` and the
  knowledge folder hint of the setup use it (#31).

## v1.4.4 - 2026-11-26

- On a network share, the repository path is a UNC path, and PowerShell wrote it with a `FileSystem::`
  prefix that git cannot read. So the agent push hook and the gates now give git the plain path, and
  the hook reads `git.allowTrunkPush`. `Check-PrivateTerms.ps1` no longer fails to read the tracked
  files when its root has that prefix. The same holds for `Test-GitleaksBaseline.ps1`,
  `Sync-AllowRules.ps1`, `AiSdlcConfig.psm1` and `Add-AiSdlcConsumer.ps1` (#29).

## v1.4.3 - 2026-11-12

- In a local run, `Test-GitleaksBaseline.ps1` scans `<trunk>..HEAD`, where the trunk is the first of
  `origin/main`, `origin/master` and `origin/HEAD` that exists. A repository whose trunk is `master` had
  no `origin/main`, so the C03 gate scanned the whole history. On a network share, where every blob is
  read over the network, that made the pre-push hook run for a very long time. v1.4.2 made it visible:
  before, git refused the checkout and the scan read nothing (#20).

## v1.4.2 - 2026-11-12

- On a network share, the pre-push hook runs the gates in a local checkout whose git data stays on the
  share. Git refused that checkout as "dubious ownership", so the C03 secret scan read 0 commits and
  still passed. The hook now trusts the checkout folder through `GIT_CONFIG_COUNT` (`safe.directory`),
  only for the gates; the git config of the machine is not changed (#20).
- `Test-GitleaksBaseline.ps1` checks that git can read the folder before it scans. When it cannot, the
  gate exits 2 locally and 1 in GitHub Actions, so a blind scan never passes (#20).
- On a share, `Update-AiSdlc.ps1` runs `apm audit --ci` in the local worktree of the install, where
  `apm_modules` exists. On the share itself the audit failed after a good install. A failed audit now
  leaves the share as it was (#20).

## v1.4.1 - 2026-11-11

- On a network share, `Install-AiSdlc.ps1` and `Update-AiSdlc.ps1` run `apm install` in a local git
  worktree and copy the result back. On a share, APM 0.31.0 reported a good install but left the changed
  skill folders empty, and its lock listed those folders, so a second run skipped them. The new helper
  `Invoke-ApmInstall` in `AiSdlcSetup.ps1` copies each file of the new lock that differs from the share,
  and removes each file that only the old lock listed. `AISDLC_APM_LOCAL_INSTALL=1` forces it, `=0`
  turns it off. The share check is the one the pre-push hook uses (#20).

## v1.4.0 - 2026-11-10

- A repository can set `docs.lastCheckedMaxAgeDays` in `aisdlc.json` to a number of days (#24). Then a
  new advisory gate, `Check-DocLastChecked.ps1`, lists every `Last checked: <date>` in `AGENTS.md` and
  the doc layers that is older than that. The pre-push hook shows the same list as a warning, and never
  fails the push on it. The setting is off by default, and a page without such a date is left alone.

## v1.3.3 - 2026-11-09

- A `Test-GitleaksBaseline` test no longer fails when a test file that runs in parallel deletes its own
  temp file while the test reads the shared temp folder (#22).

## v1.3.2 - 2026-11-09

- On a network share, the pre-push git hook runs the blocking gates on a local checkout of the pushed
  commit: a detached git worktree in a temp folder, which it removes after the run (#20). A push of
  about 930 files went from 1,425 seconds in the gates to 15. The gates now check the pushed commit
  there, not the working tree. It is used only when one commit is pushed.
  `AISDLC_GATES_LOCAL_CHECKOUT=1` forces it, and `=0` turns it off.

## v1.3.1 - 2026-11-09

- The pre-push git hook now reads `git.allowTrunkPush` when `core.hooksPath` is relative, which is how
  `Initialize-AiSdlc.ps1` sets it (#18). Before, the hook could not load the config module, so it refused
  every push to `main`. A new test runs a real `git push` through that setup.
- On `main` or `master` in a repository that sets `git.allowTrunkPush`, the pre-flight issue-contract row
  is SKIP, not FAIL, because a change there has no story or pull request (#18).

## v1.3.0 - 2026-11-09

- A repository can set `git.allowTrunkPush` to `true` in `aisdlc.json` to update `main` or `master`
  with a plain push, without a pull request (#16). The pre-push git hook and `Deny-IncompletePush.ps1`
  still refuse a delete and a force push of `main`, and the blocking gates still run. The git hook
  prints one line that names the setting when it lets a push through. The agent hook now checks every
  push in a command, and with the setting it refuses `--no-verify`, a git option before `push`, and a
  push to `main` that is chained with other commands. Both hooks read the setting from `aisdlc.json` on
  the remote `main` branch, not from the working tree, so an edit that is not on `main` cannot switch
  it on. The git hook reads it from the remote tip that git passes during the push, so a local ref
  cannot switch it on either.

## v1.2.0 - 2026-11-07

- A reply, work item or page gives the full link to every pull request, issue or page that the reader
  must open or act on (#14). The rule is in `language.md` and in the `## Communication` part of
  `AGENTS.md`.
- A repository can name the paths that hold secrets on purpose in `secretScan.allowPaths` of
  `aisdlc.json` (#12). The secret scan skips them in the pre-flight, in the C03 gate and in a new
  baseline, through a second allowlist that `GitleaksConfig.psm1` writes. `Create-GitleaksBaseline.ps1`
  now also uses the allowlist of the AI-SDLC, so a new baseline holds no sync manifest hashes.

## v1.1.0 - 2026-11-07

- A consumer can install packs from a source of its own next to AI.SDLC (#10). `Check-SyncManifest.ps1`
  only checks the packages from the source of the core: the same `git:` URL, or the same prefix in the
  short or local form. A pack from another source no longer fails the gate, and its skills count as
  the repository's own. The gate now also reads the short form with a ref, such as
  `contoso/AI.SDLC/packs/bicep#v1.1.0`.

## v1.0.0 - 2026-10-24

The first release. It has no issue, because the issue tracker of this repository starts with it.

This release holds the whole AI-SDLC for repositories on GitHub:

- `core`: the workflow skills (`guide-me`, `implement`, `refactor`, `wrap-up`, `write-docs`,
  `adopt-docs`, `write-adr`, `capture-learning`, `handoff` and the others), the agents, the hooks, the
  core gates and the handbook. The gates give the same answer in the pre-push hook, the local
  pre-flight and CI.
- The shared CI step: the composite action `ai-sdlc-gates/assets/actions/ai-sdlc-pr`, which a pull
  request workflow runs after a full-depth checkout. It checks the installed files with APM, scans
  for secrets with gitleaks and runs every gate.
- The private term gate `Check-PrivateTerms.ps1`. The private list is kept outside the repository. In a public repository no file, commit message,
  branch name or pull request text may hold a term of that list. It
  never prints what it found.
- The private term gate fails closed in a public consumer (#2). In GitHub Actions it reads the event
  of the run: a repository that GitHub says is public is checked whatever `visibility` says, and a
  missing list fails, except on a pull request from a fork. `Add-AiSdlcConsumer.ps1` reads the
  visibility with `gh` and takes `-Visibility`.
- `github`: pull requests through the GitHub CLI, review threads, the feedback loop, the GitHub Actions
  conventions and the ruleset on the main branch. The ruleset also blocks a force push and the
  deletion of the branch, and a check name with a comma stays whole when the checks come as separate
  values (#7).
- `github-issues`: stories, bugs and epics as GitHub issues with the key `#42`, the PR-story contract
  gate and the issue pre-flight. The gate accepts a key of another repository only when
  `tracker.acceptedRepositories` lists it, such as the release issue of AI.SDLC in an update pull request.
  The gate accepts a closed issue with the `refined` label too.
- `discovery`: research summaries, journey maps and hypothesis canvases as pages in the repository.
- `knowledge`: notes on how a platform behaves, written to a private knowledge repository.
- `dotnet`, `blazor`, `bicep` and `sonarcloud`: the conventions, gates and tools of each stack.
- Clause C12, one source of truth: the core part of `AGENTS.md` imports `constitution.md` with an `@`
  line, so Claude Code loads every clause in each session and no copy of the list exists.
- Updates are pulled: each consumer runs `New-AiSdlcUpdatePullRequest.ps1`, through the
  `update-ai-sdlc` skill or its scheduled `ai-sdlc-update.yml` workflow. It opens one pull request per
  release, which names the release issue with `Refs`. AI.SDLC keeps no list of consumers.
  The README says so too (#4).
- `tools/`: the setup script for a new consumer, with a starter pull request workflow and the update
  workflow. Then the test consumers and the parallel Pester runner.

What a consumer does when it takes this release:

- Run `tools/Add-AiSdlcConsumer.ps1` from a clone of AI.SDLC, or add `apm.yml` by hand as the README
  says. Then switch on Issues, run `Set-BranchRuleset.ps1` once, and set up the GitHub App of the
  update workflow.
