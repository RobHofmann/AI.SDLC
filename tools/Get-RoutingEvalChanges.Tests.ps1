#requires -Version 7.4

Describe 'Get-RoutingEvalChanges' {
    BeforeAll {
        $script:Tool = Join-Path $PSScriptRoot 'Get-RoutingEvalChanges.ps1'
        Import-Module (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath 'core', 'tests', 'skills', 'ai-sdlc-gates', 'scripts', 'DocToolTestHarness.psm1') -Force

        function Get-SkillText {
            param([string]$Name, [string]$Description = "Pick this skill`n  when the user asks for demo work.", [string]$Body = 'Body text.')
            $indented = ($Description -split "`n" | ForEach-Object { "  $($_.Trim())" }) -join "`n"
            return "---`nname: $Name`nkind: workflow`ndescription: >`n$indented`n---`n`n# $Name`n`n$Body`n"
        }

        function Initialize-TaggedRepo {
            param([hashtable]$Files)
            $root = New-DocToolRepo -Files $Files -InitialiseGit
            git -C $root tag v1
            if (-not $? -or $LASTEXITCODE -ne 0) { throw "git failed with exit code $LASTEXITCODE" }
            return $root
        }

        function Save-Change {
            param([string]$Root, [hashtable]$Files = @{}, [string[]]$Remove = @(), [hashtable]$Move = @{})
            foreach ($rel in $Files.Keys) {
                $full = Join-Path $Root $rel
                New-Item -ItemType Directory -Path (Split-Path $full -Parent) -Force | Out-Null
                Set-Content -LiteralPath $full -Value $Files[$rel] -Encoding utf8
            }
            foreach ($rel in $Remove) { Remove-Item -LiteralPath (Join-Path $Root $rel) -Recurse -Force }
            foreach ($old in $Move.Keys) {
                New-Item -ItemType Directory -Path (Split-Path (Join-Path $Root $Move[$old]) -Parent) -Force | Out-Null
                git -C $Root mv $old $Move[$old]
                if (-not $? -or $LASTEXITCODE -ne 0) { throw "git failed with exit code $LASTEXITCODE" }
            }
            git -C $Root add -A *> $null
            if (-not $? -or $LASTEXITCODE -ne 0) { throw "git failed with exit code $LASTEXITCODE" }
            git -C $Root commit -m change --quiet *> $null
            if (-not $? -or $LASTEXITCODE -ne 0) { throw "git failed with exit code $LASTEXITCODE" }
        }

        function Invoke-Tool {
            param([string]$Root, [string]$From = 'v1', [string]$To)
            $arguments = @('-RepoRoot', $Root, '-From', $From)
            if ($To) { $arguments += @('-To', $To) }
            $run = Invoke-ScriptInProcess -Path $script:Tool -Arguments $arguments
            return [pscustomobject]@{ Code = $run.ExitCode; Output = ($run.Output -join "`n") }
        }

        $script:SkillPath = 'core/.apm/skills/demo/SKILL.md'
    }

    It 'lists no skill for a body-only edit and prints one line a release can quote as the skip reason' -Tag '#149' {
        $root = Initialize-TaggedRepo -Files @{ $script:SkillPath = (Get-SkillText -Name 'demo') }
        Save-Change -Root $root -Files @{ $script:SkillPath = (Get-SkillText -Name 'demo' -Body 'A new body.') }
        $r = Invoke-Tool -Root $root
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Not -Match 'demo'
        $r.Output | Should -Match '(?m)^No routing eval needed: '
    }

    It 'lists a skill whose folded description changed, and not one that is only reflowed' -Tag '#149' {
        $root = Initialize-TaggedRepo -Files @{
            $script:SkillPath                          = (Get-SkillText -Name 'demo')
            'packs/p/.apm/skills/other/SKILL.md'       = (Get-SkillText -Name 'other')
        }
        Save-Change -Root $root -Files @{
            $script:SkillPath                    = (Get-SkillText -Name 'demo' -Description "Pick this skill when`nthe user asks for different work.")
            'packs/p/.apm/skills/other/SKILL.md' = (Get-SkillText -Name 'other' -Description "Pick this skill when the user`nasks for demo work.")
        }
        $r = Invoke-Tool -Root $root
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match '(?m)^\s*demo\b.*description changed'
        $r.Output | Should -Not -Match 'other'
    }

    It 'lists an added, a removed and a renamed skill with its status' -Tag '#149' {
        $root = Initialize-TaggedRepo -Files @{
            'core/.apm/skills/gone/SKILL.md'        = (Get-SkillText -Name 'gone')
            'core/.apm/skills/oldname/SKILL.md'     = (Get-SkillText -Name 'oldname')
        }
        Save-Change -Root $root -Files @{ 'packs/p/.apm/skills/fresh/SKILL.md' = (Get-SkillText -Name 'fresh' -Description 'Completely unrelated routing words.' -Body 'Nothing in common with the removed skill, so git sees no rename.') } `
            -Remove @('core/.apm/skills/gone') -Move @{ 'core/.apm/skills/oldname' = 'core/.apm/skills/newname' }
        $r = Invoke-Tool -Root $root
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match '(?m)^\s*fresh\b.*added'
        $r.Output | Should -Match '(?m)^\s*gone\b.*removed'
        $r.Output | Should -Match '(?m)^\s*oldname -> newname\b.*renamed'
    }

    It 'ignores a change under .claude/skills, and lists a skill once when both places change' -Tag '#149' {
        $installed = '.claude/skills/demo/SKILL.md'
        $root = Initialize-TaggedRepo -Files @{ $script:SkillPath = (Get-SkillText -Name 'demo'); $installed = (Get-SkillText -Name 'demo') }
        $new = Get-SkillText -Name 'demo' -Description 'A different description for routing.'
        Save-Change -Root $root -Files @{ $installed = $new }
        $only = Invoke-Tool -Root $root
        $only.Code | Should -Be 0 -Because $only.Output
        $only.Output | Should -Match '(?m)^No routing eval needed: '

        Save-Change -Root $root -Files @{ $script:SkillPath = $new }
        $both = Invoke-Tool -Root $root
        ([regex]::Matches($both.Output, '(?m)^\s*demo\b')).Count | Should -Be 1 -Because $both.Output
    }

    It 'says when the routing prompt set changed' -Tag '#149' {
        $root = Initialize-TaggedRepo -Files @{ $script:SkillPath = (Get-SkillText -Name 'demo'); 'config/skill-routing-prompts.txt' = "demo|do the demo`n" }
        Save-Change -Root $root -Files @{ 'config/skill-routing-prompts.txt' = "demo|do the demo`nother|do more`n" }
        $r = Invoke-Tool -Root $root
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match '(?m)^The routing prompt set changed'
        $r.Output | Should -Not -Match 'No routing eval needed'
    }

    It 'exits 2 for an unknown ref' -Tag '#149' {
        $root = Initialize-TaggedRepo -Files @{ $script:SkillPath = (Get-SkillText -Name 'demo') }
        $r = Invoke-Tool -Root $root -From 'no-such-ref'
        $r.Code | Should -Be 2 -Because $r.Output
        $to = Invoke-Tool -Root $root -To 'no-such-ref'
        $to.Code | Should -Be 2 -Because $to.Output
    }

    It 'lists a changed description written as plain text, in quotes or as a literal block' -Tag '#149' -ForEach @(
        @{ Case = 'plain'; Old = 'description: Pick this for demo work.'; New = 'description: Pick this for other work.' }
        @{ Case = 'quoted'; Old = 'description: "Pick this for demo work."'; New = 'description: "Pick this for other work."' }
        @{ Case = 'literal'; Old = "description: |`n  Pick this for demo work."; New = "description: |`n  Pick this for other work." }
    ) {
        $make = { param($Description) "---`nname: demo`nkind: workflow`n$Description`n---`n`n# demo`n" }
        $root = Initialize-TaggedRepo -Files @{ $script:SkillPath = (& $make $Old) }
        Save-Change -Root $root -Files @{ $script:SkillPath = (& $make $New) }
        $r = Invoke-Tool -Root $root
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match '(?m)^\s*demo\b.*description changed'
    }

    It 'compares the description of a skill folder that moves between core and a pack under the same name' -Tag '#149' {
        $moved = @{ 'core/.apm/skills/demo' = 'packs/p/.apm/skills/demo' }
        $root = Initialize-TaggedRepo -Files @{ $script:SkillPath = (Get-SkillText -Name 'demo') }
        Save-Change -Root $root -Move $moved
        $same = Invoke-Tool -Root $root
        $same.Code | Should -Be 0 -Because $same.Output
        $same.Output | Should -Match '(?m)^No routing eval needed: '

        Save-Change -Root $root -Files @{ 'packs/p/.apm/skills/demo/SKILL.md' = (Get-SkillText -Name 'demo' -Description "Pick this skill when`nthe user asks for different work.") }
        $changed = Invoke-Tool -Root $root
        $changed.Output | Should -Match '(?m)^\s*demo\b.*description changed'
    }

    It 'stops at -To, so a later change is not listed' -Tag '#149' {
        $root = Initialize-TaggedRepo -Files @{ $script:SkillPath = (Get-SkillText -Name 'demo'); 'core/.apm/skills/late/SKILL.md' = (Get-SkillText -Name 'late') }
        Save-Change -Root $root -Files @{ 'packs/p/.apm/skills/early/SKILL.md' = (Get-SkillText -Name 'early' -Description 'Early words for routing.') }
        git -C $root tag v2
        if (-not $? -or $LASTEXITCODE -ne 0) { throw "git failed with exit code $LASTEXITCODE" }
        Save-Change -Root $root -Files @{ 'core/.apm/skills/late/SKILL.md' = (Get-SkillText -Name 'late' -Description 'Late words for routing.') }
        $r = Invoke-Tool -Root $root -To 'v2'
        $r.Code | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match '(?m)^\s*early\b.*added'
        $r.Output | Should -Not -Match 'late'
    }
}
