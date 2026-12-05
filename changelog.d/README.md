# Release note fragments

A pull request of AI.SDLC writes its release note here, in its own file, and leaves `CHANGELOG.md` and
the `version` in each `apm.yml` alone. Two waiting pull requests then do not conflict on them. ADR 0034
in `docs/adrs/` records why.

## The format

Name the file after the issue, such as `42.md`. Write it in this order:

1. A first line that names the part of the version the change raises, and why: `Raises Z, because it
   fixes a gate.` Use X for a complete overhaul, Y for anything new, and Z for a fix (ADR 0031).
2. A blank line, then one or more list items that start with `- `. Each item names the issue, as `(#42)`.
   A long item goes on over more lines that start with two spaces.
3. Only when a consumer must act: a blank line, the exact line `What a consumer does when it takes this
   release:`, a blank line and a list of steps.

`tools/Check-PackageVersion.ps1` fails a fragment that breaks this format.

## At release time

The pull request that ships a release runs `pwsh tools/Build-ReleaseEntry.ps1` as its last step, then
`apm install` twice. The script joins every fragment into one entry of `CHANGELOG.md`, sets the version
in each `apm.yml`, and deletes the fragments. This file stays.
