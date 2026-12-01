---
story: "#130"
phase: governance
step: write-adr
intent:
  assumption: "a consumer learns what it must do from the consumer-step line of the CHANGELOG, not from the major number"
  decision-drivers:
    - "the old rule made a new major version for any change a consumer must act on, such as one renamed skill or one changed clause"
    - "the major number should change only when almost everything changes"
    - "the update pull request already shows every consumer step, whatever part of the version moved"
relates:
  agents: AGENTS.md
  changelog: CHANGELOG.md
  update: core/.apm/skills/ai-sdlc-hooks/scripts/New-AiSdlcUpdatePullRequest.ps1
  steps: tools/Check-ChangelogConsumerSteps.Tests.ps1
  docs: docs-functional/new-version.md
because:
  agents: "step 3 of How a change moves holds the rule"
  changelog: "each entry sits under the version its change raises"
  update: "copies the consumer steps of every release into the update pull request, whatever part of the version moved"
  steps: "keeps the consumer-step line exact, so the update pull request finds every step"
  docs: "tells a consumer what each part of a version number means"
---

# ADR 0031: A major version only for a complete overhaul

**Status:** Accepted
**Date:** 2026-12-01
**Supersedes:** none
**Superseded by:** none

## Context

Step 3 of "How a change moves" in `AGENTS.md` raised the major version (X) for any change a consumer
must act on. One renamed skill, or one changed clause, then makes a new major version. Under that rule,
v2.0.0 was a major release, and the change of clause C09 in #120 would have been v3.0.0.

The major number is not what tells a consumer what to do. The CHANGELOG entry lists each step under the
line `What a consumer does when it takes this release:`. `Get-ConsumerStep` in
`New-AiSdlcUpdatePullRequest.ps1` copies the steps of every release since the consumer's old version
into the update pull request, also when only Y or Z moved. No tool reads which part of the
version moved.

## Decision

AI.SDLC raises one part of the version per release, by what the release does:

- **Fix (Z):** a fix to something that already exists, also in `tools/`.
- **New (Y):** anything new: a skill, gate, agent or behaviour, also in `tools/`. Also when a consumer
  must act on it, such as a renamed skill, a changed clause or a moved page.
- **Overhaul (X):** only a complete overhaul of the AI-SDLC. That overhaul is named in its own ADR.

A release that raises Y or Z and needs a consumer step lists it under the consumer-step line, as before.
The release that the CHANGELOG held as v3.0.0 was never tagged, so it ships as v2.2.0.

## Consequences

**Positive:**

- The major number keeps its meaning: almost everything changed.
- A change that asks a small step of a consumer ships as a minor release, with its steps in the update
  pull request.

**Negative:**

- A consumer that reads only the version number does not see that a minor release asks something of
  it. The update pull request lists the steps at the top, so the person who reviews it still sees them.

**Neutral:**

- A change in `tools/` no longer raises Z by itself: a new behaviour there raises Y, like anywhere else.
- `tools/Check-PackageVersion.ps1` checks that every `apm.yml` names the newest CHANGELOG version. Since
  v2.3.0 (#142) it also checks that the newest entry has a line that says which part goes up, and why.
  Whether that part is the right one stays a check in review.

## Alternatives considered

1. **Keep the old rule.** A major version for every consumer step. Rejected: it makes a new major
   version for a rename, so the number grows fast and says little.
2. **Strict semantic versioning.** A major version for any change that breaks an older use
   ([Semantic Versioning 2.0.0](https://semver.org/), item 8). Rejected for the same reason: a moved page
   breaks a link, which is a small step, not a new generation. The consumer steps carry what a consumer
   must do.

## Verification

- Read step 3 of "How a change moves" in `AGENTS.md`: it names the three parts as above.
- Check the CHANGELOG entry of a pull request: a new skill or a rename raises Y, a fix raises Z.
- `tools/Check-ChangelogConsumerSteps.Tests.ps1` keeps the consumer-step line exact. `tools/Check-PackageVersion.ps1`
  fails when the newest entry has no reason line. Nothing tests that the line names the right part.

## References

- `AGENTS.md`, step 3 of How a change moves - the rule.
- `core/.apm/skills/ai-sdlc-hooks/scripts/New-AiSdlcUpdatePullRequest.ps1` (`Get-ConsumerStep`,
  `New-UpdateDescription`) - copies the consumer steps into the update pull request, whatever part of the
  version moved.
- [Semantic Versioning 2.0.0](https://semver.org/) - the strict rule that this ADR does not follow.
- #130, the story of this decision; #120, the change that the old rule made a major release.

## Related

- [ADR index](README.md) - the list of decisions in this repository.
- [ADR 0001](0001-ai-sdlc-is-shared-as-apm-packages.md) - one version for every package of AI.SDLC.
- [Taking a new version](../../docs-functional/new-version.md) - what a version number means for a consumer.
