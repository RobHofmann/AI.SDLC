#Requires -Version 7
<#
.SYNOPSIS
    The clean sample repository, the known faults and the overlap rule that GateOverlap.Tests.ps1 needs.

.DESCRIPTION
    Two gates that keep the same rule give two messages for one fault. GateOverlap.Tests.ps1 shows that
    one fault fails one gate: it seeds one known fault per shared gate into a clean sample repository,
    and runs every shared gate on it.

    New-OverlapBaseline makes the clean sample repository. It installs the core package from the
    installed copy of the source root, writes the shared parts of AGENTS.md, the allow rules and the
    doc indexes with the gate scripts themselves, and holds docs, C# and PowerShell files that the
    gates read. Its one commit is also origin/main, so a gate that reads the change sees only the
    commit of a fault. Every shared gate exits 0 or 3 on it, or 2 when this machine lacks the tool
    that the fault of the gate names in Requires.

    Get-OverlapFault lists one fault per shared gate. A fault names the gate it is for by its key (see
    Get-ContractGateKey), the files it writes, and the pull request variables or the gate arguments
    it changes. Get-OverlapAllowedPair lists the pairs of gates that share a fault on purpose, each with
    its reason, and Test-OverlapAllowedPair checks that list. Get-OverlapFinding holds the rule itself:
    which other gates the fault made fail (Test-OverlapFailure), and which of those no allowed pair
    explains.

    Copy-OverlapFixture copies the baseline and commits the fault on top of it. Invoke-OverlapGate
    runs one gate on a fixture, with the pull request context of the baseline and the fake gh.

.EXAMPLE
    Import-Module ./GateOverlapTestHarness.psm1
    $base = New-OverlapBaseline -Path (Join-Path $env:TEMP 'overlap-base') -SourceRoot (Find-ContractSourceRoot -From .)
#>

Import-Module (Join-Path $PSScriptRoot 'GateContractTestHarness.psm1')

$script:EmDash = [string][char]0x2014
$script:PrivateTerm = 'zebracorn'
$script:BuildScriptHead = "<#`n.SYNOPSIS`n    Builds the tool.`n.EXAMPLE`n    ./Invoke-Build.ps1`n#>`n"
# The made-up keys are joined at run time, so the secret scan of this repository does not see a key here.
$script:MadeUpId = -join @('AK', 'IAZ7', 'QX3M', 'PLE4', 'KEY2', 'RT')
$script:MadeUpValue = -join @('q8Jx2', 'Lm9Vt', '4Rk7P', 'w1Zs6', 'Hn3Bc', '5Df0G', 'y8Ue2', 'Ai4Ko')

function Write-OverlapFile {
    <#
    .SYNOPSIS
        Writes a UTF-8 file with LF line endings, and makes its folder.
    .PARAMETER Root
        The repository root.
    .PARAMETER Path
        The path of the file inside the repository.
    .PARAMETER Text
        The content.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text
    )

    $full = Join-Path $Root $Path
    New-Item -ItemType Directory -Path (Split-Path -Parent $full) -Force | Out-Null
    $content = $Text.Replace("`r`n", "`n")
    # A file that ends without a newline would glue the next added line to its last line.
    if ($content -and -not $content.EndsWith("`n")) { $content += "`n" }
    [IO.File]::WriteAllText($full, $content, [Text.UTF8Encoding]::new($false))
}

function Add-OverlapLine {
    <#
    .SYNOPSIS
        Adds text to the end of a file in the repository.
    .PARAMETER Root
        The repository root.
    .PARAMETER Path
        The path of the file inside the repository.
    .PARAMETER Text
        The text to add.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Text
    )

    $full = Join-Path $Root $Path
    $old = [IO.File]::ReadAllText($full)
    [IO.File]::WriteAllText($full, $old + $Text.Replace("`r`n", "`n"), [Text.UTF8Encoding]::new($false))
}

function New-OverlapCoverageReport {
    <#
    .SYNOPSIS
        Returns an OpenCover report with 100 lines, of which the given number ran.
    .PARAMETER Visited
        The number of lines that ran, which is also the coverage in percent.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][int]$Visited)

    return @"
<?xml version="1.0" encoding="utf-8"?>
<CoverageSession>
  <Summary numSequencePoints="100" visitedSequencePoints="$Visited" />
  <Modules>
    <Module>
      <ModuleName>Fixture.Api</ModuleName>
      <Summary numSequencePoints="100" visitedSequencePoints="$Visited" />
    </Module>
  </Modules>
</CoverageSession>
"@
}

function Set-OverlapConfigText {
    <#
    .SYNOPSIS
        Replaces one piece of text in the aisdlc.json of a fixture.
    .PARAMETER Root
        The repository root.
    .PARAMETER Find
        The text to replace. It must be in the file.
    .PARAMETER Replace
        The new text.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$Find,
        [Parameter(Mandatory)][string]$Replace
    )

    $file = Join-Path $Root 'aisdlc.json'
    $text = [IO.File]::ReadAllText($file)
    if (-not $text.Contains($Find)) { throw "aisdlc.json of the fixture holds no '$Find'." }
    [IO.File]::WriteAllText($file, $text.Replace($Find, $Replace), [Text.UTF8Encoding]::new($false))
}

function Invoke-OverlapGit {
    param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string[]]$Arguments)

    $output = & git -C $Root @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed in ${Root}: $output" }
}

function New-OverlapBaseline {
    <#
    .SYNOPSIS
        Makes the clean sample repository that every shared gate passes on.
    .PARAMETER Path
        The folder to make.
    .PARAMETER SourceRoot
        The AI.SDLC source root, whose installed .claude copy holds the files of the core package.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$SourceRoot
    )

    New-EmptyContractFixture -Path $Path | Out-Null

    # The core is installed the way APM would leave it: each file the manifest lists, unchanged, and
    # each hook of the manifest in .claude/settings.json. Check-SyncManifest.ps1 then has a real install to hold.
    $manifest = Get-Content -LiteralPath (Join-Path $SourceRoot '.claude' 'skills' 'ai-sdlc-gates' 'sync-manifest.json') -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
    foreach ($file in $manifest.packages.core.files.Keys) {
        $target = Join-Path $Path $file
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $SourceRoot $file) -Destination $target
    }
    $hooks = [ordered]@{}
    foreach ($hook in $manifest.packages.core.hooks) {
        if (-not $hooks.Contains($hook.event)) { $hooks[$hook.event] = [System.Collections.Generic.List[object]]::new() }
        $command = [ordered]@{ type = 'command'; command = $hook.command }
        if ($hook.if) { $command['if'] = $hook.if }
        $hooks[$hook.event].Add([ordered]@{ matcher = $hook.matcher; hooks = @($command) })
    }
    Write-OverlapFile -Root $Path -Path '.claude/settings.json' -Text (([ordered]@{ hooks = $hooks } | ConvertTo-Json -Depth 10) + "`n")

    Write-OverlapFile -Root $Path -Path 'apm.yml' -Text @'
name: fixture
version: "0.0.0"
targets:
  - claude
dependencies:
  apm:
    - contoso/AI.SDLC/core#v1.0.0
'@
    Write-OverlapFile -Root $Path -Path 'aisdlc.json' -Text @'
{
  "repository": "Fixture",
  "visibility": "public",
  "paths": {
    "docsRoots": [ "docs", "docs-functional" ],
    "technicalDocs": "docs",
    "functionalDocs": "docs-functional",
    "agentsFile": "AGENTS.md",
    "readingLevelRoots": [ "docs", "docs-functional" ],
    "sectionRefRoots": [ "docs", "docs-functional" ],
    "adrFolder": "decisions",
    "sourceRoot": "src",
    "testRoot": "tests",
    "sourceRoots": [ "src" ],
    "sourceExtensions": [ ".ps1" ],
    "coverageBaseline": "coverage-baseline.json",
    "sourceDocMap": [ { "source": "src/Fixture.", "docs": [ "docs/projects/" ] } ]
  },
  "docs": { "lastCheckedMaxAgeDays": 90 },
  "pullRequest": { "sizeLimit": 400 },
  "tracker": { "repository": "contoso/fixture", "refinedLabel": "refined", "sizeLabelPrefix": "size:", "labels": [] },
  "github": { "repository": "contoso/fixture", "trunk": "main" }
}
'@
    Write-OverlapFile -Root $Path -Path 'AGENTS.md' -Text @'
# AGENTS.md - Fixture

The instructions for this test repository.

## About this repository

A small repository that the gates read.
'@
    Write-OverlapFile -Root $Path -Path 'docs/overview.md' -Text @'
# Overview

This test repository holds one tool folder. The [setup page](setup.md) says how to start.

## Related

- [Setup](setup.md) - how to start.
'@
    Write-OverlapFile -Root $Path -Path 'docs/setup.md' -Text @'
# Setup

Run the tool from the [overview](overview.md). The [API page](projects/api.md) and the [web page](projects/web.md) say what each part does.

## Related

- [Overview](overview.md) - what the repository holds.
- [API](projects/api.md) - the order type.
- [Web](projects/web.md) - the home page.
'@
    Write-OverlapFile -Root $Path -Path 'docs/projects/api.md' -Text @'
# API

The order type is in `Order.cs`. The [setup page](../setup.md) says how to start.

## Related

- [Setup](../setup.md) - how to start.
'@
    Write-OverlapFile -Root $Path -Path 'docs/projects/web.md' -Text @'
# Web

The home page is in `Home.razor`. The [setup page](../setup.md) says how to start.

## Related

- [Setup](../setup.md) - how to start.
'@
    Write-OverlapFile -Root $Path -Path 'specs/orders.yaml' -Text @'
openapi: 3.0.3
info:
  title: Orders
  version: 1.0.0
paths:
  /api/orders:
    get:
      responses:
        "200":
          description: The orders.
'@
    Write-OverlapFile -Root $Path -Path 'coverage-baseline.json' -Text '{ "lineCoveragePercent": 80 }'
    Write-OverlapFile -Root $Path -Path 'coverage.xml' -Text (New-OverlapCoverageReport -Visited 80)
    Write-OverlapFile -Root $Path -Path 'graphify-out/graph.json' -Text (@{
            nodes = @(
                @{ id = 'order'; label = 'Order'; source_file = 'src/Fixture.Api/Order.cs'; _callable_class = $true }
                @{ id = 'home'; label = 'Home'; source_file = 'src/Fixture.Web/Home.razor'; _callable_class = $true }
                @{ id = 'apidoc'; label = 'api'; source_file = 'docs/projects/api.md'; _callable_class = $true }
                @{ id = 'webdoc'; label = 'web'; source_file = 'docs/projects/web.md'; _callable_class = $true }
            )
            links = @(
                @{ source = 'apidoc'; target = 'order'; relation = 'documents'; source_file = 'docs/projects/api.md' }
                @{ source = 'webdoc'; target = 'home'; relation = 'documents'; source_file = 'docs/projects/web.md' }
            )
        } | ConvertTo-Json -Depth 6)
    Write-OverlapFile -Root $Path -Path 'docs-functional/overview.md' -Text @'
# What this repository gives its users

The [glossary](glossary.md) explains its words.

## Related

- [Glossary](glossary.md) - the words this repository uses.
'@
    Write-OverlapFile -Root $Path -Path 'docs-functional/glossary.md' -Text @'
# Glossary

The words of the [overview](overview.md).

## Related

- [Overview](overview.md) - what the repository gives.
'@
    Write-OverlapFile -Root $Path -Path 'src/Fixture.Api/Order.cs' -Text @'
namespace Fixture.Api;

/// <summary>An order that a customer places.</summary>
public sealed class Order
{
    /// <summary>The number of the order.</summary>
    public int Number { get; init; }
}
'@
    Write-OverlapFile -Root $Path -Path 'src/Fixture.Web/Home.razor' -Text "<h1>Home</h1>`n"
    Write-OverlapFile -Root $Path -Path 'src/tool/Get-Order.ps1' -Text @'
<#
.SYNOPSIS
    Prints an order number.
.PARAMETER Number
    The number of the order.
.EXAMPLE
    ./Get-Order.ps1 -Number 1
#>
param([int]$Number = 1)
Write-Output "Order $Number"
'@

    # The generated parts come from the gate scripts themselves, so the baseline matches what they check.
    $scripts = Join-Path $SourceRoot 'core' '.apm' 'skills' 'ai-sdlc-gates' 'scripts'
    foreach ($writer in 'Sync-AgentsFile.ps1', 'Sync-AllowRules.ps1', 'Build-DocsIndex.ps1') {
        $output = & (Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')) -NoProfile -File (Join-Path $scripts $writer) -RepoRoot $Path 2>&1
        if ($LASTEXITCODE -ne 0) { throw "$writer could not write the baseline: $output" }
    }

    Invoke-OverlapGit -Root $Path -Arguments 'add', '-A'
    Invoke-OverlapGit -Root $Path -Arguments 'commit', '--quiet', '-m', 'Start the fixture for #1'
    Invoke-OverlapGit -Root $Path -Arguments 'update-ref', 'refs/remotes/origin/main', 'HEAD'
    return $Path
}

function Get-OverlapEnvironment {
    <#
    .SYNOPSIS
        The pull request context and the private term list of a clean pull request on the baseline.
    #>
    [CmdletBinding()]
    param()

    return @{
        PR_ID                = '7'
        PR_TITLE             = 'Add the order tool for #1'
        PR_SOURCE_BRANCH     = '1-order-tool'
        PR_TARGET_BRANCH     = 'main'
        PR_DESCRIPTION       = 'This change adds a small tool that prints an order number, so a user can check an order. Fixes #1'
        AISDLC_PRIVATE_TERMS = $script:PrivateTerm
    }
}

function New-OverlapFakeGh {
    <#
    .SYNOPSIS
        Writes a script that answers the gh calls of the check-pr-contract gates without the network.
    .DESCRIPTION
        Issue 1 is open and refined; any other issue is open without the refined label. Each issue has one
        criterion, AC-1. The pull request closes the issue its source branch names. Its description puts
        that criterion in the "For you" list, unless the variable PR_FAKE_GH_BODY gives another description.
    .PARAMETER Path
        The script file to write.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
    Set-Content -LiteralPath $Path -Encoding utf8 -Value @'
$number = [string]$env:PR_SOURCE_BRANCH -replace '^(\d+).*$', '$1'
if ($args -contains 'pr') {
    $body = if ($env:PR_FAKE_GH_BODY) { $env:PR_FAKE_GH_BODY } else { "Fixes #$number`n`n## For you`n`n- #$number AC-1: run the tool. Expect: the order number." }
    @{ title = $env:PR_TITLE; body = $body; headRefName = $env:PR_SOURCE_BRANCH; url = 'https://github.com/contoso/fixture/pull/7'
        closingIssuesReferences = @(@{ url = "https://github.com/contoso/fixture/issues/$number" }) } | ConvertTo-Json -Depth 4 -Compress
    exit 0
}
if ($args -contains 'issue') {
    $labels = if ($args -contains '1') { '[{"name":"refined"},{"name":"size:3"}]' } else { '[{"name":"size:3"}]' }
    $issue = @($args | Where-Object { $_ -match '^\d+$' })[0]
    '{"number":' + $issue + ',"state":"OPEN","body":"## Acceptance Criteria\n\n* AC-1: The tool prints the order number.","labels":' + $labels + ',"url":"https://github.com/contoso/fixture/issues/' + $issue + '"}'
    exit 0
}
exit 1
'@
    return $Path
}

function Get-OverlapFault {
    <#
    .SYNOPSIS
        Lists one known fault for each shared gate.
    .DESCRIPTION
        Each fault is a hashtable:
        - Id: a short name.
        - Gate: the key of the gate it is for (Get-ContractGateKey).
        - Seed: a script block that takes the fixture root and writes the fault.
        - Environment: pull request variables that the fault changes. Optional.
        - Requires: a tool the gate needs to see the fault, as a command or module name. Optional.
        A fault touches as little as it can, and stays out of the folders that other gates read, so a
        second failing gate shows a real overlap and not a careless seed.
    #>
    [CmdletBinding()]
    param()

    return @(
        @{ Id = 'secret-in-a-file'; Gate = 'Test-GitleaksBaseline.ps1'; Requires = 'gitleaks'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'config/service.txt' -Text "aws_access_key_id = $($script:MadeUpId)`naws_secret_access_key = $($script:MadeUpValue)`n" } }
        @{ Id = 'line-number-in-a-doc'; Gate = 'Check-DocLineCitations.ps1'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/setup.md' -Text "`nThe start is in Get-Order.ps1 line 10.`n" } }
        @{ Id = 'graph-page-links-a-missing-code-file'; Gate = 'Check-ArtifactGraph.ps1 -Strict'
            Seed = { param($r)
                $file = Join-Path $r 'docs/setup.md'
                [IO.File]::WriteAllText($file, "---`nstory: `"#1`"`nphase: create`nrelates:`n  code: src/Fixture.Api/Gone.cs`n---`n" + [IO.File]::ReadAllText($file), [Text.UTF8Encoding]::new($false)) } }
        @{ Id = 'broken-relative-link'; Gate = 'Check-DocsWiki.ps1 -Strict'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/setup.md' -Text "- [Install](install.md) - how to install the tool.`n" } }
        @{ Id = 'hand-edited-doc-index'; Gate = 'Build-DocsIndex.ps1 -Check'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/index.md' -Text "`nA line that the index script does not write.`n" } }
        @{ Id = 'em-dash-in-a-doc'; Gate = 'Check-DocEmDashes.ps1'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/setup.md' -Text "`nStart the tool $($script:EmDash) it prints the order.`n" } }
        @{ Id = 'long-agents-file'; Gate = 'Check-AgentsFileSize.ps1'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'AGENTS.md' -Text ("`n## Rules`n`n" + (@(1..200 | ForEach-Object { "- Keep rule $_." }) -join "`n") + "`n") } }
        @{ Id = 'edited-installed-file'; Gate = 'Check-SyncManifest.ps1'
            Seed = { param($r) Add-OverlapLine -Root $r -Path '.claude/skills/ai-sdlc-handbook/references/pattern.md' -Text "`nA line that the package does not ship.`n" } }
        @{ Id = 'local-package-git-does-not-track'; Gate = 'Check-LocalPackages.ps1'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'apm.yml' -Text "    - ./packages/house-rules`n" } }
        @{ Id = 'hand-edited-shared-part'; Gate = 'Sync-AgentsFile.ps1 -Check'
            Seed = { param($r)
                $file = Join-Path $r 'AGENTS.md'
                $text = [IO.File]::ReadAllText($file) -replace '(<!-- ai-sdlc:core:start[^\n]*\n)', "`$1A line written by hand inside the shared part.`n"
                [IO.File]::WriteAllText($file, $text, [Text.UTF8Encoding]::new($false)) } }
        @{ Id = 'long-sentence-in-a-doc'; Gate = 'Check-DocReadingLevel.ps1'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs-functional/glossary.md' -Text "`nThe tool reads the order and the name and the date and the price and the shop and the town and the street and the box and the note and prints them all.`n" } }
        @{ Id = 'skill-without-its-sections'; Gate = 'Check-SkillHygiene.ps1 -Strict'
            Seed = { param($r) Write-OverlapFile -Root $r -Path '.claude/skills/order-help/SKILL.md' -Text "---`nname: order-help`ndescription: Helps with orders.`n---`n`n# Order help`n`nRead the order.`n" } }
        @{ Id = 'agent-without-a-tool-list'; Gate = 'Check-AgentHygiene.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path '.claude/agents/order-reader.md' -Text "---`nname: order-reader`ndescription: Reads orders.`n---`n`nRead the order.`n" } }
        @{ Id = 'contributor-named-in-a-doc'; Gate = 'Check-DocPersonNames.ps1'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/setup.md' -Text "`nFixture Author wrote the tool.`n" } }
        @{ Id = 'empty-table-row'; Gate = 'Check-DocRowContent.ps1 -FailOnFinding'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/setup.md' -Text "`n| Step | What it does |`n| --- | --- |`n| Start | It prints the order. |`n|  |  |`n" } }
        @{ Id = 'source-change-without-test'; Gate = 'Check-ChangeCompleteness.ps1 -Strict'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'src/tool/Get-Order.ps1' -Text "Write-Output -InputObject 'Done'`n" } }
        @{ Id = 'empty-pull-request-description'; Gate = 'Check-PrHygiene.ps1'
            Environment = @{ PR_DESCRIPTION = '' }
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'notes/plan.txt' -Text "Print the order.`n" } }
        @{ Id = 'private-term-in-a-file'; Gate = 'Check-PrivateTerms.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'notes/plan.txt' -Text "Ship it to $($script:PrivateTerm) first.`n" } }
        @{ Id = 'anchor-to-a-missing-heading'; Gate = 'Check-DocSectionRefs.ps1'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/setup.md' -Text "`nThe [install steps](overview.md#install) come first.`n" } }
        @{ Id = 'unit-without-a-page'; Gate = 'Check-DocCoverage.ps1'
            Seed = { param($r)
                Set-OverlapConfigText -Root $r -Find '"lastCheckedMaxAgeDays": 90' -Replace '"lastCheckedMaxAgeDays": 90, "units": [ { "glob": "src/tool", "kind": "tool folder" } ]' } }
        @{ Id = 'page-last-checked-long-ago'; Gate = 'Check-DocLastChecked.ps1'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/setup.md' -Text "`nLast checked: 2020-01-06`n" } }
        @{ Id = 'csharp-todo-without-issue'; Gate = 'Check-CommentHygiene.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'src/Fixture.Api/Order.cs' -Text "namespace Fixture.Api;`n`n/// <summary>An order that a customer places.</summary>`npublic sealed class Order`n{`n    // TODO keep the date too`n    /// <summary>The number of the order.</summary>`n    public int Number { get; init; }`n}`n" } }
        @{ Id = 'powershell-todo-without-issue'; Gate = 'Check-CommentHygiene.ps1 -Language YamlPowerShell'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'build/Invoke-Build.ps1' -Text "$($script:BuildScriptHead)# TODO add the test step`nWrite-Output 'Build'`n" } }
        @{ Id = 'native-call-without-exit-check'; Gate = 'Check-NativeExitCode.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'build/Invoke-Build.ps1' -Text "$($script:BuildScriptHead)git status --short`nWrite-Output 'Build'`n" } }
        @{ Id = 'powershell-alias'; Gate = 'Check-ScriptAnalyzer.ps1'; Requires = 'PSScriptAnalyzer'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'build/Invoke-Build.ps1' -Text "$($script:BuildScriptHead)gci -Path . | Out-Null`n" } }
        @{ Id = 'big-pull-request'; Gate = 'Check-PrSize.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'notes/orders.txt' -Text ((@(1..450 | ForEach-Object { "order $_" }) -join "`n") + "`n") } }
        @{ Id = 'missing-allow-rule'; Gate = 'Sync-AllowRules.ps1 -Check'
            Seed = { param($r)
                $file = Join-Path $r '.claude/settings.json'
                $kept = @([IO.File]::ReadAllLines($file) | Where-Object { $_ -notmatch '^\s*"Bash\(git status \*\)",?\s*$' })
                [IO.File]::WriteAllText($file, ($kept -join "`n") + "`n", [Text.UTF8Encoding]::new($false)) } }
        @{ Id = 'bicep-module-on-latest'; Gate = 'Check-BicepConventions.ps1 -Rule ModuleTag'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'infra/main.bicep' -Text "module store 'br/public:avm/res/storage/storage-account:latest' = {`n  name: 'store'`n}`n" } }
        @{ Id = 'bicep-role-id-written-inline'; Gate = 'Check-BicepConventions.ps1 -Rule RoleId'
            Seed = { param($r)
                Write-OverlapFile -Root $r -Path 'infra/roles.bicep' -Text "@export()`nvar reader = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'`n"
                Write-OverlapFile -Root $r -Path 'infra/main.bicep' -Text "var roleId = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'`n"
                Set-OverlapConfigText -Root $r -Find '"pullRequest":' -Replace '"bicep": { "roleLookupFiles": [ "infra/roles.bicep" ] }, "pullRequest":' } }
        @{ Id = 'razor-inline-style-block'; Gate = 'Check-RazorConventions.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'src/Fixture.Web/Home.razor' -Text "<h1>Home</h1>`n`n<style>`n    h1 { color: red; }`n</style>`n" } }
        @{ Id = 'doc-claims-an-unused-project'; Gate = 'Check-DocGraphClaims.ps1 -FailOnFinding'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/projects/api.md' -Text "- [Web](web.md) - uses the order type heavily.`n" } }
        @{ Id = 'public-type-without-doc-comment'; Gate = 'Check-XmlDocs.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'src/Fixture.Api/Customer.cs' -Text "namespace Fixture.Api;`n`npublic sealed class Customer`n{`n}`n" } }
        @{ Id = 'test-without-story-trait'; Gate = 'Check-StoryTraits.ps1 -Strict'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'tests/Fixture.Api.Tests/OrderTests.cs' -Text "namespace Fixture.Api.Tests;`n`n/// <summary>Tests of the order.</summary>`npublic sealed class OrderTests`n{`n    /// <summary>The number is kept.</summary>`n    [Fact]`n    public void Keeps_the_number()`n    {`n        // Arrange`n        var order = new Order { Number = 1 };`n`n        // Act`n        var number = order.Number;`n`n        // Assert`n        Assert.Equal(1, number);`n    }`n}`n" } }
        @{ Id = 'test-without-arrange-act-assert'; Gate = 'Check-TestShape.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'tests/Fixture.Api.Tests/OrderTests.cs' -Text "namespace Fixture.Api.Tests;`n`n/// <summary>Tests of the order.</summary>`n[Trait(`"Story`", `"#1`")]`npublic sealed class OrderTests`n{`n    /// <summary>The number is kept.</summary>`n    [Fact]`n    [Trait(`"Story`", `"#1`")]`n    public void Keeps_the_number()`n    {`n        var order = new Order { Number = 1 };`n        Assert.Equal(1, order.Number);`n    }`n}`n" } }
        @{ Id = 'camel-case-wire-name'; Gate = 'Check-ApiPascalCase.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'src/Fixture.Api/Order.cs' -Text "using System.Text.Json.Serialization;`n`nnamespace Fixture.Api;`n`n/// <summary>An order that a customer places.</summary>`npublic sealed class Order`n{`n    /// <summary>The number of the order.</summary>`n    [JsonPropertyName(`"orderNumber`")]`n    public int Number { get; init; }`n}`n" } }
        @{ Id = 'unused-project-reference'; Gate = 'Check-ProjectReferenceUse.ps1'
            Seed = { param($r)
                Write-OverlapFile -Root $r -Path 'src/Fixture.Api/Fixture.Api.csproj' -Text "<Project Sdk=`"Microsoft.NET.Sdk`">`n</Project>`n"
                Write-OverlapFile -Root $r -Path 'src/Fixture.Jobs/Fixture.Jobs.csproj' -Text "<Project Sdk=`"Microsoft.NET.Sdk`">`n  <ItemGroup>`n    <ProjectReference Include=`"..\Fixture.Api\Fixture.Api.csproj`" />`n  </ItemGroup>`n</Project>`n"
                Write-OverlapFile -Root $r -Path 'src/Fixture.Jobs/Job.cs' -Text "namespace Fixture.Jobs;`n`n/// <summary>A job that runs at night.</summary>`npublic sealed class Job`n{`n}`n" } }
        @{ Id = 'reference-to-a-higher-layer'; Gate = 'Check-ProjectLayerOrder.ps1'
            Seed = { param($r)
                Write-OverlapFile -Root $r -Path 'src/Fixture.Api/Fixture.Api.csproj' -Text "<Project Sdk=`"Microsoft.NET.Sdk`">`n</Project>`n"
                Write-OverlapFile -Root $r -Path 'src/Fixture.Domain/Fixture.Domain.csproj' -Text "<Project Sdk=`"Microsoft.NET.Sdk`">`n  <ItemGroup>`n    <ProjectReference Include=`"..\Fixture.Api\Fixture.Api.csproj`" />`n  </ItemGroup>`n</Project>`n"
                Write-OverlapFile -Root $r -Path 'src/Fixture.Domain/Rule.cs' -Text "using Fixture.Api;`n`nnamespace Fixture.Domain;`n`n/// <summary>A rule about an order.</summary>`npublic sealed class Rule`n{`n    /// <summary>The order the rule is about.</summary>`n    public Order? Order { get; init; }`n}`n"
                Set-OverlapConfigText -Root $r -Find '"pullRequest":' -Replace '"dotnet": { "layers": [ { "name": "Domain", "projects": [ "src/Fixture.Domain/*.csproj" ] }, { "name": "Hosts", "projects": [ "src/Fixture.Api/*.csproj" ] } ] }, "pullRequest":' } }
        @{ Id = 'own-http-client'; Gate = 'Check-SharedParts.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'src/Fixture.Api/OrderFeed.cs' -Text "using System.Net.Http;`n`nnamespace Fixture.Api;`n`n/// <summary>Reads the order feed.</summary>`npublic sealed class OrderFeed`n{`n    /// <summary>Starts the read.</summary>`n    public void Read()`n    {`n        var client = new HttpClient();`n        client.Dispose();`n    }`n}`n" } }
        @{ Id = 'endpoint-moved-without-its-spec'; Gate = 'Check-SpecDrift.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'src/Fixture.Api/OrdersEndpoint.cs' -Text "namespace Fixture.Api;`n`n/// <summary>The orders endpoint.</summary>`n[Route(`"api/orders`")]`npublic sealed class OrdersEndpoint`n{`n    /// <summary>Lists the orders.</summary>`n    [HttpGet]`n    public int[] List() => [];`n}`n" } }
        @{ Id = 'doc-names-a-missing-symbol'; Gate = 'Check-DocDrift.ps1 -FailOnDrift'
            Seed = { param($r) Add-OverlapLine -Root $r -Path 'docs/projects/api.md' -Text "`nThe total is in ``GetOrderTotalAsync``.`n" } }
        @{ Id = 'coverage-below-baseline'; Gate = 'Check-Coverage.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'coverage.xml' -Text (New-OverlapCoverageReport -Visited 50) } }
        @{ Id = 'story-not-refined'; Gate = 'Check-PrStoryContract.ps1'
            Environment = @{ PR_SOURCE_BRANCH = '2-order-tool'; PR_TITLE = 'Add the order tool for #2'; PR_DESCRIPTION = 'This change adds a small tool that prints an order number, so a user can check an order. Fixes #2' }
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'notes/plan.txt' -Text "Print the order.`n" } }
        @{ Id = 'criterion-left-out'; Gate = 'Check-CriteriaProof.ps1'
            Environment = @{ PR_FAKE_GH_BODY = 'This change adds a small tool that prints an order number, so a user can check an order. Fixes #1' }
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'notes/plan.txt' -Text "Print the order.`n" } }
        @{ Id = 'decision-with-an-empty-story'; Gate = 'Check-StoryBackEdges.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path 'decisions/0001-keep-orders.md' -Text "---`nstory: #1`n---`n# Keep orders`n`nWe keep each order for a year.`n" } }
        @{ Id = 'bearer-token-in-an-mcp-file'; Gate = 'Check-McpToken.ps1'
            Seed = { param($r) Write-OverlapFile -Root $r -Path '.mcp.json' -Text "{`n  `"mcpServers`": {`n    `"orders`": {`n      `"type`": `"http`",`n      `"url`": `"https://orders.example.invalid/mcp`",`n      `"headers`": { `"Authorization`": `"Bearer $($script:MadeUpValue)`" }`n    }`n  }`n}`n" } }
    )
}

function Select-OverlapShardFault {
    <#
    .SYNOPSIS
        Returns the faults of one share, so the matrix can run in parts on several machines.
    .DESCRIPTION
        tools/Invoke-PesterParallel.ps1 -SplitFile runs GateOverlap.Tests.ps1 in every share of a run and
        sets AISDLC_TEST_SHARD to <shard>/<shards>. Share k takes the faults at the places k, k + n,
        k + 2n of the list, so the shares together take each fault once. With no share it returns
        every fault. A value in another form throws, so a typing error cannot skip faults.
    .PARAMETER Faults
        The faults (Get-OverlapFault).
    .PARAMETER Shard
        The value of AISDLC_TEST_SHARD, such as 2/4, or empty for every fault.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Faults,
        [AllowEmptyString()][string]$Shard = ''
    )

    if (-not $Shard.Trim()) { return $Faults }
    if ($Shard.Trim() -notmatch '^(\d+)/(\d+)$' -or [int]$Matches[1] -lt 1 -or [int]$Matches[1] -gt [int]$Matches[2]) {
        throw "AISDLC_TEST_SHARD is '$Shard', but it must be <shard>/<shards>, such as 2/4, with the shard from 1 to the number of shards."
    }
    $index = [int]$Matches[1]
    $count = [int]$Matches[2]
    return @(for ($i = $index - 1; $i -lt $Faults.Count; $i += $count) { $Faults[$i] })
}

function Get-OverlapAllowedPair {
    <#
    .SYNOPSIS
        Lists the pairs of gates that share a fault on purpose, each with its reason.
    .DESCRIPTION
        Each pair is a hashtable with Fault (the fault id), Gate (the key of the other gate that fails on
        it) and Reason (why the two gates keep this on purpose).
    #>
    [CmdletBinding()]
    param()

    return @()
}

function Test-OverlapAllowedPair {
    <#
    .SYNOPSIS
        Returns one line per allowed pair that names an unknown fault or gate, or gives no reason.
    .PARAMETER AllowedPairs
        The allowed pairs (Get-OverlapAllowedPair).
    .PARAMETER FaultIds
        The ids of the known faults.
    .PARAMETER GateKeys
        The keys of the shared gates.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][object[]]$AllowedPairs = @(),
        [Parameter(Mandatory)][string[]]$FaultIds,
        [Parameter(Mandatory)][string[]]$GateKeys
    )

    foreach ($pair in $AllowedPairs) {
        if ($pair.Fault -notin $FaultIds) { "the pair $($pair.Fault) and $($pair.Gate) names no known fault" }
        if ($pair.Gate -notin $GateKeys) { "the pair $($pair.Fault) and $($pair.Gate) names no shared gate" }
        if (-not ([string]$pair.Reason).Trim()) { "the pair $($pair.Fault) and $($pair.Gate) gives no reason" }
    }
}

function Test-OverlapFailure {
    <#
    .SYNOPSIS
        Says whether a gate run gave a message that a fault caused.
    .DESCRIPTION
        Exit 1 is a message, also from an advisory gate, which warns. Exit 0 and 3 are not. Exit 2 is a
        message only when the gate did not exit 2 on the baseline too, because then the fault made it
        unable to check, and a Blocking gate that exits 2 fails the pull request build. A gate that
        exits 2 on the baseline lacks a tool or an input on this machine, so the fault did not cause
        it. Any other code is a crash, which the runner counts as exit 1.
    .PARAMETER Code
        The exit code on the fault.
    .PARAMETER BaselineCode
        The exit code of the same gate on the baseline, or null when it is not known.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$Code,
        [AllowNull()][object]$BaselineCode
    )

    if ($Code -in 0, 3) { return $false }
    if ($Code -eq 2) { return $BaselineCode -ne 2 }
    return $true
}

function Get-OverlapFinding {
    <#
    .SYNOPSIS
        Names the other gates that a fault made fail, and splits them into allowed and not allowed.
    .PARAMETER Fault
        The fault, with Id and Gate.
    .PARAMETER Results
        One object per gate run on the fault, with Key, Code and Output.
    .PARAMETER BaselineResults
        One object per gate run on the baseline, with Key and Code. Test-OverlapFailure reads it.
    .PARAMETER AllowedPairs
        The allowed pairs (Get-OverlapAllowedPair).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Fault,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Results,
        [AllowEmptyCollection()][object[]]$BaselineResults = @(),
        [AllowEmptyCollection()][object[]]$AllowedPairs = @()
    )

    $failed = @($Results | Where-Object {
            $key = $_.Key
            $baseline = $BaselineResults | Where-Object { $_.Key -eq $key } | Select-Object -First 1
            $key -ne $Fault.Gate -and (Test-OverlapFailure -Code $_.Code -BaselineCode $(if ($baseline) { $baseline.Code } else { $null }))
        })
    $others = @($failed | ForEach-Object Key | Sort-Object -Unique)
    $allowed = @($AllowedPairs | Where-Object { $_.Fault -eq $Fault.Id } | ForEach-Object Gate)
    $notAllowed = @($others | Where-Object { $_ -notin $allowed })
    return [pscustomobject]@{
        Allowed    = @($others | Where-Object { $_ -in $allowed })
        NotAllowed = $notAllowed
        Stale      = @($allowed | Where-Object { $_ -notin $others })
        Messages   = @($notAllowed | ForEach-Object {
                $key = $_
                $row = $failed | Where-Object { $_.Key -eq $key } | Select-Object -First 1
                $first = @(([string]$row.Output).Trim() -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -First 2) -join ' / '
                "$key exits $($row.Code): $first"
            })
    }
}

function Copy-OverlapFixture {
    <#
    .SYNOPSIS
        Copies the baseline to a new folder and commits one fault on top of it.
    .PARAMETER Baseline
        The baseline folder.
    .PARAMETER Path
        The new folder.
    .PARAMETER Fault
        The fault to seed.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Baseline,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][hashtable]$Fault
    )

    Copy-Item -LiteralPath $Baseline -Destination $Path -Recurse -Force
    & $Fault.Seed $Path
    Invoke-OverlapGit -Root $Path -Arguments 'add', '-A'
    Invoke-OverlapGit -Root $Path -Arguments 'commit', '--quiet', '-m', "Seed the fault $($Fault.Id) for #1"
    return $Path
}

function Invoke-OverlapGate {
    <#
    .SYNOPSIS
        Runs one gate on a fixture with the pull request context of the baseline, and returns its code.
    .PARAMETER Gate
        A gate from Get-ContractGate.
    .PARAMETER Fixture
        The repository to run the gate in.
    .PARAMETER FakeGh
        The fake gh script that the check-pr-contract gates call.
    .PARAMETER Environment
        Pull request variables that replace those of the baseline.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$Gate,
        [Parameter(Mandatory)][string]$Fixture,
        [Parameter(Mandatory)][string]$FakeGh,
        [hashtable]$Environment = @{}
    )

    $variables = Get-OverlapEnvironment
    foreach ($name in $Environment.Keys) { $variables[$name] = $Environment[$name] }
    $run = $Gate
    if ($Gate.Leaf -in 'Check-PrStoryContract.ps1', 'Check-CriteriaProof.ps1') {
        $arguments = @{} + $Gate.Args
        $arguments['GhCommand'] = $FakeGh
        $run = [pscustomobject]@{ Script = $Gate.Script; Args = $arguments; Requires = $Gate.Requires }
    }
    $result = Invoke-ContractGate -Gate $run -Fixture $Fixture -Environment $variables
    return [pscustomobject]@{ Key = $Gate.Key; Code = $result.Code; Output = "$($result.Output)$($result.Error)" }
}

function Invoke-OverlapMatrix {
    <#
    .SYNOPSIS
        Seeds each fault in its own copy of the baseline, and runs every gate on the baseline and on each copy.
    .DESCRIPTION
        The seeds and the gate runs go to parallel runspaces, because a run is about 44 faults times
        44 gates. Each gate still runs in its own child process, as in a real build.
    .PARAMETER Baseline
        The baseline folder (New-OverlapBaseline).
    .PARAMETER Work
        The folder that gets one copy of the baseline per fault.
    .PARAMETER Gates
        The gates to run (Get-ContractGate).
    .PARAMETER Faults
        The faults to seed (Get-OverlapFault).
    .PARAMETER FakeGh
        The fake gh script (New-OverlapFakeGh).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Baseline,
        [Parameter(Mandatory)][string]$Work,
        [Parameter(Mandatory)][object[]]$Gates,
        [Parameter(Mandatory)][object[]]$Faults,
        [Parameter(Mandatory)][string]$FakeGh
    )

    $module = Join-Path $PSScriptRoot 'GateOverlapTestHarness.psm1'
    $throttle = [Environment]::ProcessorCount
    # A script block cannot cross into another runspace, so each seed goes as text and is bound to this
    # module there, where it still reads the values of the module such as the made-up key.
    $seeds = @($Faults | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Seed = $_.Seed.ToString() } })
    $seeded = @($seeds | ForEach-Object -ThrottleLimit $throttle -Parallel {
            $harness = Import-Module $using:module -PassThru
            $path = Join-Path $using:Work $_.Id
            try {
                $seed = $harness.NewBoundScriptBlock([scriptblock]::Create($_.Seed))
                Copy-OverlapFixture -Baseline $using:Baseline -Path $path -Fault @{ Id = $_.Id; Seed = $seed } | Out-Null
                [pscustomobject]@{ Fault = $_.Id; Path = $path; Error = $null }
            }
            catch { [pscustomobject]@{ Fault = $_.Id; Path = $path; Error = "$_" } }
        })

    $runs = [System.Collections.Generic.List[object]]::new()
    $targets = @([pscustomobject]@{ Fault = ''; Path = $Baseline; Environment = @{} })
    foreach ($row in @($seeded | Where-Object { -not $_.Error })) {
        $fault = $Faults | Where-Object { $_.Id -eq $row.Fault }
        $targets += [pscustomobject]@{ Fault = $row.Fault; Path = $row.Path; Environment = if ($fault.Environment) { $fault.Environment } else { @{} } }
    }
    foreach ($target in $targets) {
        foreach ($gate in $Gates) { $runs.Add([pscustomobject]@{ Fault = $target.Fault; Path = $target.Path; Environment = $target.Environment; Gate = $gate }) }
    }
    $results = @($runs | ForEach-Object -ThrottleLimit $throttle -Parallel {
            Import-Module $using:module
            $result = Invoke-OverlapGate -Gate $_.Gate -Fixture $_.Path -FakeGh $using:FakeGh -Environment $_.Environment
            [pscustomobject]@{ Fault = $_.Fault; Key = $result.Key; Code = $result.Code; Output = $result.Output }
        })
    return [pscustomobject]@{ Seeds = $seeded; Results = $results }
}

Export-ModuleMember -Function New-OverlapBaseline, Get-OverlapEnvironment, New-OverlapFakeGh, Get-OverlapFault, Select-OverlapShardFault, Get-OverlapAllowedPair, Test-OverlapAllowedPair, Test-OverlapFailure, Get-OverlapFinding,Copy-OverlapFixture, Invoke-OverlapGate, Invoke-OverlapMatrix, Write-OverlapFile, Add-OverlapLine
