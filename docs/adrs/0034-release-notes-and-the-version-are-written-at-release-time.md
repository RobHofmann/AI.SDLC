---
story: "#190"
phase: governance
step: write-adr
intent:
  assumption: "the owner releases soon after a few pull requests merge, so the pull request that ships last can carry the release"
  decision-drivers:
    - "each pull request added a line under one untagged heading of CHANGELOG.md and set the version in every apm.yml, so two waiting pull requests conflicted on both"
    - "GitHub ignores merge=union on a pull request, so the line in CHANGELOG.md conflicted in the GitHub merge too"
    - "a version bump also changed the version lines of apm.lock.yaml, which every waiting pull request then had to rebase"
relates:
  fragments: changelog.d/README.md
  module: tools/ChangelogFragment.psm1
  release: tools/Build-ReleaseEntry.ps1
  gate: tools/Check-PackageVersion.ps1
  consumers: tools/Test-Consumers.ps1
  versions: docs/adrs/0031-a-major-version-only-for-a-complete-overhaul.md
because:
  fragments: "says how a pull request writes its note"
  module: "holds the format, so the tool, the gate and the tests read one rule"
  release: "joins the notes into one entry and sets the version"
  gate: "fails a broken fragment and one that would miss a release"
  consumers: "updates from the newest release, which now has its tag between releases"
  versions: "this record changes when an entry and its version are written, not which part goes up"
---

# ADR 0034: Release notes and the version are written at release time

**Status:** Accepted
**Date:** 2026-12-05
**Supersedes:** none
**Superseded by:** none

## Context

Each pull request of AI.SDLC added its note under the newest untagged heading of `CHANGELOG.md`, and set
`version` in every `apm.yml` to that release. Two waiting pull requests then changed the same lines. After
one merged, the other had to rebase on the note, on the version in each `apm.yml` and on the version lines
of `apm.lock.yaml`. `.gitattributes` merges `CHANGELOG.md` with the union driver, but GitHub ignores that
driver on a pull request.

The rebase stays for the other generated files: a replay of 29 merge pairs found a conflict in
`apm.lock.yaml` or `sync-manifest.json` in 27 of them (#190). This record removes the part that a pull
request writes by hand.

## Decision

- **A pull request writes a fragment.** It adds `changelog.d/<issue>.md` with a first line such as
  `Raises Z, because it fixes a gate.`, its list items and, when a consumer must act, the consumer step
  line and its steps. It leaves `CHANGELOG.md` and the version alone.
- **The pull request that ships a release runs `tools/Build-ReleaseEntry.ps1` as its last step.** The
  script joins every fragment into one entry, picks the next version from the highest part, sets it in
  every `apm.yml`, and deletes the fragments. So the merge is still ready to tag, and a release needs no
  pull request of its own. When the newest heading has no tag yet, the script adds to that entry.
- **The gate keeps the release whole.** `tools/Check-PackageVersion.ps1` fails a fragment that breaks the
  format. It also fails when fragments are left while the newest heading has no tag, because those notes
  would miss the release.
- **The format has one source.** `tools/ChangelogFragment.psm1` holds it for the tool, the gate and
  `tools/Check-ChangelogConsumerSteps.Tests.ps1`.

## Consequences

- Two waiting pull requests no longer conflict on the release note or on the version.
- The owner decides which pull request ships the release, and that pull request runs one more script and
  `apm install` twice.
- Between releases the newest heading of `CHANGELOG.md` has its tag. So `tools/Test-Consumers.ps1`
  updates a test consumer from the newest tag at or below that heading, not from the one below it.
- The checks of `tools/Update-PullRequestBranch.ps1` for a union merge of `CHANGELOG.md` now apply only to
  the pull request that ships a release.
- The rule of [ADR 0031](0031-a-major-version-only-for-a-complete-overhaul.md) about which part goes up
  stays. Each fragment names its part, and the highest one wins.

## Alternatives considered

- **Keep the note and the version in every pull request.** Rejected by the owner on #190: the conflicts on
  both cost a rebase after nearly every merge.
- **Fragments, but each pull request still sets the version.** Rejected: the version lines of `apm.yml`
  and `apm.lock.yaml` would still conflict.
- **A release pull request of its own.** Rejected: it needs its own story and its own CI run for each
  release, and the owner releases after a few merges.

## Sources

- Issue #190, with the replay of 29 merge pairs from 2026-12-04.
- [Git attributes, merge drivers](https://git-scm.com/docs/gitattributes#_defining_a_custom_merge_driver):
  a merge driver runs only in a local merge, not in the merge that GitHub makes.
