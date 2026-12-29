BeforeAll {
    $script:toolPath = (Resolve-Path (Join-Path $PSScriptRoot '..' 'tools' 'install-skills.ps1')).Path
    . $script:toolPath

    function New-Row {
        param([string]$Name, [string]$Repo, [string]$Skills, [string]$Agents = 'Claude Code·Codex·Antigravity CLI', [string]$Method = 'npx')
        return [ordered]@{ '외부 스킬' = $Name; '저장소' = $Repo; '방법' = $Method; '스킬' = $Skills; '에이전트' = $Agents; '플러그인' = '' }
    }
}

Describe 'install-skills.ps1' {
    BeforeEach {
        # 실제 홈 대신 TestDrive 의 폴더를 쓰고, skills CLI 는 폴더와 목록만 흉내 낸다.
        $testRoot = (Get-Item -LiteralPath 'TestDrive:/').FullName
        $script:root = Join-Path $testRoot ([guid]::NewGuid().ToString('N'))
        $script:store = Join-Path $script:root '.agents\skills'
        $script:antigravityStore = Join-Path $script:root '.gemini\config\skills'
        $script:sub = Join-Path $script:root '.claude-sub'
        New-Item -ItemType Directory -Path $script:store, $script:sub -Force | Out-Null
        $script:installed = @{}
        $script:repoSkills = @{ 'a/some' = @('one', 'two', 'three'); 'b/all' = @('three', 'four'); 'c/agy' = @('five') }
        $script:cli = [System.Collections.Generic.List[string]]::new()
        $script:addExitCode = 0
        $script:rows = @(
            New-Row -Name 'some' -Repo 'a/some' -Skills 'one, two'
            New-Row -Name 'all' -Repo 'b/all' -Skills '전체'
            New-Row -Name 'agy' -Repo 'c/agy' -Skills '전체' -Agents 'Antigravity CLI'
            New-Row -Name 'plugin' -Repo 'd/plugin' -Skills '' -Method 'Claude 플러그인'
        )

        function script:Add-Installed {
            param([string]$Name, [string]$Source, [string]$Store = $script:store, [string[]]$Agents = @('Claude Code'))
            $path = Join-Path $Store $Name
            New-Item -ItemType Directory -Path $path -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $path 'SKILL.md') -Value $Name
            $script:installed[$Name] = [pscustomobject]@{ name = $Name; path = $path; source = $Source; agents = $Agents }
        }

        Mock Get-AgentsSkillsRoot { $script:store }
        Mock Get-AntigravitySkillsRoot { $script:antigravityStore }
        Mock Get-ClaudeFolders { , @(@{ Label = '~/.claude-sub'; Path = $script:sub }) }
        Mock Invoke-SkillsCli {
            $script:cli.Add($Arguments -join ' ')
            $result = @{ ExitCode = 0; Output = ''; TimedOut = $false; NotFound = $false }
            if ($Arguments[0] -eq 'list') {
                $result.Output = ConvertTo-Json -InputObject @($script:installed.Values) -Depth 4
            } elseif ($Arguments -contains '-l') {
                $names = $script:repoSkills[$Arguments[1]]
                $result.Output = (@("Found $($names.Count) skills") + @($names | ForEach-Object { "│    $_" })) -join [Environment]::NewLine
            } else {
                $result.ExitCode = $script:addExitCode
                if ($script:addExitCode -eq 0) {
                    $from = [Array]::IndexOf($Arguments, '-s') + 1
                    $to = if ($Arguments -contains 'antigravity') { @{ Store = $script:antigravityStore; Agents = @('Antigravity') } } else { @{} }
                    foreach ($n in $Arguments[$from..($Arguments.Count - 2)]) { Add-Installed -Name $n -Source $Arguments[1] @to }
                }
            }
            return $result
        }

        function script:Get-AddCalls { return , @($script:cli | Where-Object { $_ -like 'add *' -and $_ -notlike '* -l' }) }
    }

    It '-Check 는 다름만 알리고 아무것도 바꾸지 않는다' {
        $r = Invoke-InstallSkills -Name 'some' -Rows $script:rows -Check $true
        $r.Status | Should -Be '다름'
        $r.Detail | Should -Be '맞지 않는 스킬 2개: one, two / ~/.claude-sub 에 연결 안 된 스킬 2개: one, two'
        (Get-AddCalls).Count | Should -Be 0
        Test-Path -LiteralPath (Join-Path $script:sub 'skills') | Should -BeFalse
    }

    It '이름을 적은 줄은 그 스킬만 설치하고 서브 폴더에 정션을 만든다. 두 번째는 그대로다' {
        $r = Invoke-InstallSkills -Name 'some' -Rows $script:rows -Check $false
        $r.Status | Should -Be '바꿈'
        $r.Detail | Should -Be '스킬 2개 설치, 서브 Claude 폴더에 2개 연결'
        Get-AddCalls | Should -Be @('add a/some -g -a claude-code codex -s one two -y')
        $link = Get-Item -LiteralPath (Join-Path $script:sub 'skills\one') -Force
        $link.LinkType | Should -Be 'Junction'
        Get-FinalLinkTarget -Item $link | Should -Be (Join-Path $script:store 'one')

        (Invoke-InstallSkills -Name 'some' -Rows $script:rows -Check $false).Status | Should -Be '그대로'
        (Get-AddCalls).Count | Should -Be 1
    }

    It "'전체' 줄은 저장소가 지금 내는 스킬을 모두 설치한다" {
        (Invoke-InstallSkills -Name 'all' -Rows $script:rows -Check $false).Status | Should -Be '바꿈'
        Get-AddCalls | Should -Be @('add b/all -g -a claude-code codex -s three four -y')
    }

    It 'Antigravity CLI 만 있는 줄은 ~/.gemini/config/skills 에 설치하고 서브 폴더에 연결하지 않는다. 두 번째는 그대로다' {
        $r = Invoke-InstallSkills -Name 'agy' -Rows $script:rows -Check $false
        $r.Status | Should -Be '바꿈'
        $r.Detail | Should -Be '스킬 1개 설치'
        Get-AddCalls | Should -Be @('add c/agy -g -a antigravity -s five -y')
        Test-Path -LiteralPath (Join-Path $script:antigravityStore 'five') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:sub 'skills') | Should -BeFalse

        (Invoke-InstallSkills -Name 'agy' -Rows $script:rows -Check $false).Status | Should -Be '그대로'
        (Get-AddCalls).Count | Should -Be 1
    }

    It 'Antigravity CLI 만 있는 줄의 스킬이 ~/.agents/skills 에만 있으면 다름이다' {
        Add-Installed -Name 'five' -Source 'c/agy' -Agents @('Antigravity CLI', 'Gemini CLI')
        $r = Invoke-InstallSkills -Name 'agy' -Rows $script:rows -Check $true
        $r.Status | Should -Be '다름'
        $r.Detail | Should -Be '맞지 않는 스킬 1개: five'
    }

    It '설치가 맞고 연결만 없으면 skills add 를 부르지 않고 연결만 만든다' {
        Add-Installed -Name 'one' -Source 'a/some'
        Add-Installed -Name 'two' -Source 'a/some'
        $r = Invoke-InstallSkills -Name 'some' -Rows $script:rows -Check $false
        $r.Status | Should -Be '바꿈'
        $r.Detail | Should -Be '서브 Claude 폴더에 2개 연결'
        (Get-AddCalls).Count | Should -Be 0
    }

    It '서브 폴더가 없는 PC 에서도 통과한다' {
        Mock Get-ClaudeFolders { , @() }
        $r = Invoke-InstallSkills -Name 'some' -Rows $script:rows -Check $false
        $r.Status | Should -Be '바꿈'
        $r.Detail | Should -Be '스킬 2개 설치'
    }

    It '서브 폴더에 이름이 같은 다른 폴더가 있으면 그대로 두고 실패로 알린다' {
        $mine = Join-Path $script:sub 'skills\one'
        New-Item -ItemType Directory -Path $mine -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $mine 'SKILL.md') -Value 'mine'
        $r = Invoke-InstallSkills -Name 'some' -Rows $script:rows -Check $false
        $r.Status | Should -Be '실패'
        $r.Detail | Should -Be '~/.claude-sub 에 이름이 같은 다른 스킬 1개: one'
        Get-Content -LiteralPath (Join-Path $mine 'SKILL.md') | Should -Be 'mine'
    }

    It '선언에 없는 곳에서 온 같은 이름의 스킬은 덮어쓰지 않는다' -ForEach @(
        @{ Source = 'someone/else'; Shown = 'someone/else' }
        @{ Source = $null; Shown = '출처 모름' }
    ) {
        Add-Installed -Name 'one' -Source $Source
        $script:installed['one'].source = $Source
        $r = Invoke-InstallSkills -Name 'some' -Rows $script:rows -Check $false
        $r.Status | Should -Be '실패'
        $r.Detail | Should -Be "이름이 같은 다른 스킬이 이미 있음: one ($Shown)"
        (Get-AddCalls).Count | Should -Be 0
    }

    It '다른 줄의 저장소에서 왔지만 그 줄이 원하지 않는 스킬(옛 선언이 남긴 것)은 덮어쓴다' {
        Add-Installed -Name 'three' -Source 'a/some'
        (Invoke-InstallSkills -Name 'all' -Rows $script:rows -Check $false).Status | Should -Be '바꿈'
        $script:installed['three'].source | Should -Be 'b/all'
    }

    It '다른 줄도 원하는 스킬이면 서로 덮어쓰지 않게 실패한다' {
        $script:rows[0]['스킬'] = 'one, three'
        Add-Installed -Name 'three' -Source 'a/some'
        (Invoke-InstallSkills -Name 'all' -Rows $script:rows -Check $false).Detail | Should -Be '이름이 같은 다른 스킬이 이미 있음: three (a/some)'
    }

    It '저장소에 없는 이름이면 설치하지 않고 선언 수정이 필요하다고 알린다' {
        $script:rows[0]['스킬'] = 'one, gone'
        (Invoke-InstallSkills -Name 'some' -Rows $script:rows -Check $false).Detail | Should -Be '저장소에 없는 스킬(선언 수정 필요): gone'
        (Get-AddCalls).Count | Should -Be 0
    }

    It '저장소가 낸 이름에 명령으로 읽힐 글자가 있으면 설치하지 않는다' {
        $script:repoSkills['b/all'] = @('ok', 'x&calc')
        (Invoke-InstallSkills -Name 'all' -Rows $script:rows -Check $false).Detail | Should -Be '쓸 수 없는 스킬 이름: x&calc'
        (Get-AddCalls).Count | Should -Be 0
    }

    It 'skills add 가 실패하면 연결을 만들지 않고 실패로 알린다' {
        $script:addExitCode = 1
        (Invoke-InstallSkills -Name 'some' -Rows $script:rows -Check $false).Detail | Should -Be 'skills add 종료 코드 1'
        Test-Path -LiteralPath (Join-Path $script:sub 'skills') | Should -BeFalse
    }

    It '선언에 없는 이름과 플러그인 줄은 실패다' -ForEach @(@{ Name = 'none' }, @{ Name = 'plugin' }) {
        $r = Invoke-InstallSkills -Name $Name -Rows $script:rows -Check $true
        $r.Status | Should -Be '실패'
        $r.Detail | Should -Be "선언에 없는 npx 외부 스킬: $Name (가능: some, all, agy)"
        $script:cli.Count | Should -Be 0
    }
}

Describe 'install-skills.ps1 에이전트 값' {
    It '<Agents> -> <Expected>' -ForEach @(
        @{ Agents = @('Claude Code', 'Codex', 'Antigravity CLI'); Expected = @('claude-code', 'codex') }
        @{ Agents = @('Antigravity CLI'); Expected = @('antigravity') }
    ) {
        $got = Get-SkillsAgentArgs -Agents $Agents
        $got | Should -Be $Expected
    }

    It '모르는 에이전트는 예외다' {
        { Get-SkillsAgentArgs -Agents @('Cursor') } | Should -Throw '모르는 에이전트: Cursor'
    }
}

Describe 'install-skills.ps1 (자식 pwsh -File)' {
    It '-Name 이 없으면 UTF-8 한 줄 실패, 종료 코드 1' {
        $saved = [Console]::OutputEncoding
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        try {
            $out = @(& pwsh -NoProfile -File $script:toolPath)
            $LASTEXITCODE | Should -Be 1
            $out | Should -Be @('실패: Name 이 없다')
        } finally {
            [Console]::OutputEncoding = $saved
        }
    }
}
