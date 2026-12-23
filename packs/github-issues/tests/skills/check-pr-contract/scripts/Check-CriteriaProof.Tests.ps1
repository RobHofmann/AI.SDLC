#requires -Version 7.4

BeforeAll { $script:ScriptFolder = $PSScriptRoot -replace '(?<=[\\/])tests(?=[\\/]skills[\\/][^\\/]+[\\/]scripts$)', '.apm' }

Describe 'Check-CriteriaProof' {
    BeforeAll {
        $script:ScriptUnderTest = Join-Path $script:ScriptFolder 'Check-CriteriaProof.ps1'
        $script:Utf8 = [Text.UTF8Encoding]::new($false)

        # A repository with one test file per language, and the files the bad-path cases need.
        $script:Repo = Join-Path $TestDrive 'repo'
        $files = @{
            'aisdlc.json'           = '{ "github": { "repository": "contoso/portal" }, "tracker": { "repository": "contoso/portal" } }'
            'README.md'             = "# works`n"
            'tests/Tool.Tests.ps1'  = @'
Describe 'Tool' {
    It 'works' { 1 | Should -Be 1 }
    It 'fails on "<Text>"' -ForEach @(@{ Text = 'a' }) { 1 | Should -Be 1 }
    It 'waits' -Skip { 1 | Should -Be 1 }
    It 'waits too' -Skip:$true { 1 | Should -Be 1 }
    It 'needs Windows' -Skip:(-not $IsWindows) { 1 | Should -Be 1 }
    It 'gives up' { Set-ItResult -Skipped -Because 'later' }
    # It 'is a comment' { }
    Context 'later' -Skip { It 'sits in a skipped group' { 1 | Should -Be 1 } }
    Write-Host 'is only a text'
    It 'has a tag' -Tag 'only a tag' { 1 | Should -Be 1 }
    It -Tag '#42' -Name 'has a named name' -Test { 1 | Should -Be 1 }
}
'@
            'tests/OrderTests.cs'   = @'
namespace Contoso.Tests;
/// <summary>Not_A_Test() is only named here.</summary>
public sealed class OrderTests
{
    [Fact]
    [Trait("Story", "#42")]
    public void Keeps_The_Number() { Helper(); }

    [Theory, InlineData("a; b { c")]
    [InlineData("]")]
    public async Task Reads_A_Line(string line) { await Task.Yield(); }

    [Fact(Skip = "later")]
    [Trait("Story", "#42")]
    public void Waits() { }

    [Fact]
    public void Stops_At_Once() { Assert.Skip("later"); }

    [Fact]
    public void Stops_On_Linux() { if (IsLinux) { Assert.Skip("later"); } }

    [Fact(Skip = "Windows only", SkipUnless = nameof(IsWindows))]
    public void Needs_Windows() { }

    // [Fact] public void Commented_Out() { }

    [Theory]
    [InlineData(1)]
    [InlineData(2, Skip = "later")]
    public void Skips_One_Row(int row) { }

    [Theory]
    [InlineData(1, Skip = "later")]
    [InlineData(2, Skip = "later")]
    public void Skips_Every_Row(int row) { }

    private static void Helper() { }
}

[Ignore("later")]
public class OldTests
{
    private sealed class Row { }

    [TestMethod]
    public void Sits_In_An_Ignored_Class() { }
}
'@
            'web/order.test.ts'     = @'
describe('order', () => {
  it('keeps the number', () => { expect(1).toBe(1); });
  test.each([[1, 2], [f(3), 4]])("adds %i", () => {});
  it.skip('waits', () => {});
  xit('waits too', () => {});
  test.todo('comes later');
  // it('is a comment', () => {});
});
describe.skip('old :)', () => { it('sits in a skipped group', () => {}); });
it('stands after the skipped group', () => {});
it('doesn\'t save', () => {});
test.each`a | b
${1} | ${f(2)}`('adds a table', () => {});
it.each([[new Date(Date.now())]])('reads a date', () => {});
it.skipIf(isWindows())('needs Linux', () => {});
test('waits by option', { skip: true }, () => {});
test.fixme('is broken', () => {});
test.describe.skip('old page', () => { test('sits in a skipped page', () => {}); });
describe.skip.each([[1]])('old %i', () => { it('sits in a skipped table', () => {}); });
it('stops at once', function () { this.skip(); });
test('stops with a reason', async () => { test.skip('later'); });
test('stops on Linux', async () => { test.skip(isLinux, 'later'); });
it.each<Array<Case>>([{ a: 1 }])('adds a typed %s', () => {});
describe.skip.each<Case>([[1]])('typed %i', () => { it('sits in a skipped typed table', () => {}); });
'@
            'web/bill.test.ts'      = @'
test('opens the bill', async () => {
  await page.goto('/')
})
test('has a short body', () => run())
test('has a limit', { timeout: 5 }, () => {
  run()
})
test('stops on one system', function () { if (isWindows) { this.skip() } })
test('is not ready', async () => {
  test.skip()
})
'@
            'tests/test_order.py'   = "def test_keeps_the_number():`n    assert True`n"
        }
        foreach ($name in $files.Keys) {
            $full = Join-Path $script:Repo $name
            New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force | Out-Null
            [IO.File]::WriteAllText($full, $files[$name], $script:Utf8)
        }
        [IO.File]::WriteAllText((Join-Path $TestDrive 'Outside.Tests.ps1'), "It 'works' { }", $script:Utf8)

        function New-IssueBody {
            param([int[]]$Criteria = @(1), [string]$Heading = "$([char]0x2705) Acceptance Criteria")
            return (@('Goal', '', $Heading, '') + @($Criteria | ForEach-Object { "* AC-${_}: It works." }) + @('', "$([char]0x26A0) Risks & Blockers", '', '* AC-9: named in a risk only.')) -join "`n"
        }

        # A fake gh that answers from files, so a case never calls GitHub.
        function New-FakeGh {
            param([hashtable]$Pr, [hashtable]$Issues, [string]$PrError)
            $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $folder -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $folder 'pr.json'), ($Pr | ConvertTo-Json -Depth 5), $script:Utf8)
            foreach ($number in $Issues.Keys) { [IO.File]::WriteAllText((Join-Path $folder "$number.json"), (@{ body = $Issues[$number] } | ConvertTo-Json), $script:Utf8) }
            $script = Join-Path $folder 'gh.ps1'
            Set-Content -LiteralPath $script -Value @"
Add-Content -LiteralPath '$folder/gh.log' -Value (`$args -join ' ')
if (`$args[0] -eq 'pr') { if ('$PrError') { [Console]::Error.WriteLine('$PrError'); '$PrError'; exit 1 }; Get-Content -LiteralPath '$folder/pr.json' -Raw; exit 0 }
`$file = Join-Path '$folder' "`$(`$args[2]).json"
if (Test-Path -LiteralPath `$file) { Get-Content -LiteralPath `$file -Raw; exit 0 }
'GraphQL: Could not resolve to an issue'
exit 1
"@
            return $script
        }

        function Invoke-Gate {
            param(
                [string]$Body = '',
                [hashtable]$Issues = @{ 42 = (New-IssueBody) },
                [string]$Branch = '42-short-name',
                [string]$Title = 'Add a thing',
                [string[]]$Closes = @(),
                [string]$PrError = '',
                [hashtable]$P = @{}
            )
            $pr = @{ title = $Title; body = $Body; headRefName = $Branch; url = 'https://github.com/contoso/portal/pull/7'; closingIssuesReferences = @($Closes | ForEach-Object { @{ url = $_ } }) }
            $arguments = @{ RepoRoot = $script:Repo; PrNumber = '7'; GhToken = 'x'; InCi = $false; GhCommand = (New-FakeGh -Pr $pr -Issues $Issues -PrError $PrError) }
            foreach ($name in $P.Keys) { $arguments[$name] = $P[$name] }
            $out = & $script:ScriptUnderTest @arguments *>&1 | Out-String
            return [pscustomobject]@{ Output = $out; ExitCode = $LASTEXITCODE }
        }

        function New-Done([string]$Proof) { return "## Acceptance criteria`n`n- #42 AC-1: Done. $Proof`n" }
    }

    Context 'a criterion that is left out' {
        It 'names each criterion that is neither Done nor in the For you list' -Tag '#193' {
            $r = Invoke-Gate -Issues @{ 42 = (New-IssueBody -Criteria 1, 2, 3) } -Body ((New-Done 'Test: `tests/Tool.Tests.ps1` :: `works`') + "`n## For you`n`n- #42 AC-3: open it. Expect: a page.`n")
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match '(?m)^  #42 AC-2 is neither Done nor in the For you list'
            $r.Output | Should -Not -Match 'AC-1 is|AC-3 is|AC-9'
            $r.Output | Should -Match 'FIX: '
        }

        It 'does not count <Case>' -Tag '#193' -ForEach @(
            @{ Case = 'a line in another section'; Body = "## Checks`n`n- #42 AC-1: Done. Test: ``tests/Tool.Tests.ps1`` :: ``works```n" }
            @{ Case = 'a line in a code block'; Body = "## Acceptance criteria`n`n``````text`n- #42 AC-1: Done. Test: ``tests/Tool.Tests.ps1`` :: ``works```n```````n" }
            @{ Case = 'a line in a comment'; Body = "## Acceptance criteria`n`n<!--`n- #42 AC-1: Done. Test: ``tests/Tool.Tests.ps1`` :: ``works```n-->`n" }
            @{ Case = 'a line that says it is not done'; Body = "## Acceptance criteria`n`n- #42 AC-1: Not done yet.`n" }
            @{ Case = 'the same number of another story'; Body = "## For you`n`n- #43 AC-1: open it. Expect: a page.`n" }
            @{ Case = 'a longer number'; Body = "## For you`n`n- #42 AC-10: open it. Expect: a page.`n" }
            @{ Case = 'an empty description'; Body = '' }
        ) {
            $r = Invoke-Gate -Body $Body
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match '#42 AC-1 is neither Done nor'
        }

        It 'reads the criteria after the subheading <Line> under <Heading>' -Tag '#193' -ForEach @(
            @{ Heading = "$([char]0x2705) Acceptance Criteria"; Line = '**Edge cases**' }
            @{ Heading = "$([char]0x2705) Acceptance Criteria"; Line = '### Later' }
            @{ Heading = '## Acceptance Criteria'; Line = '**Edge cases**' }
        ) {
            $issue = "$Heading`n`n* AC-1: It works.`n`n$Line`n`n* AC-2: It works too.`n`n$([char]0x26A0) Risks`n`n* AC-9: a risk.`n"
            $r = Invoke-Gate -Issues @{ 42 = $issue } -Body "## For you`n`n- #42 AC-1: open it. Expect: a page.`n"
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match '#42 AC-2 is neither Done nor'
            $r.Output | Should -Not -Match 'AC-9'
        }

        It 'reads the criteria under <Heading>' -Tag '#193' -ForEach @(
            @{ Heading = "$([char]0x2705) Acceptance Criteria" }
            @{ Heading = "$([char]0x2705) Success Criteria" }
            @{ Heading = '## Acceptance Criteria' }
            @{ Heading = '**Acceptance criteria**' }
            @{ Heading = '?? Acceptance Criteria:' }
        ) {
            $r = Invoke-Gate -Issues @{ 42 = (New-IssueBody -Criteria 1, 2 -Heading $Heading) } -Body "## For you`n`n- #42 AC-1: open it. Expect: a page.`n"
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match '#42 AC-2 is neither Done nor'
        }
    }

    Context 'every story of the pull request' {
        It 'checks the story of the branch, the title, each closing keyword and the closing references' -Tag '#193' {
            $issues = @{}
            foreach ($n in 42..46) { $issues[$n] = New-IssueBody }
            $r = Invoke-Gate -Issues $issues -Title 'Add a thing for #43' -Body "Fixes #44, fixes #45. Refs #47.`n" -Closes 'https://github.com/contoso/portal/issues/46'
            $r.ExitCode | Should -Be 1 -Because $r.Output
            foreach ($n in 42..46) { $r.Output | Should -Match "#$n AC-1 is neither" }
            $r.Output | Should -Not -Match '#47'
        }

        It 'takes no story from <Case>' -Tag '#193' -ForEach @(
            @{ Case = 'a comment'; Text = '<!-- Fixes #43 -->' }
            @{ Case = 'a code block'; Text = "``````text`nFixes #43`n``````" }
            @{ Case = 'a code span'; Text = 'Write `Fixes #43` in the text.' }
        ) {
            $r = Invoke-Gate -Body "$Text`n`n## For you`n`n- #42 AC-1: open it. Expect: a page.`n"
            $r.ExitCode | Should -Be 0 -Because $r.Output
        }

        It 'names a story of another repository as not checked' -Tag '#193' {
            $r = Invoke-Gate -Body "Fixes contoso/other#7`n`n## For you`n`n- #42 AC-1: open it. Expect: a page.`n"
            $r.ExitCode | Should -Be 0 -Because $r.Output
            $r.Output | Should -Match 'Not checked: contoso/other#7'
        }

        It 'needs the issue key on a line when the pull request carries more than one story' -Tag '#193' {
            $issues = @{ 42 = (New-IssueBody); 43 = (New-IssueBody) }
            $r = Invoke-Gate -Issues $issues -Body "Fixes #43`n`n## For you`n`n- AC-1: open it. Expect: a page.`n- contoso/portal#43 AC-1: open it. Expect: a page.`n"
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match '#42 AC-1 is neither'
            $r.Output | Should -Not -Match '#43 AC-1 is'
        }

        It 'does not apply to a pull request that names only a story of another repository' -Tag '#193' {
            $r = Invoke-Gate -Branch 'ai-sdlc-v2.0.0' -Title 'Take v2.0.0 (contoso/ai-sdlc#7)' -Body 'Refs contoso/ai-sdlc#7'
            $r.ExitCode | Should -Be 3 -Because $r.Output
        }

        It 'does not apply without a story or without a pull request' -Tag '#193' {
            (Invoke-Gate -Branch 'a-topic').ExitCode | Should -Be 3
            (Invoke-Gate -P @{ PrNumber = '' }).ExitCode | Should -Be 3
        }
    }

    Context 'a Done line with a good proof' {
        It 'passes on <Proof>' -Tag '#193' -ForEach @(
            @{ Proof = 'Test: `tests/Tool.Tests.ps1` :: `works`' }
            @{ Proof = 'Test: `tests\Tool.Tests.ps1` :: `works`' }
            @{ Proof = 'Test: `tests/Tool.Tests.ps1` :: ``fails on "<Text>"``' }
            @{ Proof = 'Test: `tests/Tool.Tests.ps1` :: `needs Windows`' }
            @{ Proof = 'Tests: `tests/Tool.Tests.ps1` :: `works`, `tests/OrderTests.cs` :: `Keeps_The_Number`' }
            @{ Proof = 'Test: `tests/OrderTests.cs` :: `OrderTests.Keeps_The_Number`' }
            @{ Proof = 'Test: `tests/OrderTests.cs` :: `Reads_A_Line`' }
            @{ Proof = 'Test: `tests/OrderTests.cs` :: `Needs_Windows`' }
            @{ Proof = 'Test: `web/order.test.ts` :: `keeps the number`' }
            @{ Proof = 'Test: `web/order.test.ts` :: `adds %i`' }
            @{ Proof = 'Test: `web/order.test.ts` :: `stands after the skipped group`' }
            @{ Proof = 'Test: `tests/test_order.py` :: `test_keeps_the_number`' }
            @{ Proof = 'Agent check: a general agent ran `tool --help`. Result: the text names the rule.' }
            @{ Proof = "Test: ``tests/Tool.Tests.ps1`` ::`n  ``works``" }
            @{ Proof = 'Test: `tests/Tool.Tests.ps1` :: `has a named name`' }
            @{ Proof = 'Test: `tests/OrderTests.cs` :: `Skips_One_Row`' }
            @{ Proof = 'Test: `web/order.test.ts` :: `doesn''t save`' }
            @{ Proof = 'Test: `web/order.test.ts` :: `adds a table`' }
            @{ Proof = 'Test: `web/order.test.ts` :: `reads a date`' }
            @{ Proof = 'Test: `web/order.test.ts` :: `needs Linux`' }
            @{ Proof = 'Test: `web/order.test.ts` :: `stops on Linux`' }
            @{ Proof = 'Test: `web/bill.test.ts` :: `opens the bill`' }
            @{ Proof = 'Test: `web/bill.test.ts` :: `has a short body`' }
            @{ Proof = 'Test: `web/bill.test.ts` :: `has a limit`' }
            @{ Proof = 'Test: `web/bill.test.ts` :: `stops on one system`' }
            @{ Proof = "`n  - Test: ``tests/Tool.Tests.ps1`` :: ``works``" }
            @{ Proof = "Test: ``tests/Tool.Tests.ps1`` :: ``works```n  - ``OrderGuard`` is the class under test" }
            @{ Proof = 'Test: `web/order.test.ts` :: `adds a typed %s`' }
            @{ Proof = 'Test: `tests/OrderTests.cs` :: `Stops_On_Linux`' }
            @{ Proof = "Tests:`n  - ``tests/Tool.Tests.ps1`` :: ``works```n  - ``tests/OrderTests.cs`` :: ``Reads_A_Line``" }
        ) {
            $r = Invoke-Gate -Body (New-Done $Proof)
            $r.ExitCode | Should -Be 0 -Because $r.Output
        }

        It 'takes a line without a key and with bold marks when the pull request carries one story' -Tag '#193' {
            $r = Invoke-Gate -Body "## Acceptance criteria`n`n* **AC-1:** **Done.** Test: ``tests/Tool.Tests.ps1`` :: ``works```n"
            $r.ExitCode | Should -Be 0 -Because $r.Output
        }
    }

    Context 'another spelling of a good line' {
        It 'passes on <Line>' -Tag '#193', '#194' -ForEach @(
            @{ Line = '- [x] #42 AC-1: Done. Test: `tests/Tool.Tests.ps1` :: `works`' }
            @{ Line = '* #42 AC-1: DONE. Test: `tests/Tool.Tests.ps1` :: `works`' }
            @{ Line = '- #42 AC-1 Done: Test: `tests/Tool.Tests.ps1`::`works`' }
            @{ Line = '- **#42 AC-1**: Done. Test: `tests/Tool.Tests.ps1` :: `works`.' }
            @{ Line = '1. #42 AC-1: Done. Test: `tests/Tool.Tests.ps1` :: `works`' }
            @{ Line = '- #42 AC-1: Done - Test: `tests/Tool.Tests.ps1` :: `works`' }
            @{ Line = "### #42`r`n`r`n- #42 AC-1: Done. Test: ``tests/Tool.Tests.ps1`` :: ``works``" }
            @{ Line = "The mark ``<!--`` starts a comment.`r`n`r`n- #42 AC-1: Done. Test: ``tests/Tool.Tests.ps1`` :: ``works``" }
        ) {
            $r = Invoke-Gate -Body "## Acceptance criteria`r`n`r`n$Line`r`n"
            $r.ExitCode | Should -Be 0 -Because $r.Output
        }
    }

    Context 'a Done line with a bad proof' {
        It 'refuses a path that goes through a link, and does not read its target' -Tag '#193' {
            $target = Join-Path $TestDrive 'elsewhere'
            New-Item -ItemType Directory -Path $target -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $target 'Far.Tests.ps1'), "It 'works' { }", $script:Utf8)
            $link = Join-Path $script:Repo 'linked'
            $kind = if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }
            New-Item -ItemType $kind -Path $link -Target $target | Out-Null
            $r = Invoke-Gate -Body (New-Done 'Test: `linked/Far.Tests.ps1` :: `works`')
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match 'names a path that goes through a link'
        }

        It 'reads a test file whose using statement holds <Case>, without the module' -Tag '#193' -ForEach @(
            @{ Case = 'a comment'; Text = 'using <# x #> module ./Gone.psm1' }
            @{ Case = 'a line break'; Text = "using ```n module ./Gone.psm1" }
            @{ Case = 'nothing special'; Text = 'using module ./Gone.psm1' }
        ) {
            [IO.File]::WriteAllText((Join-Path $script:Repo 'tests/Using.Tests.ps1'), "$Text`nIt 'works' { }`nIt 'waits' -Skip { }", $script:Utf8)
            (Invoke-Gate -Body (New-Done 'Test: `tests/Using.Tests.ps1` :: `works`')).ExitCode | Should -Be 0
            (Invoke-Gate -Body (New-Done 'Test: `tests/Using.Tests.ps1` :: `waits`')).ExitCode | Should -Be 1
        }

        It 'names the criterion and the test: <Path> :: <Name> <Problem>' -Tag '#193' -ForEach @(
            @{ Path = 'tests/Gone.Tests.ps1'; Name = 'works'; Problem = 'file that does not exist' }
            @{ Path = '../Outside.Tests.ps1'; Name = 'works'; Problem = 'outside the repository' }
            @{ Path = 'README.md'; Name = 'works'; Problem = 'holds no tests' }
            @{ Path = 'tests/Tool.Tests.ps1'; Name = 'work'; Problem = 'test that does not exist' }
            @{ Path = 'tests/Tool.Tests.ps1'; Name = 'is a comment'; Problem = 'test that does not exist' }
            @{ Path = 'tests/Tool.Tests.ps1'; Name = 'is only a text'; Problem = 'test that does not exist' }
            @{ Path = 'tests/Tool.Tests.ps1'; Name = 'Tool'; Problem = 'test that does not exist' }
            @{ Path = 'tests/Tool.Tests.ps1'; Name = 'waits'; Problem = 'always skipped' }
            @{ Path = 'tests/Tool.Tests.ps1'; Name = 'waits too'; Problem = 'always skipped' }
            @{ Path = 'tests/Tool.Tests.ps1'; Name = 'gives up'; Problem = 'always skipped' }
            @{ Path = 'tests/Tool.Tests.ps1'; Name = 'sits in a skipped group'; Problem = 'always skipped' }
            @{ Path = 'tests/Tool.Tests.ps1'; Name = 'only a tag'; Problem = 'test that does not exist' }
            @{ Path = 'tests/OrderTests.cs'; Name = 'Skips_Every_Row'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'waits by option'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'is broken'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'old page'; Problem = 'test that does not exist' }
            @{ Path = 'web/order.test.ts'; Name = 'sits in a skipped page'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'sits in a skipped table'; Problem = 'always skipped' }
            @{ Path = 'tests/OrderTests.cs'; Name = 'Helper'; Problem = 'test that does not exist' }
            @{ Path = 'tests/OrderTests.cs'; Name = 'Not_A_Test'; Problem = 'test that does not exist' }
            @{ Path = 'tests/OrderTests.cs'; Name = 'Commented_Out'; Problem = 'test that does not exist' }
            @{ Path = 'tests/OrderTests.cs'; Name = 'BillTests.Keeps_The_Number'; Problem = 'test that does not exist' }
            @{ Path = 'tests/OrderTests.cs'; Name = 'OldTests.Keeps_The_Number'; Problem = 'test that does not exist' }
            @{ Path = 'web/order.test.ts'; Name = 'sits in a skipped typed table'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'stops at once'; Problem = 'always skipped' }
            @{ Path = 'web/bill.test.ts'; Name = 'is not ready'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'stops with a reason'; Problem = 'always skipped' }
            @{ Path = 'tests/OrderTests.cs'; Name = 'Stops_At_Once'; Problem = 'always skipped' }
            @{ Path = 'tests/OrderTests.cs'; Name = 'Waits'; Problem = 'always skipped' }
            @{ Path = 'tests/OrderTests.cs'; Name = 'Sits_In_An_Ignored_Class'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'is a comment'; Problem = 'test that does not exist' }
            @{ Path = 'web/order.test.ts'; Name = 'waits'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'waits too'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'comes later'; Problem = 'always skipped' }
            @{ Path = 'web/order.test.ts'; Name = 'sits in a skipped group'; Problem = 'always skipped' }
            @{ Path = 'tests/test_order.py'; Name = 'test_gone'; Problem = 'test that does not exist' }
        ) {
            $r = Invoke-Gate -Body (New-Done "Test: ``$Path`` :: ``$Name``")
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match ('(?m)^  #42 AC-1 is Done, but it names .*' + $Problem + '.*' + [regex]::Escape("$Path :: $Name"))
        }

        It 'reports the bad test when a line names two' -Tag '#193' {
            $r = Invoke-Gate -Body (New-Done 'Test: `tests/Tool.Tests.ps1` :: `works`, `tests/Tool.Tests.ps1` :: `gone`')
            $r.ExitCode | Should -Be 1
            $r.Output | Should -Match ':: gone'
            $r.Output | Should -Not -Match ':: works'
        }

        It 'reports the bad test on a bullet under the criterion' -Tag '#193' {
            $r = Invoke-Gate -Body (New-Done "Test: ``tests/Tool.Tests.ps1`` :: ``works```n  - ``tests/Tool.Tests.ps1`` :: ``gone``")
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match ':: gone'
        }

        It 'reports a second test that names no file' -Tag '#193' {
            $r = Invoke-Gate -Body (New-Done 'Tests: `tests/Tool.Tests.ps1` :: `works`, `gone`')
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match '#42 AC-1 is Done, but it names a test without its file: gone'
        }

        It 'asks for the proof of a Done in the For you list, and for a step on an empty line: "<Line>"' -Tag '#193' -ForEach @(
            @{ Line = '- #42 AC-1: Done.' }
            @{ Line = '- #42 AC-1:' }
        ) {
            $r = Invoke-Gate -Body "## For you`n`n$Line`n"
            $r.ExitCode | Should -Be 1 -Because $r.Output
        }

        It 'names the criterion of a Done with no proof: "<Proof>"' -Tag '#193' -ForEach @(
            @{ Proof = '' }
            @{ Proof = 'I checked it.' }
            @{ Proof = 'Test: the suite is green.' }
            @{ Proof = 'Test: `works`' }
            @{ Proof = 'Agent check: a general agent ran the tool.' }
            @{ Proof = 'Agent check: a general agent ran the tool. Result:' }
        ) {
            $r = Invoke-Gate -Body (New-Done $Proof)
            $r.ExitCode | Should -Be 1 -Because $r.Output
            $r.Output | Should -Match '(?m)^  #42 AC-1 is Done with no proof'
        }
    }

    Context 'could not check' {
        It 'exits 2 and says so when <Case>' -Tag '#193' -ForEach @(
            @{ Case = 'the pull request cannot be read'; Splat = @{ PrError = 'HTTP 403' } }
            @{ Case = 'the story cannot be read'; Splat = @{ Issues = @{} } }
            @{ Case = 'the story has no criteria heading'; Splat = @{ Issues = @{ 42 = "Goal`n* AC-1: It works." } } }
            @{ Case = 'the story has no numbered criteria'; Splat = @{ Issues = @{ 42 = "## Acceptance Criteria`n* It works." } } }
            @{ Case = 'the story is empty'; Splat = @{ Issues = @{ 42 = '' } } }
            @{ Case = 'gh is not installed'; Splat = @{ P = @{ GhCommand = 'gh-absent-for-test' } } }
            @{ Case = 'the workflow has no token'; Splat = @{ P = @{ GhToken = ''; InCi = $true } } }
        ) {
            $r = Invoke-Gate -Body "## For you`n`n- #42 AC-1: open it.`n" @Splat
            $r.ExitCode | Should -Be 2 -Because $r.Output
            $r.Output | Should -Match 'could not check'
            $r.Output | Should -Match 'FIX: '
        }

        It 'exits 2 when one story is fine and the other cannot be read' -Tag '#193' {
            $r = Invoke-Gate -Body "Fixes #43`n`n## For you`n`n- #42 AC-1: open it. Expect: a page.`n"
            $r.ExitCode | Should -Be 2 -Because $r.Output
            $r.Output | Should -Match '#43 could not be read'
        }

        It 'reads every criterion of a story with <Case>' -Tag '#193' -ForEach @(
            @{ Case = 'a subheading between them'; Between = '### Later' }
            @{ Case = 'an open comment mark in code'; Between = '* AC-3: The page shows `<!--`.' }
        ) {
            $r = Invoke-Gate -Issues @{ 42 = "## Acceptance Criteria`n`n* AC-1: It works.`n$Between`n* AC-2: It works.`n`n## Risks`n`n* AC-9: a risk." } -Body 'x'
            $r.Output | Should -Match '#42 AC-2 is neither'
            $r.Output | Should -Not -Match 'AC-9'
        }

        It 'keeps the finding of one story and names the story it could not read' -Tag '#193' {
            $r = Invoke-Gate -Body 'Fixes #43'
            $r.ExitCode | Should -Be 1
            $r.Output | Should -Match '#42 AC-1 is neither'
            $r.Output | Should -Match 'Not checked: #43 could not be read'
        }
    }
}
