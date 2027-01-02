BeforeAll {
    $script:pcSetupDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $script:repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..' '..' '..' '..')).Path

    function Get-MarkdownTables {
        # md 파일의 표를 읽는다 → @( @{ Section; Header = [string[]]; Rows = @([string[]], ...) }, ... )
        # 연속한 '|' 줄 묶음 하나가 표 하나다. 둘째 줄(구분 줄)은 건너뛴다.
        param([Parameter(Mandatory)][string]$Path)

        $tables = [System.Collections.Generic.List[object]]::new()
        $block = [System.Collections.Generic.List[string]]::new()
        $section = ''
        $lines = @(Get-Content -LiteralPath $Path -Encoding UTF8) + @('')
        foreach ($line in $lines) {
            if ($line -match '^\s*\|') {
                $block.Add($line.Trim())
                continue
            }
            if ($block.Count -gt 0) {
                $cells = @($block | ForEach-Object {
                        , [string[]]@(($_.Trim('|') -split '\|') | ForEach-Object { $_.Trim() })
                    })
                $rows = [System.Collections.Generic.List[object]]::new()
                for ($i = 2; $i -lt $cells.Count; $i++) {
                    $rows.Add($cells[$i])
                }
                $tables.Add(@{ Section = $section; Header = $cells[0]; Rows = $rows.ToArray() })
                $block.Clear()
            }
            if ($line -match '^##\s+(.+?)\s*$') {
                $section = $Matches[1]
            }
        }
        return , $tables.ToArray()
    }

    function Get-RelativeLinkProblems {
        # md 파일의 상대 링크 가운데 가리키는 파일이 없는 것 → [string[]]
        param([Parameter(Mandatory)][string]$Path)

        $docDir = Split-Path -Path $Path -Parent
        $content = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
        $problems = [System.Collections.Generic.List[string]]::new()
        foreach ($m in [regex]::Matches($content, '\]\(([^)]+)\)')) {
            $target = $m.Groups[1].Value.Trim()
            if ($target -match '^[a-zA-Z][a-zA-Z0-9+.-]*:') {
                continue
            }
            $pathOnly = ($target -replace '#.*$', '').Trim()
            if ([string]::IsNullOrEmpty($pathOnly)) {
                continue
            }
            if (-not (Test-Path -LiteralPath (Join-Path $docDir $pathOnly))) {
                $problems.Add($target)
            }
        }
        return , [string[]]$problems.ToArray()
    }
}

Describe '선언 md 2개' {
    It '<File> 「<Section>」 의 모든 표가 정해진 칸을 쓰며 줄마다 칸 수가 같다' -ForEach @(
        @{ File = 'declarations.md'; Section = 'Windows 설정'; Columns = @('설정', '원하는 상태', '승격', '왜') }
        @{ File = 'declarations.md'; Section = '앱'; Columns = @('앱', '원천', '원천 힌트', '범위', '버전 줄', '승격', '왜') }
        @{ File = 'declarations.md'; Section = '외부 스킬'; Columns = @('외부 스킬', '저장소', '방법', '스킬', '에이전트', '플러그인', '왜') }
        @{ File = 'declarations.md'; Section = '설정 파일'; Columns = @('설정 파일', '원래 자리', '거는 방법', '저장소 정본') }
        @{ File = 'dev-tools.md'; Section = ''; Columns = @('개발툴', '원천', '원천 힌트', '범위', '설치 안내') }
    ) {
        $tables = @((Get-MarkdownTables -Path (Join-Path $script:pcSetupDir $File)) | Where-Object { -not $Section -or $_.Section -ceq $Section })
        $tables.Count | Should -BeGreaterThan 0
        foreach ($table in $tables) {
            ($table.Header -join ' | ') | Should -Be ($Columns -join ' | ')
            $table.Rows.Count | Should -BeGreaterThan 0
            foreach ($row in $table.Rows) {
                $row.Count | Should -Be $Columns.Count -Because "$File 의 줄 '$($row -join ' | ')' 칸 수"
                [string]::IsNullOrWhiteSpace($row[0]) | Should -BeFalse -Because "$File 의 첫 칸(항목 이름)은 비지 않는다"
            }
        }
    }

    It 'declarations.md 의 표는 분류 절 네 곳에만 하나씩 있다 (다른 절의 표는 확인에서 빠진다)' {
        $tables = Get-MarkdownTables -Path (Join-Path $script:pcSetupDir 'declarations.md')
        @($tables | ForEach-Object { $_.Section }) | Should -Be @('Windows 설정', '앱', '외부 스킬', '설정 파일')
    }

    It '<File> 에 http URL 이 없다 (버전마다 바뀌는 다운로드 URL 은 선언에 적지 않는다)' -ForEach @(
        @{ File = 'declarations.md' }
        @{ File = 'dev-tools.md' }
    ) {
        $content = Get-Content -LiteralPath (Join-Path $script:pcSetupDir $File) -Raw -Encoding UTF8
        $content | Should -Not -Match '(?i)https?://'
    }

    It '앱과 개발툴에 같은 항목이나 같은 원천 힌트가 없다 (셋업이 늘 맞추는 앱과 사람이 고를 때만 설치하는 개발툴이 겹치지 않는다)' {
        $names = @{}
        $hints = @{}
        $apps = @((Get-MarkdownTables -Path (Join-Path $script:pcSetupDir 'declarations.md')) | Where-Object { $_.Section -ceq '앱' })
        $devTools = @(Get-MarkdownTables -Path (Join-Path $script:pcSetupDir 'dev-tools.md') | ForEach-Object { $_ })
        foreach ($table in $apps + $devTools) {
            $hintIndex = [Array]::IndexOf($table.Header, '원천 힌트')
            $hintIndex | Should -BeGreaterThan 0
            foreach ($row in $table.Rows) {
                $names.ContainsKey($row[0]) | Should -BeFalse -Because "'$($row[0])' 가 두 번 있다"
                $names[$row[0]] = $true
                $hint = $row[$hintIndex]
                if (-not [string]::IsNullOrWhiteSpace($hint)) {
                    $hints.ContainsKey($hint) | Should -BeFalse -Because "원천 힌트 $hint 가 두 번 있다"
                    $hints[$hint] = $true
                }
            }
        }
        $names.Count | Should -BeGreaterThan 15
    }

    It 'npx 외부 스킬 줄은 스킬 칸이 있고, 이름을 적은 줄끼리 같은 스킬을 원하지 않는다' {
        $table = @((Get-MarkdownTables -Path (Join-Path $script:pcSetupDir 'declarations.md')) | Where-Object { $_.Section -ceq '외부 스킬' })[0]
        $method = [Array]::IndexOf($table.Header, '방법')
        $skills = [Array]::IndexOf($table.Header, '스킬')
        $seen = @{}
        foreach ($row in @($table.Rows | Where-Object { $_[$method] -eq 'npx' })) {
            $row[$skills] | Should -Not -BeNullOrEmpty -Because "$($row[0]) 의 스킬 칸"
            if ($row[$skills] -eq '전체') { continue }
            foreach ($name in @($row[$skills] -split ',' | ForEach-Object { $_.Trim() })) {
                $name | Should -Match '^[a-z0-9][a-z0-9-]*$'
                $seen.ContainsKey($name) | Should -BeFalse -Because "$name 이 두 번 있다"
                $seen[$name] = $true
            }
        }
    }

    It 'declarations.md 의 <App> 절에 설치 파일과 조용한 설치 줄이 있다 (공식 배포 앱의 설치 방법은 선언에 고정한다)' -ForEach @(
        @{ App = 'PowerShell 7' }
        @{ App = 'Chrome' }
        @{ App = 'nvm' }
        @{ App = 'RaiDrive' }
        @{ App = 'D2Coding' }
        @{ App = 'Pester' }
    ) {
        $content = Get-Content -LiteralPath (Join-Path $script:pcSetupDir 'declarations.md') -Raw -Encoding UTF8
        $m = [regex]::Match($content, '(?ms)^### ' + [regex]::Escape($App) + '\s*$(.*?)(?=^##|\z)')
        $m.Success | Should -BeTrue -Because "declarations.md 에 '### $App' 절이 있어야 한다"
        $m.Groups[1].Value | Should -Match '(?m)^- 설치 파일: \S'
        $m.Groups[1].Value | Should -Match '(?m)^- 조용한 설치: \S'
    }
}

Describe '스킬 문서' {
    It '<File> 의 상대 링크가 가리키는 파일이 모두 있다' -ForEach @(
        @{ File = '.claude/skills/pc-setup/SKILL.md' }
        @{ File = '.claude/skills/pc-setup/README.md' }
        @{ File = '.claude/skills/pc-setup/declarations.md' }
        @{ File = '.claude/skills/pc-setup/dev-tools.md' }
        @{ File = '.agents/skills/pc-setup/SKILL.md' }
        @{ File = 'README.md' }
    ) {
        $path = Join-Path $script:repoRoot $File
        Test-Path -LiteralPath $path -PathType Leaf | Should -BeTrue
        $problems = Get-RelativeLinkProblems -Path $path
        $problems | Should -BeNullOrEmpty -Because "$File 의 깨진 상대 링크: $($problems -join ', ')"
    }

    It 'Claude Code 용과 Codex·agy 용 SKILL.md 의 name 과 description 이 같다' {
        $heads = foreach ($dir in @('.claude', '.agents')) {
            $lines = @(Get-Content -LiteralPath (Join-Path $script:repoRoot $dir 'skills' 'pc-setup' 'SKILL.md') -Encoding UTF8)
            $lines[0] | Should -Be '---'
            @($lines | Where-Object { $_ -match '^(name|description): ' } | Select-Object -First 2) -join [Environment]::NewLine
        }
        $heads[0] | Should -Match '(?m)^name: pc-setup\s*$'
        $heads[1] | Should -Be $heads[0]
    }
}

Describe 'Declarations.Tests 의 검사 함수' {
    It '깨진 상대 링크와 URL 을 구분한다' {
        $doc = Join-Path $TestDrive 'doc.md'
        Set-Content -LiteralPath (Join-Path $TestDrive 'there.md') -Value 'x' -Encoding UTF8
        Set-Content -LiteralPath $doc -Encoding UTF8 -Value @(
            '[있음](there.md) [없음](missing.md) [절](#anchor) [밖](https://example.com/a)'
        )
        $problems = Get-RelativeLinkProblems -Path $doc
        $problems | Should -Be @('missing.md')
    }

    It '표 두 개를 나눠 읽고, 칸 수가 다른 줄을 그대로 돌려준다' {
        $doc = Join-Path $TestDrive 'tables.md'
        Set-Content -LiteralPath $doc -Encoding UTF8 -Value @(
            '| a | b |'
            '|---|---|'
            '| 1 | |'
            ''
            '| c |'
            '|---|'
            '| 2 | 3 |'
        )
        $tables = Get-MarkdownTables -Path $doc
        $tables.Count | Should -Be 2
        $tables[0].Header | Should -Be @('a', 'b')
        $tables[0].Rows[0] | Should -Be @('1', '')
        $tables[1].Rows[0].Count | Should -Be 2
    }
}
