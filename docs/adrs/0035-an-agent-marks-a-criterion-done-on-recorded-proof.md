---
story: "#192"
phase: governance
step: write-adr
intent:
  assumption: "a second agent links the right test to each criterion, so a Done is true"
  decision-drivers:
    - "tests already prove most criteria, so a person who confirms each one repeats work"
    - "the criteria that need a person were mixed with the others in the pull request"
    - "publish, merge and close stay with the person (clause C09)"
relates:
  constitution: core/.apm/skills/ai-sdlc-handbook/references/constitution.md
  orchestration: core/.apm/skills/ai-sdlc-handbook/references/orchestration.md
  implement: core/.apm/skills/implement/SKILL.md
  reviewer: core/.apm/agents/test-analyzer.agent.md
  planner: core/.apm/agents/architect.agent.md
  docs: docs/packages/core.md
because:
  constitution: "clause C09 now lets an agent mark a criterion Done on recorded proof, and moves to version 1.6"
  orchestration: "holds the rules and the line format of Done and For you"
  implement: "marks a criterion Done after the green pre-flight"
  reviewer: "links each criterion to the test that asserts it, and did not build the change"
  planner: "picks the proof of each criterion: a test, an agent check or a step for a person"
  docs: "the technical page of the core package"
---

# ADR 0035: An agent marks a criterion Done on recorded proof

**Status:** Accepted
**Date:** 2026-12-22
**Supersedes:** none
**Superseded by:** none

## Context

Clause C09 said that an agent never marks an acceptance criterion done. The agent listed the test of each
criterion, and a person had to confirm each one. A test already proves most criteria, so the person
repeated the work of a machine. The few criteria that do need a person stood between the others, so they
were easy to miss.

An agent can still be wrong. A builder that judges its own tests sees what it meant to build, not what
the test checks. So a Done needs a second reader, and it needs proof that a person or a script can look up.

## Decision

1. **An agent may mark a criterion Done on recorded proof.** For a criterion with a test, that is a test
   that passed on the final change. The `test-analyzer` agent, which did not build the change, confirmed
   that the test asserts the criterion.
2. **A criterion that no test can prove may be Done on an agent check.** An agent that did not build the
   change does the check. The line says that an agent did it, and names the check and the result.
3. **Every other criterion goes to the "For you" list**, with the step to take and the result to expect.
   When no second agent could run, every criterion goes there.
4. **The status lives in the pull request description only.** The issue gets no status and no checkbox.
   The format is in `orchestration.md`, under "Done or For you".
5. **Publish, merge and close stay with the person.** The two checkpoints of ADR 0004, ADR 0024 and ADR 0030 stay as
   they are. Only the evidence record in point 4 of ADR 0004 now shows a proof per criterion.
   A pull request with every criterion Done still waits for the person.

## Consequences

**Positive:**

- The person reads a short list of steps instead of every criterion.
- Each Done names its proof, so the person can still check any of them.
- One line per criterion in a fixed format lets a gate find a criterion that is left out.

**Negative:**

- The clause is less strict for every repository that installs the core.
- A reviewer that links the wrong test gives a false Done. A script cannot see that: it can check that the
  test exists, not what the test means.
- After a push that changes code or tests, the proofs must be checked again.

**Neutral:**

- The person still reads the code and approves with the merge.

## Alternatives considered

1. **Keep the old rule.** Rejected, because the person then confirms by hand what a test already proves.
2. **Let the builder mark its own criteria.** Rejected, because nobody then checks whether the test
   observes the criterion.
3. **Tick a checkbox in the issue.** Rejected, because the issue is written at refinement. The proof
   belongs to one version of the code, and the pull request is where that version is.
4. **Send every criterion without a test to the person.** Rejected, because an agent can run a command
   and read its result just as well. The line says that an agent did it, so the person can do it again.

## Verification

- `Check-CriteriaProof.ps1` of the github-issues pack compares the criteria of the story with the
  description, and has its own Pester tests. It is advisory.
- Not covered by a test: whether the named test really asserts the criterion. `test-analyzer` judges
  that, and the person can check it.
- Not covered by a test: that an agent follows the rule. A real run shows it, in its pull request.

## References

- #192 - the story, with its acceptance criteria.
- #193 - the gate that compares the criteria with the proof.

## Related

- [ADR 0004](0004-two-human-checkpoints-and-one-skill-model.md) - the two checkpoints, which stay.
- [ADR 0024](0024-the-agent-opens-a-draft-pull-request-and-the-person-publishes-it.md) - the publish by the person, which stays.
- [ADR 0026](0026-a-test-proves-the-teams-own-logic-not-the-frameworks.md) - what a test proves.
- [ADR 0030](0030-a-hook-signals-asks-or-refuses.md) - the click for a merge or a publish, which stays.
- [core](../packages/core.md) - the package that holds the build loop.
- [ADR index](README.md) - the list of decisions in this repository.
