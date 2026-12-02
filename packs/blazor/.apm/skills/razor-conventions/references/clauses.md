# Constitution (blazor clauses)

These clauses hold in every repository that installs the blazor pack. They carry the `RAZOR-` prefix,
which says they live in this pack. The core clauses and the ID scheme are in the
[core constitution](/.claude/skills/ai-sdlc-handbook/references/constitution.md).

**Version:** 1.0

## RAZOR-01: A component keeps the house shape

- **Statement:** A Razor component has no `I*State` interface over its state class and no inline
  `<style>` block. Only the one document root holds a `<!DOCTYPE`. A component attribute, such as
  `[Parameter]` or `[Inject]`, stands on its own line above its member.
- **Rationale:** A test that uses the real state class reads better than one through an interface, and it
  cannot go out of date. Styles in the component's `*.razor.css` follow the OWASP guidance, so no page
  needs `unsafe-inline`. A page renders one way, through `App.razor` and the router, not as a second
  document. [razor.md](razor.md) gives each rule with its example and its reason.
- **Enforcement:** `.claude/skills/razor-conventions/scripts/Check-RazorConventions.ps1` (blocking gate)
  - active. Code review - active for the rules no script checks.
- **Short form:** A Razor component keeps the house shape: no state interface, no inline style, one
  document root, attributes above their members.

## Related

- [Razor rules](razor.md) - every rule with its example and its reason.
- [razor-conventions](../SKILL.md) - the skill that carries this clause into a build or a review.
- [Core constitution](/.claude/skills/ai-sdlc-handbook/references/constitution.md) - the core clauses and the
  clause ID scheme.
