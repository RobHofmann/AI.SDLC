---
story: "#119"
phase: governance
step: write-adr
intent:
  assumption: "the tools turn a hook ask into a refusal wherever no person can answer the prompt, so a hook never has to read the permission mode"
  decision-drivers:
    - "the guards exist against mistakes of the agent, not against misuse, because the developer leads every session and a person reviews every pull request"
    - "a refusal also stops the agent when the developer really wants the action, such as a merge at the end of a session"
    - "a prompt on a command that is fine is noise, and noise teaches the developer to click without reading"
    - "a go in the chat can be misread, and a click on the permission prompt cannot"
relates:
  merge: core/.apm/skills/ai-sdlc-hooks/scripts/Deny-AgentMerge.ps1
  push: core/.apm/skills/ai-sdlc-hooks/scripts/Deny-IncompletePush.ps1
  shared: core/.apm/skills/ai-sdlc-hooks/scripts/Deny-SharedFileEdit.ps1
  postedit: core/.apm/skills/ai-sdlc-hooks/scripts/Invoke-PostEditCheck.ps1
  compact: core/.apm/skills/ai-sdlc-hooks/scripts/Invoke-CompactSuggestionHook.ps1
  rules: core/.apm/skills/ai-sdlc-gates/gates.json
  payload: core/.apm/skills/ai-sdlc-hooks/scripts/HookPayload.psm1
  prepush: core/.apm/skills/ai-sdlc-hooks/githooks/pre-push
  constitution: core/.apm/skills/ai-sdlc-handbook/references/constitution.md
  docs: docs/packages/core.md
because:
  merge: "its refusals of a merge and a publish become asks (#120)"
  push: "its refusals of a push to main and a push with no receipt become asks, and its other refusals stay (#120)"
  shared: "its refusal stays, because no approval makes an edit of an installed copy right"
  postedit: "it is already a signal, and stays one"
  compact: "it is already a signal, and stays one"
  rules: "the allow rules stay, and the ask rules for git read options become a signal (#116)"
  payload: "writes the additionalContext output that a signal uses, in the shapes both tools read"
  prepush: "the git hook that also refuses a push to main, which an approved ask does not pass"
  constitution: "clause C09 says a merge or a publish needs the developer's approval in the permission prompt (#120)"
  docs: "the technical page of the core package, which lists the hooks"
---

# ADR 0030: A hook signals, asks or refuses

**Status:** Accepted
**Date:** 2026-11-30
**Supersedes:** point 5 of [ADR 0004](0004-two-human-checkpoints-and-one-skill-model.md), point 1 of [ADR 0006](0006-hooks-enforce-what-must-happen-every-time.md) and point 2 of [ADR 0024](0024-the-agent-opens-a-draft-pull-request-and-the-person-publishes-it.md)
**Superseded by:** none

## Context

Each superseded point is replaced only in the part that refuses a merge, a publish or a push.

The AI-SDLC guards agent commands in four ways: allow rules, ask rules, hooks that refuse, and hooks that
only report. Each guard was added on its own, with no shared rule behind it. This ADR gives them one rule.

The threat is a mistake by the agent, not misuse. The developer leads every session, and a person reviews
every pull request. A refusal also stops the agent when the developer really wants the action. A prompt
on a command that is fine is noise.

What the tools do, checked on 2026-11-30 with Claude Code 2.1.322 and GitHub Copilot CLI 1.0.112. "Docs"
is the vendor page, "test" is a run with a throwaway hook in a scratch folder. The runs are on #119.

- **Claude Code reads three decisions from a PreToolUse hook.** `permissionDecision` is `allow`, `deny`,
  `ask` or `defer`. `ask` shows the permission prompt, with the reason in it. A hook may also return only
  `additionalContext`, with no decision. The command then runs as if no hook had spoken, and the text
  reaches the model next to the tool result (docs and test). The text never approves a command: a
  command that needs approval still prompts (test).
- **A hook ask wins over an allow rule** (test). An ask rule or a deny rule in settings wins over a hook
  allow (docs).
- **The prompt shows in every interactive mode.** In auto mode the classifier does not decide a hook
  ask; the prompt goes to the person (docs). In an interactive `bypassPermissions` session the prompt
  showed (test). The docs say this for an ask rule only, not for a hook ask.
- **Where no person can answer, the ask is a refusal.** A `-p` run refused the hook ask in all six
  modes: `default`, `acceptEdits`, `plan`, `auto`, `dontAsk` and `bypassPermissions` (test). `dontAsk`
  refuses every call that would prompt (docs).
- **The Claude Code payload carries the mode** as `permission_mode` (docs and test). The Copilot CLI
  payload has no mode field (docs and test).
- **Copilot CLI reads the hooks in `.claude/settings.json`** (docs). In a `-p` run with
  `--allow-all-tools` it refused a hook ask: "no one to approve hook" (test). It also refuses an ask in
  `autopilot` and in the cloud agent (docs). What its interactive mode does with an ask is not in the
  docs and was not tested.
- **Copilot CLI reads a PreToolUse `additionalContext`**, in the flat shape and in the nested shape
  (test). The docs do not name `additionalContext` for this event, so this fact has one source and
  holds for version 1.0.112.
- **Copilot CLI did not apply a Claude ask rule** from `.claude/settings.json` under `--allow-all-tools`
  (test). So an ask rule guards Claude Code only.
- **The git pre-push hook refuses a push to main too**, unless `git.allowTrunkPush` allows a plain push
  (`core/.apm/skills/ai-sdlc-hooks/githooks/pre-push`). With that setting on, `Deny-IncompletePush.ps1`
  lets a plain push to main through today. Without it, an approved ask on a push to main still meets the
  refusal of the git hook.
- **The git pre-push hook runs the blocking gates, not the full pre-flight.** So a push with no receipt
  can send commits that the tests and the coverage ratchet of the pre-flight have not checked.

## Decision

**1. Three results.** This rule covers the PreToolUse and PostToolUse hooks on a tool call. A hook that
catches a command gives one of three results.

- **Signal:** the command runs, and the agent gets a short text on what to check, as `additionalContext`
  with no permission decision.
- **Ask:** the hook returns `ask`, so the permission prompt shows with a reason that names the action.
  The developer's click on that prompt is the approval. A go in the chat never counts.
- **Refusal:** the hook returns `deny`, with a reason that names the fix.

A hook never returns `allow`, because that would skip the developer's own prompt.

**2. The test.** Ask two questions about the caught command, in this order. The first answer that is yes
gives the result.

1. Did the hook find a fault in the work that the agent can fix? Or is the command in the hook's scope
   while the hook cannot judge it, such as a push with a `-c` option or to two repositories? Then
   refuse, and name the fix. A click does not remove a fault. Where an exception is needed, the
   repository records it: a waiver trailer or a gate mode in `aisdlc.json`.
2. Is the action hard to undo, does it reach others before a person checked it, or did a required check
   not run? Then ask.

Otherwise, signal. The mistake shows up later, in a gate, the pull request build or the review.

A payload the hook cannot read, and a bug inside the hook, still fail open, as point 5 of
[ADR 0006](0006-hooks-enforce-what-must-happen-every-time.md) says. When one command meets an ask and a
refusal, the refusal wins.

**3. The place of every current guard.** The "Today" column is the code now. The "Result" column is
the target, which the story in the last column built. "Today" is the code before #116 and #120.

| Guard | Today | Result | Story |
|---|---|---|---|
| Allow rules in `gates.json`: read-only git, `git add`, `git commit`, `git switch`, `git checkout -b`, a push of a story branch, and the gate scripts | allow | stay; a mistake in them stays on the developer's own branch, and the push hook still checks the push | - |
| Ask rules `*--upl*`, `*--ext*` and `*--out*` on `git fetch`, `git log`, `git diff` and `git show` (`gates.json`) | ask | signal from a PreToolUse hook; the rules go, because an ask rule wins over the hook | #116 |
| Ask rules on `git push origin` and `git push --set-upstream origin` with a second word, a `:` or a special character (`gates.json`) | ask | stay; they keep the push allow rules from covering a refspec the push hook must judge | - |
| `Deny-AgentMerge.ps1`: merge a pull request | refuse | ask | #120 |
| `Deny-AgentMerge.ps1`: publish a draft | refuse | ask | #120 |
| `Deny-IncompletePush.ps1`: plain push to main or master | refuse, but allow a plain push when `git.allowTrunkPush` is on | ask; with `git.allowTrunkPush` on the remote main branch it stays allowed with no prompt, because the repository recorded that exception; a setting only in the working tree counts as none | #120 |
| `Deny-IncompletePush.ps1`: a push that may rewrite main (force, delete, `+` or `:` refspec, `--all`, `--mirror`, `--no-verify`, a chain, a remote that git sets up as a mirror) | refuse | stay refusal, with or without `git.allowTrunkPush`; no click makes a rewrite of main right, and the fix is a plain push or a pull request | #120 |
| `Deny-IncompletePush.ps1`: push with no green pre-flight receipt | refuse | ask; a required check did not run, but no fault was found | #120 |
| `Deny-IncompletePush.ps1`: completeness gap | refuse | stay refusal; the fix is `wrap-up`, and a waiver trailer records an exception | - |
| `Deny-IncompletePush.ps1`: a push in scope that it cannot judge (bad `aisdlc.json`, missing module, `-c` options, two repositories, unknown commit) | refuse | stay refusal, with the fix named | - |
| `Deny-IncompletePush.ps1`: `systemMessage` note after "could not check" and after an unexpected error | note to the developer | signal; the note stays for the developer, and the agent gets the same text | #120 |
| `Deny-SharedFileEdit.ps1`: edit of an installed copy | refuse | stay refusal; the next `apm install` drops the edit, so the fix is in AI.SDLC | - |
| `Invoke-PostEditCheck.ps1`: gate result after an edit | signal (PostToolUse) | stay signal | - |
| `Invoke-CompactSuggestionHook.ps1`: context size | signal | stay signal | - |

A git read option that runs a program or writes a file gets a signal, not an ask. The agent chose the
option itself, the effect stays on the developer's machine, and the threat is a mistake, not misuse.

The `Stop` hook of `Invoke-AutolearnHook.ps1` guards no tool call, so this rule does not cover it.

**4. Where an ask shows no prompt, the action stays refused.** The tools do this themselves. Claude Code
does it in a `-p` run and in `dontAsk`. Copilot CLI does it in a `-p` run, in `autopilot` and in the cloud
agent. So a hook does not read `permission_mode` to choose between ask and refusal. Under Copilot CLI it
could not, because the payload has no mode. A hook writes its decision in both shapes, as point 5 of
ADR 0006 says.

**5. What changes when.** The rule and the test hold from this ADR on. #116 built the signal for git
read options. #120 built the asks for a merge, a publish and the two pushes. It also changed clause C09:
an agent never signs off on its own judgement. A merge or a publish needs the developer's approval of
that one action in the permission prompt.

## Consequences

**Positive:**

- The agent can finish a merge, a publish or a push with no receipt in the session, when the developer
  approves that one action.
- A command that is fine runs with no prompt, so the prompts that remain are the ones that matter.
- A signal reaches the agent in both tools, also for a spelling that a rule on the command text misses.

**Negative:**

- An approved push to main still meets the git pre-push hook, which refuses it unless
  `git.allowTrunkPush` allows it. The branch rules on the server may refuse it too. The ask reason
  says so. Where the setting is on the remote main branch, a plain push runs with no prompt, as before.
- An approved push with no receipt can send commits that the tests and the coverage ratchet did not
  check. The pull request build still runs them.
- An approved `gh pr merge --auto` merges later. A push to the branch after the click then lands with no
  new click. The ask reason says so, so the developer approves it knowing that.
- A signal does not stop the command. A git option that runs a program still runs, and only the agent's
  next step can undo what it did.
- A `PermissionRequest` hook, a `--permission-prompt-tool` or a `canUseTool` callback can answer the
  prompt without a person (Claude Code docs). That is the developer's own setup, and it moves the
  approval away from a click.
- What Copilot CLI shows for an ask in its interactive mode is not known, and #120 did not check it.
- An ask rule does not guard Copilot CLI, so a guard that must hold in both tools lives in a hook.

**Neutral:**

- The git pre-push hook and the server rules keep their own refusals.

## Alternatives considered

1. **Keep every guard a refusal.** Rejected, because it stops the agent when the developer wants the
   action, and the developer then does it by hand.
2. **Turn these commands into ask rules.** Rejected, because a rule reads the command text, a quote or
   an escape gets past it, and it does not guard Copilot CLI.
3. **Let the hook read `permission_mode` and refuse in `bypassPermissions`.** Rejected, because an
   interactive `bypassPermissions` session still shows the prompt, and the Copilot payload has no mode.
4. **Accept a go in the chat as approval.** Rejected, because a chat message can be misread or passed
   on, and a click on the prompt cannot.
5. **Signal for a merge and a push to main too.** Rejected, because the signal arrives after the
   command ran, and these actions are hard to undo.

## Verification

- The runs behind each fact in Context are on #119, with the hook output shape and the tool versions.
- The tests of each hook check its result: `Deny-AgentMerge.Tests.ps1`, `Deny-IncompletePush.Tests.ps1`,
  `Deny-SharedFileEdit.Tests.ps1`, `Invoke-PostEditCheck.Tests.ps1` and
  `Invoke-CompactSuggestionHook.Tests.ps1` under `core/tests/`. They check the "Result" column, and that
  an ask is written in both shapes and never as `allow`, so a tool that cannot prompt refuses it.
- Not covered: a test cannot click a prompt. That an approved prompt runs the command and a declined one
  does not is a check by hand, which #120 left open.

## References

- #119 - the spike, with the evidence comment.
- #116 - the signal for git read options.
- #120 - the asks for a merge, a publish and the two pushes, and the change of clause C09.
- Claude Code hooks reference, PreToolUse decision control and `permission_mode`: https://code.claude.com/docs/en/hooks
- Claude Code permissions, rule order and ask rules: https://code.claude.com/docs/en/permissions
- Claude Code permission modes, actions no mode auto-approves: https://code.claude.com/docs/en/permission-modes
- GitHub Copilot hooks reference, `preToolUse` decision control: https://docs.github.com/en/copilot/reference/hooks-configuration

## Related

- [ADR 0004](0004-two-human-checkpoints-and-one-skill-model.md) - the merge by the owner that becomes an ask.
- [ADR 0006](0006-hooks-enforce-what-must-happen-every-time.md) - the hooks this rule sorts.
- [ADR 0024](0024-the-agent-opens-a-draft-pull-request-and-the-person-publishes-it.md) - the publish that becomes an ask.
- [core](../packages/core.md) - the package that holds the hooks.
- [ADR index](README.md) - the list of decisions in this repository.
