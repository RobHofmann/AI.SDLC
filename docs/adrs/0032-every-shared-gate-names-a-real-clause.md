---
story: "#140"
phase: governance
step: write-adr
intent:
  assumption: "a reader of a failing gate learns which rule broke only when the gate names a clause that states that rule"
  decision-drivers:
    - "twelve shared gates named the marker AI-SDLC, which points at no rule a person can read"
    - "a clause must state the rule its gate keeps, so a gate is never forced onto a clause that says something else"
    - "a repository gate keeps its own freedom, because a consumer must not have to act on this release"
relates:
  constitution: core/.apm/skills/ai-sdlc-handbook/references/constitution.md
  razor: packs/blazor/.apm/skills/razor-conventions/references/clauses.md
  test: core/tests/skills/ai-sdlc-gates/scripts/GateNames.Tests.ps1
  gates: core/.apm/skills/ai-sdlc-gates/gates.json
because:
  constitution: "holds the four new core clauses C15 to C18"
  razor: "holds the pack clause RAZOR-01 of the Razor gate"
  test: "fails a shared gate that names no clause, a clause that does not exist, or the marker"
  gates: "names a real clause for each core gate"
---

# ADR 0032: Every shared gate names a real clause

**Status:** Accepted
**Date:** 2026-12-02
**Supersedes:** none
**Superseded by:** none

## Context

Every gate entry names a clause, which the run header shows next to a failure. Twelve shared gates named
the marker `AI-SDLC` instead. The marker says "a rule of the framework", but no page states that rule. A
person who sees such a gate fail cannot read which rule broke, or why it holds.

Two rules that these gates keep had no clause: a change traces to a story, and an installed shared file
stays as shipped. Five more gates fit no clause at all. Forcing them onto a clause that states something
else, such as the private-term gate onto C03 (secrets), would mislead the reader.

## Decision

Every gate in a `gates.json` of a package names a constitution clause or a pack clause that exists. The
core gets four clauses:

- **C15:** a change traces to a story (`Check-PrHygiene.ps1`, `Check-ArtifactGraph.ps1`).
- **C16:** installed shared files stay as shipped (`Check-SyncManifest.ps1`, `Check-LocalPackages.ps1`).
- **C17:** a skill or agent keeps the shape of its kind (`Check-SkillHygiene.ps1`,
  `Check-AgentHygiene.ps1`, `Check-AgentsFileSize.ps1`).
- **C18:** a public repository holds no private information (`Check-PrivateTerms.ps1`).

The blazor pack gets RAZOR-01 for `Check-RazorConventions.ps1`. The other gates that named the marker
move to the clause that already states their rule. `Check-ChangeCompleteness.ps1` moves to C04.
`Sync-AgentsFile.ps1` and `Sync-AllowRules.ps1` move to C12, whose enforcement line already names them.

A gate in `repoGates` of `aisdlc.json` may still name `AI-SDLC`. It is the repository's own gate, so a
consumer does not have to act on this release.

## Consequences

**Positive:**

- A failing shared gate always points at a clause with a statement and a reason.
- `GateNames.Tests.ps1` stops a new shared gate that names the marker.

**Negative:**

- The core has four more clauses, which every session loads. The issue asked for two. The other two
  exist because four gates had no honest home in the core: three skill and agent gates, and the
  private-term gate.

**Neutral:**

- A repository gate can still name the marker. A later decision can close that too, with a consumer step.

## Alternatives considered

1. **Two clauses only, the marker as an exception for five gates.** Rejected: it keeps the problem for
   the five gates that need a clause most, and a test would have to list the exceptions.
2. **Map each gate to the nearest existing clause.** Rejected: the private-term gate on C03 or the skill
   gates on C12 would name a rule that does not say what broke.

## Verification

- `pwsh -c "Invoke-Pester core/tests/skills/ai-sdlc-gates/scripts/GateNames.Tests.ps1"` passes, and fails
  when a `gates.json` entry names `AI-SDLC` or a clause that does not exist.
- Read `docs/gates.md`: no shared gate shows the marker.

## References

- [ADR 0005](0005-the-gate-contract.md) - the gate contract, which gives each gate entry its clause.
- [Gates](../gates.md) - the list of every gate with the clause it names.

- `core/.apm/skills/ai-sdlc-handbook/references/constitution.md` - the clauses C15 to C18.
- `packs/blazor/.apm/skills/razor-conventions/references/clauses.md` - RAZOR-01.
- #140, the story of this decision.
