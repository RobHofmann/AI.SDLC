#Requires -Version 7
<#
.SYNOPSIS
    Gate: a pull request shows each acceptance criterion of its stories as Done with proof, or in the
    "For you" list (clause C09).

.DESCRIPTION
    An agent writes the Done lines of a pull request, so this gate checks them. The handbook page
    orchestration.md, under "Done or For you", holds the format. The gate reads the current pull request
    with gh, because the text of the event is the text at the last push. It finds every story: the issue
    in the branch, in the title, after a closing keyword in the body, and the issues GitHub says it closes.
    It reads the AC-n lines under "Acceptance Criteria" or "Success Criteria" in each issue. Then it reports:

      - a criterion that the pull request shows neither as Done nor in the "For you" list;
      - a Done with no proof: no test as `path` :: `name`, and no agent check with its result;
      - a Done whose named test does not exist, or is always skipped.

    It looks a test up in the files of the repository and runs nothing. For Pester, C#, JavaScript and
    TypeScript it reads the test declaration and its skip marker. In any other language it only checks that
    the name is in the file. A skip under a condition counts as a test that can run. In C#, JavaScript and
    TypeScript so does a skip further down in the body than the first statement, because the lines before
    it can hold a return or a condition.

    Known limits. The line format is strict on purpose, so one format works for every language. A line that
    names two criteria, or puts the key in a link, does not count, and the criterion is reported as left out.
    A test with data rows is named by the text in the code, such as "adds <A>", not by the name of one row, because
    only a run of the test gives the name of a row.
    A criterion with no AC-n next to numbered ones is not seen. A story of another repository is named as
    not checked, because the token of the workflow may not read it. An agent check is not repeated: the
    gate only sees that the line names a check and a result.

    What it does not see: whether a test really proves the criterion, whether the test passed, and a
    criterion that is shown twice.

    Exit codes follow the gate contract: 0 nothing found, 1 a finding, 2 could not check (no gh, no token,
    a pull request or a story that cannot be read, or a story with no numbered criteria), 3 no pull
    request context, or no story of this repository. A finding wins over a story that cannot be read, and
    the output names both.

.PARAMETER RepoRoot
    Repository root that holds the test files. Defaults to the folder that holds aisdlc.json.

.PARAMETER PrNumber
    The pull request number. Defaults to PR_ID, which the pull request action sets.

.PARAMETER GhCommand
    The GitHub CLI command. Defaults to gh.

.PARAMETER GhToken
    The token gh uses in CI. Defaults to the GH_TOKEN environment variable.

.PARAMETER InCi
    True when the gate runs in GitHub Actions, where a missing GH_TOKEN means that gh cannot read.

.EXAMPLE
    pwsh .claude/skills/check-pr-contract/scripts/Check-CriteriaProof.ps1 -PrNumber 42
#>
[CmdletBinding()]
param(
    [string]$RepoRoot,
    [string]$PrNumber = $env:PR_ID,
    [string]$GhCommand = 'gh',
    [string]$GhToken = $env:GH_TOKEN,
    [bool]$InCi = ($env:GITHUB_ACTIONS -eq 'true')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$aiSdlcGates = Join-Path $PSScriptRoot '..' '..' 'ai-sdlc-gates' 'scripts'
if (-not (Test-Path -LiteralPath $aiSdlcGates)) { $aiSdlcGates = Join-Path $PSScriptRoot '..' '..' '..' '..' '..' '..' 'core' '.apm' 'skills' 'ai-sdlc-gates' 'scripts' }
Import-Module (Join-Path $aiSdlcGates 'AiSdlcConfig.psm1') -Force
Import-Module (Join-Path $PSScriptRoot '..' '..' 'move-story' 'scripts' 'StoryMoveGh.psm1') -Force
if (-not $RepoRoot) { $RepoRoot = Find-AiSdlcRepoRoot -StartPath $PSScriptRoot }
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).ProviderPath

$codeSpan = '(?<!`)(?<{0}t>`+)[ ]?(?<{0}>(?:(?!\k<{0}t>).)+?)[ ]?\k<{0}t>(?!`)'
$testPattern = ($codeSpan -f 'path') + '\s*::\s*' + ($codeSpan -f 'name')

function Exit-CouldNotCheck([string]$Message, [string]$Fix) {
    Write-Output "Criteria proof: could not check. $Message"
    Write-Output "FIX: $Fix"
    exit 2
}

function ConvertTo-Printable([string]$Text) {
    $clean = [regex]::Replace($Text, '[\x00-\x1F\x7F-\x9F\u2028\u2029]', '?')
    if ($clean.Length -gt 200) { return $clean.Substring(0, 200) + '...' }
    return $clean
}

function Get-VisibleLine {
    <#
    .SYNOPSIS
        Returns the lines of a Markdown text without its fenced code blocks and HTML comments.
    .DESCRIPTION
        A comment mark inside a code span is text, so the code spans are matched first and stay. With
        -DropCodeSpan they go too, because GitHub reads no closing keyword in one.
    #>
    param([AllowEmptyString()][string]$Text, [switch]$DropCodeSpan)

    $pattern = '(?ms)^ {0,3}(?<fence>(?<char>[`~])\k<char>{2,})[^\n]*(?:\n.*?^ {0,3}\k<fence>\k<char>*[ \t]*\r?$|.*\z)' +
    '|(?<span>(?<!`)(?<ticks>`+)(?!`)(?:(?!\n[ \t\r]*\n).)*?(?<!`)\k<ticks>(?!`))|<!--.*?-->|^ {0,3}<!--.*\z'
    $visible = [regex]::Replace($Text, $pattern, { param($match) if ($match.Groups['span'].Success -and -not $DropCodeSpan) { $match.Value } else { '' } })
    return $visible -split '\r?\n'
}

function Get-StoryCriterion {
    <#
    .SYNOPSIS
        Returns the numbers of the AC-n lines under the criteria heading of an issue body.
    .DESCRIPTION
        A heading is a "#" line, or a plain line that starts with an emoji, as the story template writes it.
        An emoji can arrive garbled, so the heading is matched on its words. A line in bold, or a "###" line
        under such a heading, is a subheading, so the criteria after it still count.
    #>
    param([AllowEmptyString()][string]$Body)

    $inSection = $false
    $level = 0
    $isBold = $false
    $numbers = [System.Collections.Generic.List[int]]::new()
    foreach ($line in (Get-VisibleLine -Text $Body)) {
        $depth = [regex]::Match($line, '^#{1,6}(?=\s)').Length
        if ($line -match '^[^A-Za-z]*(Acceptance|Success) Criteria[^A-Za-z]*$') { $inSection = $true; $level = $depth; $isBold = $line -match '^\s*(\*\*|__)'; continue }
        $isHeading = if ($depth) { $depth -le $(if ($level) { $level } else { 2 }) }
        elseif ($line -match '^(\*\*|__)[^*_]+(\*\*|__):?\s*$') { $isBold }
        else { $line -match '^([^\x00-\x7F\u2022\u00B7]|\?\?+\s)' }
        if ($isHeading) { $inSection = $false; continue }
        if ($inSection -and $line -match '^\s{0,3}(?:[*+\-\u2022]|\d+[.)])\s+(?:\[[ xX]\]\s+)?[*_]{0,2}AC-(?<n>\d{1,6})\b') {
            $number = [int]$Matches['n']
            if (-not $numbers.Contains($number)) { $numbers.Add($number) }
        }
    }
    return $numbers.ToArray()
}

function Get-ShownCriterion {
    <#
    .SYNOPSIS
        Returns the criterion lines of a pull request description: the key, the number, the section and the text.
    #>
    param([AllowEmptyString()][string]$Body)

    $section = ''
    $level = 0
    $current = $null
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($line in (Get-VisibleLine -Text $Body)) {
        if ($line -match '^ {0,3}(?<marks>#{1,6})\s+(?<title>.+?)\s*#*\s*$') {
            $title = $Matches['title']
            $current = $null
            $depth = $Matches['marks'].Length
            # A deeper heading, such as one per story, stays inside the section.
            if ($section -and $depth -gt $level) { continue }
            $level = $depth
            $section = if ($title -match '^For you$') { 'ForYou' } elseif ($title -match '^Acceptance criteria$') { 'Criteria' } else { '' }
            continue
        }
        if (-not $section) { continue }
        # A bullet under a criterion belongs to it, such as one test per bullet.
        if ($current -and $line -notmatch '\bAC-\d' -and $line -match '^ {2,}(?:[*+-]|\d+[.)])\s+(?<more>\S.*)$') {
            $more = $Matches['more']
            $current.Text += $(if ($more -match "^$testPattern") { ', ' } else { ' ' }) + $more
        }
        elseif ($line -match '^ {0,3}(?:[*+-]|\d+[.)])\s') {
            $current = $null
            if ($line -match '^ {0,3}(?:[*+-]|\d+[.)])\s+(?:\[[ xX]\]\s+)?[*_]{0,2}(?:(?<key>(?:[\w.-]+/[\w.-]+)?#\d+)\s+)?AC-(?<n>\d{1,6})\b[*_]{0,2}\s*:?[*_]{0,2}\s*(?<text>.*)$') {
                $current = [pscustomobject]@{ Key = [string]$Matches['key']; Number = [int]$Matches['n']; Section = $section; Text = $Matches['text'] }
                $rows.Add($current)
            }
        }
        elseif (-not $line.Trim()) { $current = $null }
        elseif ($current) { $current.Text += ' ' + $line.Trim() }
    }
    return $rows.ToArray()
}

function Get-MaskedCode {
    <#
    .SYNOPSIS
        Blanks the comments of C#, JavaScript or TypeScript code, and keeps every position. With -MaskString
        it blanks the text inside strings too.
    #>
    param([string]$Text, [switch]$MaskString)

    $pattern = '(?s)(?<comment>//[^\r\n]*|/\*.*?\*/)|(?<string>"""+.*?"""+|@"(?:[^"]|"")*"|"(?:\\.|[^"\\\r\n])*"|''(?:\\.|[^''\\\r\n])*''|`(?:\\.|[^`\\])*`)'
    return [regex]::Replace($Text, $pattern, {
            param($match)
            if ($match.Groups['comment'].Success) { return ' ' * $match.Length }
            if (-not $MaskString -or $match.Length -lt 2) { return $match.Value }
            return $match.Value[0] + (' ' * ($match.Length - 2)) + $match.Value[-1]
        })
}

function Get-GroupEnd {
    <#
    .SYNOPSIS
        Returns the position after the bracket that closes the one at a position, in masked code.
    #>
    param([string]$Code, [int]$Position)

    $pairs = @{ '(' = ')'; '{' = '}' }
    $open = [string]$Code[$Position]
    $close = $pairs[$open]
    $depth = 0
    for ($end = $Position; $end -lt $Code.Length; $end++) {
        if ($Code[$end] -eq $open) { $depth++ } elseif ($Code[$end] -eq $close) { $depth--; if ($depth -eq 0) { return $end + 1 } }
    }
    return $Code.Length
}

function Get-CSharpAttribute {
    <#
    .SYNOPSIS
        Returns the attribute lists that stand right before a position, from masked C# code.
    #>
    param([string]$Code, [int]$Position)

    $end = $Position
    while ($true) {
        while ($end -gt 0 -and [char]::IsWhiteSpace($Code[$end - 1])) { $end-- }
        if ($end -eq 0 -or $Code[$end - 1] -ne ']') { break }
        $depth = 0
        $start = $end - 1
        while ($start -ge 0) {
            if ($Code[$start] -eq ']') { $depth++ } elseif ($Code[$start] -eq '[') { $depth--; if ($depth -eq 0) { break } }
            $start--
        }
        if ($start -lt 0) { break }
        $end = $start
    }
    return $Code.Substring($end, $Position - $end)
}

function Get-PesterTestState {
    param([string]$Path, [string]$Name)

    $tokens = $null
    $errors = $null
    # The parser can load what a using statement names, and a pull request may come from a fork. So no such
    # statement reaches it, also not with a comment or a line break between the two words.
    $usingPattern = '(?is)\busing(?:\s|`|<#.*?#>)+(module|assembly)\b'
    $text = [IO.File]::ReadAllText($Path) -replace $usingPattern, 'using_$1'
    $Name = $Name -replace $usingPattern, 'using_$1'
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errors)
    # The name is the first argument without a parameter, or the value of -Name. A tag is no name.
    $getName = {
        param($command)
        $parameter = ''
        foreach ($element in ($command.CommandElements | Select-Object -Skip 1)) {
            if ($element -is [System.Management.Automation.Language.CommandParameterAst]) {
                $parameter = if ($element.Argument -or $element.ParameterName -in 'Skip', 'Focus') { '' } else { $element.ParameterName }
                if ($element.Argument -and $element.ParameterName -eq 'Name') { return $element.Argument }
                continue
            }
            if (-not $parameter -or $parameter -eq 'Name') { return $element }
            $parameter = ''
        }
    }
    $isBlock = {
        param($node, $names)
        $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -in $names
    }
    # A bare -Skip and -Skip:$true skip a block always. -Skip:$condition does not.
    $isSkipped = {
        param($command)
        foreach ($element in $command.CommandElements) {
            if ($element -is [System.Management.Automation.Language.CommandParameterAst] -and $element.ParameterName.Length -ge 2 -and 'Skip'.StartsWith($element.ParameterName, [StringComparison]::OrdinalIgnoreCase)) {
                if (-not $element.Argument -or $element.Argument.Extent.Text -match '^\(?\$true\)?$') { return $true }
            }
        }
        return $false
    }
    $state = 'Missing'
    foreach ($it in $ast.FindAll({ param($node) & $isBlock $node @('It') }, $true)) {
        $nameArgument = & $getName $it
        if ($nameArgument -isnot [System.Management.Automation.Language.StringConstantExpressionAst] -and $nameArgument -isnot [System.Management.Automation.Language.ExpandableStringExpressionAst]) { continue }
        if ($nameArgument.Value -cne $Name) { continue }
        $skipped = & $isSkipped $it
        $body = $it.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.ScriptBlockExpressionAst] } | Select-Object -Last 1
        if ($body -and $body.ScriptBlock.EndBlock) {
            foreach ($statement in $body.ScriptBlock.EndBlock.Statements) {
                if ($statement.Extent.Text -match '^\s*Set-ItResult\s+-(Sk|Pe|In)') { $skipped = $true }
            }
        }
        for ($parent = $it.Parent; $parent -and -not $skipped; $parent = $parent.Parent) {
            if (& $isBlock $parent @('Describe', 'Context')) { $skipped = & $isSkipped $parent }
        }
        if (-not $skipped) { return 'Found' }
        $state = 'Skipped'
    }
    return $state
}

function Get-CSharpTestState {
    param([string]$Text, [string]$Name)

    $code = Get-MaskedCode -Text $Text -MaskString
    $parts = $Name -replace '\(.*$', '' -split '\.'
    if ($parts[-1] -notmatch '^\w+$') { return 'Missing' }
    $arguments = '\((?<arguments>(?:[^()]|\([^()]*\))*)\)'
    $skip = '\bSkip\s*='
    # A test is always skipped by [Ignore], by Skip on the test attribute, or by Skip on every data row.
    $alwaysSkipped = {
        param($attributes)
        if ($attributes -cmatch '[\[,]\s*(?:\w+\.)*Ignore(Attribute)?\s*[\](,]') { return $true }
        foreach ($test in [regex]::Matches($attributes, "\b\w*(?:Fact|Theory)(?:Attribute)?\s*$arguments")) {
            $text = $test.Groups['arguments'].Value
            if ($text -cmatch $skip -and $text -cnotmatch '\bSkip(When|Unless)\s*=') { return $true }
        }
        $rows = @([regex]::Matches($attributes, "\b\w*Data(?:Attribute)?\s*$arguments"))
        return $rows.Count -gt 0 -and @($rows | Where-Object { $_.Groups['arguments'].Value -cnotmatch $skip }).Count -eq 0
    }
    $state = 'Missing'
    foreach ($method in [regex]::Matches($code, "(?<![\w.])(?:(?:public|internal|private|protected|static|async|virtual|override|sealed|new|partial)\s+)+[\w.<>\[\]?, ]+?\s+$($parts[-1])\s*(?:<[^>()]*>)?\s*\(")) {
        $attributes = Get-CSharpAttribute -Code $code -Position $method.Index
        if ($attributes -cnotmatch '[\[,]\s*(?:\w+\.)*\w*(?:Fact|Theory|Test|TestMethod|TestCase|TestCaseSource)(?:Attribute)?\s*[\](,]') { continue }
        $skipped = (& $alwaysSkipped $attributes) -or
        [regex]::new('\G[^;{]*\{\s*(?:\w+\.)*Assert\.(?:Skip|Ignore|Inconclusive)\s*\(').IsMatch($code, $method.Index)
        $owners = @()
        foreach ($class in [regex]::Matches($code.Substring(0, $method.Index), '(?:(?:public|internal|private|protected|static|sealed|abstract|partial|file)\s+)*\b(?:class|record)\s+(?<class>\w+)')) {
            $brace = $code.IndexOf('{', $class.Index)
            if ($brace -lt 0 -or $brace -gt $method.Index -or (Get-GroupEnd -Code $code -Position $brace) -lt $method.Index) { continue }
            $owners += $class.Groups['class'].Value
            if (-not $skipped) { $skipped = & $alwaysSkipped (Get-CSharpAttribute -Code $code -Position $class.Index) }
        }
        if ($parts.Count -gt 1 -and $parts[-2] -cnotin $owners) { continue }
        if (-not $skipped) { return 'Found' }
        $state = 'Skipped'
    }
    return $state
}

function Get-ScriptTestState {
    param([string]$Text, [string]$Name)

    $code = Get-MaskedCode -Text $Text
    $blank = Get-MaskedCode -Text $Text -MaskString
    # Returns where the arguments with the name start. A table comes first in it.each(table)('name') and
    # in it.each`table`('name'), and so does the condition in it.skipIf(condition)('name').
    $getNamePosition = {
        param([int]$position)
        $table = [regex]::new('\G`[^`]*`\s*').Match($blank, $position)
        if ($table.Success) { $position = $table.Index + $table.Length }
        if ($position -ge $blank.Length -or $blank[$position] -ne '(') { return -1 }
        $next = [regex]::new('\G\s*\(').Match($blank, (Get-GroupEnd -Code $blank -Position $position))
        if ($next.Success) { return $next.Index + $next.Length - 1 }
        return $position
    }
    # The ranges of the groups that are always skipped, such as describe.skip(...) and xdescribe(...).
    $ranges = @(foreach ($group in [regex]::Matches($blank, '(?<![\w.$])(?:xdescribe|xcontext|(?:test\.)?(?:describe|context|suite)(?:\.\w+)*?\.(?:skip|fixme)(?:\.\w+)*)\s*(?:<(?:[^<>]|<[^<>]*>)*>\s*)?(?=[(`])')) {
            $start = & $getNamePosition ($group.Index + $group.Length)
            if ($start -ge 0) { [pscustomobject]@{ Start = $start; End = Get-GroupEnd -Code $blank -Position $start } }
        })
    $literal = [regex]::new('\G\(\s*(?<q>[''"`])(?<name>(?:\\.|(?!\k<q>).)*)\k<q>(?<skip>\s*,\s*\{[^{}]*\bskip\s*:\s*true\b)?', 'Singleline')
    $state = 'Missing'
    foreach ($test in [regex]::Matches($blank, '(?<![\w.$])(?<call>x?(?:it|test)(?:\.\w+)*)\s*(?:<(?:[^<>]|<[^<>]*>)*>\s*)?(?=[(`])')) {
        $call = $test.Groups['call'].Value
        if ($call -cmatch '\.(describe|step|use|before\w*|after\w*)\b') { continue }
        $start = & $getNamePosition ($test.Index + $test.Length)
        if ($start -lt 0) { continue }
        $argument = $literal.Match($code, $start)
        if (-not $argument.Success -or ($argument.Groups['name'].Value -replace '\\([''"`\\])', '$1') -cne $Name) { continue }
        $inSkippedGroup = @($ranges | Where-Object { $start -gt $_.Start -and $start -lt $_.End }).Count -gt 0
        # A body that starts with a skip without a condition, such as { this.skip(); }. The search ends with
        # this test, and at its first body, so a skip in a later test does not count.
        $nameEnd = $argument.Index + $argument.Length
        $rest = $blank.Substring($nameEnd, [Math]::Max(0, (Get-GroupEnd -Code $blank -Position $start) - $nameEnd))
        $startsWithSkip = $rest -cmatch '(?s)^(?:(?!(?:=>|\))\s*\{).)*(?:=>|\))\s*\{\s*(?:this|test|it|t|ctx|context)\.(?:skip|fixme)\(\s*[)''"`]'
        if (-not $inSkippedGroup -and -not $startsWithSkip -and -not $argument.Groups['skip'].Success -and $call -cnotmatch '^x|\.(skip|todo|fixme)\b') { return 'Found' }
        $state = 'Skipped'
    }
    return $state
}

function Get-TestProblem {
    <#
    .SYNOPSIS
        Returns what is wrong with a named test, or nothing when it exists and can run.
    #>
    param([string]$Path, [string]$Name)

    $full = [IO.Path]::GetFullPath((Join-Path $RepoRoot $Path))
    $inside = [IO.Path]::GetRelativePath($RepoRoot, $full).Replace('\', '/')
    if ([IO.Path]::IsPathRooted($Path) -or $inside -match '^\.\.(/|$)' -or [IO.Path]::IsPathRooted($inside)) { return 'names a path outside the repository' }
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { return 'names a test file that does not exist' }
    # A link can point outside the repository, so its target is never read.
    $current = $RepoRoot
    foreach ($part in $inside.Split('/')) {
        $current = Join-Path -Path $current -ChildPath $part
        if ((Get-Item -LiteralPath $current -Force).LinkType -in 'SymbolicLink', 'Junction') { return 'names a path that goes through a link' }
    }
    $extension = [IO.Path]::GetExtension($full).ToLowerInvariant()
    if ($extension -in '.md', '.txt', '.json', '.yml', '.yaml', '.xml', '.html') { return 'names a file that holds no tests' }

    $state = switch -Regex ($extension) {
        '^\.ps1$' { Get-PesterTestState -Path $full -Name $Name; break }
        '^\.cs$' { Get-CSharpTestState -Text ([IO.File]::ReadAllText($full)) -Name $Name; break }
        '^\.[cm]?[jt]sx?$' { Get-ScriptTestState -Text ([IO.File]::ReadAllText($full)) -Name $Name; break }
        default { if ([IO.File]::ReadAllText($full).Contains($Name, [StringComparison]::Ordinal)) { 'Found' } else { 'Missing' } }
    }
    if ($state -eq 'Missing') { return 'names a test that does not exist' }
    if ($state -eq 'Skipped') { return 'names a test that is always skipped' }
}

function Get-DoneProblem {
    <#
    .SYNOPSIS
        Returns the problems with the proof of one Done line.
    #>
    param([string]$Text)

    $proof = $Text -replace '^[*_]{0,2}Done[*_]{0,2}\s*[.:,-]?[*_]{0,2}\s*', ''
    $tests = @()
    if ($proof -match '^Tests?:') { $tests = @([regex]::Matches($proof, $testPattern)) }
    if ($tests.Count -eq 0) {
        if ($proof -match '^Agent check:\s*[^\s.].*?\bResult:\s*[^\s.]') { return }
        return 'is Done with no proof'
    }
    foreach ($test in $tests) {
        $path = $test.Groups['path'].Value
        $name = $test.Groups['name'].Value
        $problem = Get-TestProblem -Path $path -Name $name
        if ($problem) { "is Done, but it $problem`: $(ConvertTo-Printable $path) :: $(ConvertTo-Printable $name)" }
    }
    foreach ($loose in [regex]::Matches([regex]::Replace($proof, $testPattern, ''), ',\s*' + ($codeSpan -f 'name'))) {
        "is Done, but it names a test without its file: $(ConvertTo-Printable $loose.Groups['name'].Value)"
    }
}

if (-not $PrNumber) {
    Write-Output 'Criteria proof: not applicable, there is no pull request context (PR_ID is empty).'
    exit 3
}
$ghFix = 'Install gh and set GH_TOKEN with read access to the pull request and the issues, then run the gate again.'
if (-not (Get-Command -Name $GhCommand -ErrorAction SilentlyContinue)) { Exit-CouldNotCheck "The GitHub CLI ($GhCommand) is not installed." $ghFix }
if ($InCi -and -not $GhToken) { Exit-CouldNotCheck 'GH_TOKEN is not set in the workflow, so gh has no credentials.' $ghFix }

$gh = {
    param($Arguments)
    $output = @(& $GhCommand @Arguments 2>&1)
    $code = $LASTEXITCODE
    $text = ($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }) -join "`n"
    if ($code -ne 0) { throw (ConvertTo-Printable "$($output -join ' ')") }
    return $text
}

$config = Get-AiSdlcConfig -RepoRoot $RepoRoot
$codeRepository = if ($config.github -and $config.github['repository']) { [string]$config.github['repository'] } else { '' }
$repository = (Get-StoryMoveSettings -RepoRoot $RepoRoot).Repository
$prArguments = @('pr', 'view', $PrNumber) + $(if ($codeRepository) { @('-R', $codeRepository) } else { @() })
try {
    $pr = Invoke-GitHubCli -Arguments ($prArguments + @('--json', 'title,body,headRefName,url,closingIssuesReferences')) -Invoker $gh | ConvertFrom-Json
    $shown = @(Get-ShownCriterion -Body ([string]$pr.body))
    if (-not $repository) { $repository = [regex]::Match([string]$pr.url, 'github\.com/(?<repo>[^/]+/[^/]+)/pull/').Groups['repo'].Value }
    $pr.body = (Get-VisibleLine -Text ([string]$pr.body) -DropCodeSpan) -join "`n"
    $keys = [System.Collections.Generic.List[string]]::new()
    foreach ($key in @(Get-StoryKeyList -Pr $pr -Repository $repository)) { $keys.Add($key) }
    foreach ($reference in @($pr.closingIssuesReferences)) {
        $url = [regex]::Match([string]$reference.url, 'github\.com/(?<repo>[^/]+/[^/]+)/issues/(?<n>\d+)')
        if (-not $url.Success) { continue }
        $key = if ($url.Groups['repo'].Value -ieq $repository) { "#$($url.Groups['n'].Value)" } else { "$($url.Groups['repo'].Value)#$($url.Groups['n'].Value)" }
        if (-not $keys.Contains($key)) { $keys.Add($key) }
    }
}
catch { Exit-CouldNotCheck "Pull request $PrNumber could not be read: $(ConvertTo-Printable $_.Exception.Message)" $ghFix }

$stories = @($keys | Where-Object { $_.StartsWith('#') })
$foreign = @($keys | Where-Object { -not $_.StartsWith('#') })
if ($stories.Count -eq 0) {
    Write-Output "Criteria proof: not applicable, the pull request names no story of this repository$(if ($keys.Count) { ", only $($keys -join ', ')" })."
    exit 3
}

$findings = [System.Collections.Generic.List[string]]::new()
$unread = [System.Collections.Generic.List[string]]::new()
$checked = 0
foreach ($story in $stories) {
    try {
        $issueArguments = @('issue', 'view', $story.TrimStart('#')) + $(if ($repository) { @('-R', $repository) } else { @() })
        $issue = Invoke-GitHubCli -Arguments ($issueArguments + @('--json', 'body')) -Invoker $gh | ConvertFrom-Json
        $numbers = @(Get-StoryCriterion -Body ([string]$issue.body))
    }
    catch { $unread.Add("$story could not be read: $(ConvertTo-Printable $_.Exception.Message)"); continue }
    if ($numbers.Count -eq 0) { $unread.Add("$story has no AC-n line under an Acceptance Criteria or Success Criteria heading"); continue }

    foreach ($number in $numbers) {
        $checked++
        $lines = @($shown | Where-Object {
                $key = if ($_.Key -and $repository) { $_.Key -ireplace ('^' + [regex]::Escape($repository) + '(?=#)'), '' } else { $_.Key }
                $_.Number -eq $number -and ($key -eq $story -or (-not $key -and $stories.Count -eq 1))
            })
        $done = @($lines | Where-Object { $_.Text -match '^[*_]{0,2}Done\b' })
        if ($done.Count -eq 0 -and -not ($lines | Where-Object { $_.Section -eq 'ForYou' -and $_.Text.Trim() })) {
            $findings.Add("$story AC-$number is neither Done nor in the For you list")
        }
        foreach ($line in $done) { foreach ($problem in @(Get-DoneProblem -Text $line.Text)) { if ($problem) { $findings.Add("$story AC-$number $problem") } } }
    }
}

foreach ($story in $foreign) { Write-Output "Not checked: $story is a story of another repository." }
if ($findings.Count -gt 0) {
    Write-Output "Criteria proof: pull request $PrNumber leaves $($findings.Count) finding(s) on its acceptance criteria."
    Write-Output 'FIX: Show each criterion once in the description, as "Done or For you" in the handbook page orchestration.md says: Done with an existing test or an agent check, or a step in the For you list. Start each line with the issue key when the pull request carries more than one story. Then run the workflow again, because an edit of the description starts no run.'
    foreach ($finding in $findings) { Write-Output "  $finding" }
    foreach ($item in $unread) { Write-Output "  Not checked: $item" }
    exit 1
}
if ($unread.Count -gt 0) {
    Exit-CouldNotCheck ($unread -join '; ') 'Give the token read access to the issue, and number its criteria AC-1, AC-2 under the Acceptance Criteria heading.'
}

Write-Output "Criteria proof OK: $checked criteria of $($stories -join ', ') are Done with proof or in the For you list."
exit 0
