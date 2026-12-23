---
units:
  - tools
---

# tools

The `tools` unit provides scripts, tests, and workflow templates for shared AI-SDLC maintenance and consumer repository workflows.

## What it contains

### Scripts

- `tools/Add-AiSdlcConsumer.ps1` sets up the shared AI-SDLC in a repository that does not have it yet. It selects the packs: always `github` and `github-issues`, plus `dotnet`, `blazor` or `bicep` when the repository holds that code. It writes `aisdlc.json` with `github.repository` from the git remote, `apm.yml` pinned to one release tag of the AI.SDLC source, and a starter pull request workflow. Its `tracker.acceptedRepositories` names the AI.SDLC source, so the story check of an update pull request accepts the release issue. It changes nothing in AI.SDLC. It also writes the update workflow `.github/workflows/ai-sdlc-update.yml`, so the repository pulls each release itself. AI.SDLC keeps no list of consumers.
- `tools/Check-RetiredSkillNames.ps1` fails when `core/`, `packs/`, `docs/`, `docs-functional/`, `README.md`, `AGENTS.md`, `.claude/settings.json`, `.claude/CLAUDE.md` or a root `CLAUDE.md` names a skill by a name that a release retired. In a Markdown heading it also catches an old name of two or more words written with spaces, such as `# Generate code`. The names are in `config/retired-skill-names.txt`. It runs as a blocking repo gate (`repoGates` in `aisdlc.json`).
- `tools/Check-ModelVersions.ps1` fails when a file under `core/.apm` or `packs/<name>/.apm` names Opus, Sonnet or Haiku with a version number. So both tools use the newest model that the install offers, and a new version needs no release. A dated test result in the handbook page `pattern.md` may name a version. Its test file also checks that each hand-off uses the tested sentence. The model in an agent file must match each hand-off to that agent, the tables in the handbook pages `pattern.md` and `README.md`, and the list in `docs/packages/core.md`. It runs as a blocking repo gate.
- `tools/Check-ClosingKeywordExamples.ps1` fails when `core/`, `packs/`, `tools/`, `config/`, `test-consumers/`, `.github/`, `docs/`, `docs-functional/`, `README.md` or `AGENTS.md` writes a closing keyword, such as `Fixes`, with a hash sign and digits after it. An example writes `Fixes #n` instead, because a quoted real number closes that issue ([language rules](../core/.apm/skills/ai-sdlc-handbook/references/language.md)). It skips `CHANGELOG.md`, the sync manifest and every test file. It runs as a blocking repo gate.
- `tools/Build-ReleaseEntry.ps1` joins the release note fragments in `changelog.d` into one entry of `CHANGELOG.md`, and sets the next version in every `apm.yml` (ADR 0034). The highest part that a fragment raises picks the version. When the newest heading has no tag yet, it adds to that entry. It deletes the fragments and keeps `changelog.d/README.md`, which shows the format. The pull request that ships a release runs it last, then `apm install` twice. `tools/ChangelogFragment.psm1` holds the format for this script, the gate and the consumer step test.
- `tools/Check-PackageVersion.ps1` checks that the `version` in every `apm.yml` matches the newest `## vX.Y.Z` heading of `CHANGELOG.md`. When `apm.lock.yaml` exists at the root, it also checks that the lock file records that version for each local package (`./core`, `./packs/<name>`). Without the lock file it prints that it skipped this check. It also fails when the newest entry has no line such as `This release raises Y, because ...`. Review, not the gate, checks that the line names the right part. After a version bump, run `apm install` twice: APM 0.31.0 records the version of the old copy in `apm_modules/` on the first run. It runs as a blocking repo gate. It also fails a release note fragment in `changelog.d` that breaks the format of `tools/ChangelogFragment.psm1`. And it fails when fragments are left while the newest heading has no tag yet (ADR 0034). That check needs the tags, and it says so when the clone has none.
- `tools/Check-SharedAgentsPartSize.ps1` checks that shared `AGENTS.md` parts from all packages stay within a budget. It runs as a blocking repo gate.
- `tools/Invoke-PesterParallel.ps1` runs every test file under `core/`, `packs/` and `tools/` in its own process, several at once. The workflow and a local run both use it. The tests of the shared scripts sit under `<package>/tests/`, at the path of each script under `.apm/` ([ADR 0015](adrs/0015-the-tests-of-a-shared-package-live-outside-the-installed-package.md)). With `-CoverageFile` each test file measures the scripts and modules it tests: those in its own folder, or those in the `.apm/` folder of its skill. The run then writes one coverage file in a generic XML format. `tools/PesterCoverage.psm1` picks the files and writes the XML. The run keeps the time of each file in `temp/pester-times.json`. The next run starts the slowest files first, so a slow file does not end the run alone. Each run gives its test processes their own temp folder, so two runs on one machine cannot delete each other's files. `-Changed` runs only the tests a change can reach, against `origin/<github.trunk>` unless `-Base` names another ref. It follows a changed module or data file to the scripts and tests that name it. A page, a file a tool writes or a version-only `apm.yml` runs no test, and then it exits 3. `-ChangedOutsideCi` does the same outside GitHub Actions and runs everything inside it. `-ListOnly` prints the plan without running it. The shares of `-Shards` come from `tools/pester-weights.json`, the seconds of the slow test files in a CI run. The runner gives the heaviest file first to the share with the least weight so far, so the shares take about the same time (#175). A file the list does not name weighs `defaultSeconds`. A stale list only costs balance: the shares still run each file once. With `-Changed` the local run stays narrow (#181). When the runner changes or a changed script has no test, it runs the direct tests and the `sample` list of the weight file. It does the same when a change reaches more than `-MaxReach` (25) test files. The pull request build runs every file. With `-Ci` the runner lists the time of every file in the log. `-SplitFile` names a slow test file that splits its own work: with `-Shards` above 1 it runs in every share, first, with `AISDLC_TEST_SHARD` set to `<shard>/<shards>`. The workflow splits `GateOverlap.Tests.ps1` this way, in four "Gate overlap" jobs (#165, #183). It also splits `Deny-IncompletePush.Tests.ps1` and `Invoke-Preflight.Tests.ps1` over the seven core shares: each share runs only the top-level blocks for which `Test-InTestShare` of `ShareTestHarness.psm1` says yes (#186). `-IncludeFile` runs only the named test files, and `-ExcludeFile` leaves them out; the core shares leave out `GateOverlap.Tests.ps1`, which runs in its own job (#169). With `-Ci` each failure is also a GitHub Actions error annotation. `commands.test` in `aisdlc.json` runs it over `core/`, `packs/` and `tools/`, and `commands.testChanged` runs it with `-ChangedOutsideCi`, so a scoped pre-flight runs only the tests the change reaches.
- `tools/Test-Consumers.ps1` installs this repository's packages into each test consumer under `test-consumers/`. Then it runs `Add-AiSdlcConsumer.ps1` on a generated repository, the `setup-script` consumer. With `-Upgrade` it installs each test consumer at the previous release tag. Then it moves it to the change with the `Update-AiSdlc.ps1` of that old version, as a real consumer does. Before the first release there is no older tag, so that pass says so and passes. Both passes fail when an install puts a test file under `.claude/`. Then they copy the tests of each installed skill from `tests/` next to its scripts, and run them there through `tools/Invoke-PesterParallel.ps1`, each file in its own process. They run the same folders as `Invoke-LocalGates.ps1 -IncludeToolTests`: the scripts folder of each installed skill with a `gates.json`, and the folder of each repository gate (#165). `-PackageTests` picks which of them run: `All` (the default), `None`, a share such as `1/2`, or `ConsumerFiles`. `ConsumerFiles` runs only the 4 tests that read files of the consumer, such as its `AGENTS.md`. Every other copied test gives the same result as in the Pester shares. The workflow passes `ConsumerFiles`, and runs both passes of a consumer in one job (#169).
- `tools/Test-GateOverlapNeeded.ps1` says whether a change can affect a shared gate. Such a change touches a `gates.json`, `aisdlc.json`, a gate script or a file it names. It can also touch a module or data file beside the gates, the gate test harness, or the workflow. It exits 0 when `GateOverlap.Tests.ps1` must run, 3 when it need not, and 2 when git cannot read the change. The "Gate overlap" job runs it on a pull request and skips the matrix on exit 3 (#169). A push to `main` runs the matrix, unless a passing pull request run of the same tree ran it in every share (#183).
- `tools/Update-SyncManifest.ps1` writes the list of every file and hook each package delivers to a consumer, with its git hash, and the retired skill names. It also lists the names of the kept tests as `sharedTests`, and it stops on a test file under `.apm/`. It can also check that the list is current. The core gate `Check-SyncManifest.ps1` reads it.
- `tools/Update-PullRequestBranch.ps1` brings a waiting pull request up to date with `origin/<github.trunk>` in one step (#166). It refuses a working tree with changes. It rebases the branch; `.gitattributes` merges `CHANGELOG.md` with the union driver, so two lines added at the same place both stay. On a conflict only in generated files, it takes the side of main. Those are `apm.lock.yaml`, `sync-manifest.json`, `skill-catalog.json`, the gate list pages and the installed copies under `.claude/`. On a conflict in any other file it stops and leaves the rebase in progress. Then it runs the generators and `apm install` twice, and commits what they change. Last, it checks the changelog, because a union merge gives no warning. Since ADR 0034 only the pull request that ships a release changes `CHANGELOG.md`, so this check applies to that one. The added lines must sit under the newest heading, and that heading must have no tag yet. No heading and no consumer steps line may appear twice. A branch can be built on another pull request that main holds as a squash merge. Then the script keeps only the own commits of the branch (#173). It asks gh for the commits of each pull request merged since the branch started. It leaves out the leading commits that match one of them by hash or by subject. It never pushes.
- `tools/Update-SkillCatalog.ps1` writes the list of every skill and agent in every AI.SDLC package. It can also check that the list is current.
- `tools/Get-RoutingEvalChanges.ps1` lists the reasons to run the skill routing evals between two refs, usually the last release tag and `HEAD`. A reason is a skill that was added, removed or renamed, a skill description whose words changed, or a change of `config/skill-routing-prompts.txt`. It reads only the source skills under `core/` and `packs/`, not the copies under `.claude/`. With no reason it prints a line that the GitHub release can quote. It exits 0 after it prints the report, and 2 when a ref is unknown or git fails. It is not a gate, and no workflow runs it. Step 2 of the release steps in the README uses it, and the evals run on the maintainer's machine.
- `tools/Build-GateCatalog.ps1` writes the [gate list pages](gates.md) from the `gates.json` files and `repoGates`: the shared page `core/.apm/skills/ai-sdlc-gates/references/gate-catalog.md` and `docs/gates.md`. With `-Check` it fails when a page is out of date. A repository gate runs it.

### Tests

Most scripts have a matching test file:

- `tools/Add-AiSdlcConsumer.Tests.ps1`
- `tools/Build-ReleaseEntry.Tests.ps1`
- `tools/Check-ClosingKeywordExamples.Tests.ps1`
- `tools/Check-ModelVersions.Tests.ps1`
- `tools/Check-PackageVersion.Tests.ps1`
- `tools/Check-RetiredSkillNames.Tests.ps1`
- `tools/Check-SharedAgentsPartSize.Tests.ps1`
- `tools/Get-RoutingEvalChanges.Tests.ps1`
- `tools/Invoke-PesterParallel.Tests.ps1`
- `tools/PesterCoverage.Tests.ps1`
- `tools/Test-Consumers.Tests.ps1`
- `tools/Test-GateOverlapNeeded.Tests.ps1`
- `tools/Update-SkillCatalog.Tests.ps1`
- `tools/Build-GateCatalog.Tests.ps1`
- `tools/Update-SyncManifest.Tests.ps1`
- `tools/Update-PullRequestBranch.Tests.ps1`

The unit also contains `tools/PrPipeline.Tests.ps1`. It checks the pull request workflow `.github/workflows/pr.yml`: its triggers, its read rights, the SHA pins of its actions, and its jobs and matrices. It also checks that every script and action it names exists. It checks that the workflow runs no gate by hand, because the composite action runs every core, pack and repo gate once.

The unit also contains `tools/BuildLoopPackaging.Tests.ps1`. It checks that every row of the table of convention skills in `code-conventions` names a skill a package holds. It also checks that core ships the review agents and `spec-reviewer`, and that the dotnet pack ships no agent. No page may name the review agents as agents of the dotnet pack.

When changing a script, keep its matching test file in step with the change.

### Workflow templates

`tools/templates/workflows/` holds the starter workflow of a new repository. `Add-AiSdlcConsumer.ps1`
writes it once, when the repository has no `.github/workflows/pr.yml`. It fills the `{{Token}}`
placeholders: the repository name, the main branch, the runner and, for a .NET solution, the first `.sln`
it finds. The main branch and the runner come from `config/defaults.json`. After that the file belongs to
the repository; a later release does not touch it. The shared step it runs is not a template here: it
is the composite action of the core, in `ai-sdlc-gates/assets/actions/ai-sdlc-pr/`, so it moves with
each release.

| Template | Written as | What it is |
| --- | --- | --- |
| `pr.yml` | `.github/workflows/pr.yml` | The pull request workflow: a full-depth checkout, then the composite action of the core with the private term list from the secret `AISDLC_PRIVATE_TERMS`. Read rights only, and one run per pull request at a time. Other build and test jobs of the repository go next to it. |
| `ai-sdlc-update.yml` | `.github/workflows/ai-sdlc-update.yml` | The update workflow: every Monday and on demand, it signs in as a GitHub App (the variable `AISDLC_UPDATE_APP_CLIENT_ID` and the secret `AISDLC_UPDATE_APP_PRIVATE_KEY`) and runs `New-AiSdlcUpdatePullRequest.ps1` of the core, which opens one pull request for a newer AI.SDLC release. It fails with a message that names what to set when the App is not set up. |
| `dotnet-test-steps.yml` | steps inside `pr.yml`, only with the `dotnet` pack and a solution | The .NET SDK from `global.json`, then restore, build, test with coverage and the run settings, and merge the coverage files with `dotnet-coverage`. The workflow then passes the merged file to the action as `coverage-file`, which runs the C04 coverage ratchet. |

The script leaves the rest for the person, and prints it. Switch on Issues and add the labels, set up the GitHub App of the update workflow, and commit. Then `Set-BranchRuleset.ps1` from the `github`
pack makes the check of the workflow required on the main branch. The printed command names the check with
`-RequiredCheck`. That is the job name of the starter workflow. In an existing workflow, it is the job
that runs the shared step. The script prints that step apart from the others, also with `-NoWorkflows`, because without it no gate has to pass on a pull request.
`-NoWorkflows` skips both templates, and an existing workflow file is never overwritten. The tests in `tools/Add-AiSdlcConsumer.Tests.ps1` cover the
placeholders and the files written.

## Dependencies

`tools/Test-Consumers.ps1` uses test consumers under `test-consumers/`.

`tools/Check-RetiredSkillNames.ps1` and `tools/Update-SyncManifest.ps1` read `config/retired-skill-names.txt`.

`tools/Add-AiSdlcConsumer.ps1` and `tools/Test-Consumers.ps1` read `config/defaults.json`.

`tools/Get-RoutingEvalChanges.ps1` reads `config/skill-routing-prompts.txt` and the `SKILL.md` files of the packages through git.

## Related

- [How AI.SDLC is built](overview.md) - the packages, the workflow and the test consumers.
- [core](packages/core.md) - the package whose setup `Add-AiSdlcConsumer.ps1` installs.
- [Index](index.md) - every page of this layer.
