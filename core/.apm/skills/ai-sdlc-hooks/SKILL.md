---
name: ai-sdlc-hooks
kind: knowledge
user-invocable: false
description: >
  What the AI-SDLC hooks do and why one refused or commented on a step: the push check, the
  reading-level and build check after an edit, the compact suggestion, the autolearn prompt and the
  git hooks. Use when a hook denied a push, when a hook message needs explaining or looks broken, or
  when a fresh clone needs its hooks wired. Do NOT use to run the pre-flight (run-preflight), to
  finish a change (wrap-up) or for a gate result (ai-sdlc-gates).
---

# AI-SDLC hooks

The agent hooks run in every agent tool that reads `.claude/settings.json`, and the scripts they call
sit in this skill's `scripts/` folder. The git hooks sit in `githooks/`, and `Initialize-AiSdlc.ps1`
points `core.hooksPath` at that folder.

## The agent hooks

| Event | Script | What it does |
|---|---|---|
| Before a Bash or PowerShell command | `Deny-IncompletePush.ps1` | Asks the developer before a plain push to `main` or `master` and before a push of a commit without a green pre-flight receipt; one prompt names every reason (ADR 0030). A plain push to `main` runs with no prompt when `git.allowTrunkPush` is true on the remote `main`. It refuses a push of an unfinished change, and a push that may rewrite `main`, such as a force push or a delete, whatever the setting. A refusal wins over an ask. It looks the receipt up for the commit of each pushed ref, not for `HEAD`. A push that sends nothing new, such as a tag on a commit the remote has or a branch delete, needs no receipt. It also catches a matching push (`:` or `+:`), a wildcard push outside `refs/tags/`, a target such as `HEAD:heads/main`, and a push with no refspec while `push.default`, `remote.<name>.push` or `remote.<name>.mirror` can reach `main`. It refuses any `git -c` or `--config-env` option, and a bare push whose `branch.<name>.merge` names `main`. It refuses a push whose commit it cannot tell, and a command that pushes to two repositories. While `aisdlc.json` cannot be read, or a hook module cannot load or lacks a function, it refuses every push. When the completeness check cannot start, the receipt check still runs, and a green receipt allows the push with a note. A note is a signal: the developer sees it, and the agent gets the same text. After an unexpected error the hook allows the push with a warning, or asks when it already found an ask. It lets a command through that only names git push as text, such as a `grep` or a commit message, when each part only reads or prints and holds no `$(` or backtick (#155). Only a person pushes with `--no-verify` |
| Before a Bash or PowerShell command | `Deny-AgentMerge.ps1` | Asks the developer before `gh pr merge`, a `gh api` call to a pull request merge endpoint, `gh pr ready` and the `markPullRequestReadyForReview` mutation. The reason names the action: a merge, an auto-merge that runs later, or a publish. So the agent merges or publishes a draft only when the developer approves that one command in the permission prompt (clause C09, ADR 0030). Where no prompt can show, such as a run with `-p`, the tool refuses the ask. Like the other hooks, it lets the command through when it cannot judge it |
| Before a Bash or PowerShell command | `Invoke-GitReadSignal.ps1` | Gives the agent one line, and lets the command run, when `git fetch`, `git log`, `git diff` or `git show` uses an option that runs a program or writes a file: `--upload-pack`, `--ext-diff` or `--output`, also quoted, joined or shortened. It also gives one line when it cannot read such a command as plain words. It never returns a permission decision, so the developer's own prompt stays as it is (ADR 0030) |
| Before an edit or write | `Deny-SharedFileEdit.ps1` | Refuses an edit to a file listed in `apm.lock.yaml`, and names its source in AI.SDLC |
| Before an edit or write | `Invoke-CompactSuggestionHook.ps1` | Suggests a compact at a logical boundary when the context window is full |
| After an edit or write | `Invoke-PostEditCheck.ps1` | Runs the reading-level and em-dash gates on a markdown file, and hands any other file to the `postEdit` script of the pack that claims its extension, for example the dotnet build of a C# file |
| When a prompt arrives, and at stop | `Invoke-AutolearnHook.ps1` | Reminds the agent to capture a correction as a lesson, asks two lesson questions after a request to update its advice, and names the open lesson proposals on the first prompt of a session. It skips each complete report from another agent |

The dotnet pack adds one more: `Deny-StaleGraphQuery.ps1` in `dotnet-code-graph` refuses a raw
`graphify` query in Bash or PowerShell on a stale code graph.

## The git hooks and the setup

- `githooks/pre-push` first refuses a push to `main` or `master`, the same rule as
  `Deny-IncompletePush.ps1`, so it also holds for GitHub Copilot and a push from a terminal. With
  `git.allowTrunkPush` it lets a fast-forward of `main` through, never a delete or a force push. Then it
  runs the blocking gates, which include the doc-drift check when the dotnet pack is installed. It
  skips them when a passing pre-flight receipt covers the tree of the tip commit of each pushed ref
  (`Test-PushReceipt.ps1` in `ai-sdlc-gates`). The pre-flight ran the same gates on that content, and
  the pull request build still runs them. A push that only deletes refs, or whose commits
  the remote already has, runs no gate at all. Only the refs of the remote being pushed to count. Both
  push hooks judge this with one rule, `Test-PushSendsNothingNew` in `PreflightReceipt.psm1`. It also shows the change-completeness report and the `Last checked` report, which are advisory and never fail the push. On a network share, the gates run on a local checkout of the pushed commit, which is much faster. The git data of that checkout stays on the share, so the hook trusts the checkout folder through `GIT_CONFIG_COUNT` (`safe.directory`), only for the gates. Without it, git refused the checkout as "dubious ownership" and the secret scan read 0 commits. Last, it
  hands the same ref lines on to `git lfs pre-push`, so the LFS objects are uploaded. The other
  hooks refresh the code graph, and do nothing when the graph tooling is absent.
- `githooks/git-lfs-hook` is shared by `pre-push`, `post-checkout`, `post-commit` and `post-merge`.
  Git ignores the LFS hooks in `.git/hooks` once `core.hooksPath` is set, so these hooks hand on to
  Git LFS themselves. Without `filter=lfs` in `.gitattributes` nothing changes, and without `git-lfs`
  a repository that uses LFS fails the push with a clear message.
- `githooks/commit-msg` removes a `Co-authored-by` trailer that names a coding tool; it never fails.
- A clone that still points `core.hooksPath` at an older folder, such as `.githooks/`, moves to
  `githooks/` the next time `Initialize-AiSdlc.ps1` runs.
- `scripts/Install-AiSdlc.ps1` is the one command for a fresh clone. It checks Windows long paths
  and switches them on when they are off, with one administrator prompt. It never does that in a
  CI run, and `-SkipLongPaths` leaves them alone. Then it checks the GitHub login (`gh auth status`),
  as advice only: a failed login check never skips `apm install`. It installs
  the pinned APM with `Install-Apm.ps1` when APM is missing, and warns when an installed APM is not
  the pinned version. It runs `apm install --frozen`, or plain `apm install` when there is no lock
  yet. On a network share it runs APM in a local worktree and copies the result back (`Invoke-ApmInstall`),
  because APM 0.31.0 left changed skill folders empty there. `Update-AiSdlc.ps1` runs `apm audit --ci` in that same worktree, because `apm_modules` exists only there. Then it runs `Initialize-AiSdlc.ps1`. When the knowledge folder (`paths.knowledgeRoot`) is missing, it
  says so, with the `gh repo clone` command when `knowledge.repository` is set. When a blocking setup check fails, it skips `apm install` and says so.
  It still runs `Initialize-AiSdlc.ps1`, and then exits 1. It works before APM is on the machine,
  because the repository commits the installed files.
- `scripts/AiSdlcSetup.ps1` holds the setup steps that the setup and update scripts share: the GitHub
  login check (`Test-GitHubLogin`), the advice after a failed `apm install`, and the hook executable bit.
- `scripts/Initialize-AiSdlc.ps1` wires `core.hooksPath`, checks the core tools and runs the `setup`
  script of each installed pack. When no ignore rule covers `temp/`, it adds `temp/` to
  `.git/info/exclude`, so a pre-flight receipt is never committed. It does the same for the folder
  that `paths.preflightReceipts` names when that folder is outside `temp/`, with a rule from the root
  such as `/out/`. It takes `-Minimal`, `-SkipRestore`, `-SkipGraphify`,
  `-SkipGlobalGitConfig` and `-WhatIf`.

## Rules every hook script follows

- **Filter inside the script, before anything slow.** GitHub Copilot CLI ignores the `if` field and runs
  every hook entry in turn before each tool call. So a script checks the command or file first, before
  it loads a slow module, and exits 0 in silence when it does not apply. Only `HookPayload.psm1` may
  load first, because a script needs it to read the payload. Keep one entry per tool.
- **Fail open.** A payload the script cannot read, a missing file or a bug exits 0 with no output.
  A hook error is a deny in Copilot CLI. The one exception: the push hook refuses a push while
  `aisdlc.json` or a module is broken. An unexpected error in it still allows the push, with a warning.
- **Read every payload shape** through `HookPayload.psm1`. Claude Code sends `tool_input`. Copilot CLI
  sends `tool_input` or `toolArgs`, sometimes as a JSON string. A GPT model in Copilot edits with
  `apply_patch`, which sends the text of the edit, and one such edit can name several files.
- **Return context in both shapes.** After a prompt or an edit, Copilot CLI reads `additionalContext`
  at the top level, and Claude Code reads it in `hookSpecificOutput`. `New-HookContextOutput` writes both.
- **Find the script through `CLAUDE_PROJECT_DIR`**, so a `cd` does not break the hook. `pwsh -Command`
  turns any exit code but 0 into 1, so a hook refuses with its JSON decision and exit 0.
- **Read repository paths from `aisdlc.json`** through `AiSdlcConfig.psm1` in the `ai-sdlc-gates` skill.

## When a hook refused a step

- A push to `main` or `master` was refused: it may rewrite `main`, such as a force push or a delete.
  Push the story branch and open or update its pull request. A plain push to `main` asks the developer.
- A push asked for a missing pre-flight, or any other push was refused: run `wrap-up`. It commits the change and ends with the pre-flight on
  that commit. Never push with `--no-verify`; only a person does that.
- A push was refused for a setting, a module, a `git -c` option, a form the hook cannot read, or two
  repositories in one command. Fix the setting or run `apm install`, and push one repository in the
  plain form `git push [options] <remote> <branch>`. If it still cannot go, the agent stops and gives
  the person the push command in a code block.
- The push check judges the repository the push targets: the `cwd` of the hook payload, or a folder
  named in a plain form such as `git -C <dir> push`. The help block of `Deny-IncompletePush.ps1` lists
  the forms; in a git worktree the `cwd` is the worktree. The edit hooks do the same.
- An edit was refused: the file is shared. Change it in AI.SDLC; the handbook page on the layout says
  how to try the change against a local clone first.

## Sources

- [The layout of the shared AI-SDLC](/.claude/skills/ai-sdlc-handbook/references/layout.md) - core, packs, repo files and the local clone.
- [Orchestration](/.claude/skills/ai-sdlc-handbook/references/orchestration.md) - the two human checkpoints the push check protects.

## Standing rules

Two rules hold in every run of every skill, and each is defined in one place:

- **Language.** Everything we keep is English, at CEFR B2 sentences and B1 words; chat follows the
  language the user writes in. See [language conventions](/.claude/skills/ai-sdlc-handbook/references/language.md).
- **Autolearn.** A lesson from this session that would change a future run goes to its durable home,
  proposed and never written in silence. See [autolearn](/.claude/skills/ai-sdlc-handbook/references/autolearn.md).
