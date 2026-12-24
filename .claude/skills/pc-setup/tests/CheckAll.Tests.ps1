BeforeAll {
    $script:pcSetupDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path $script:pcSetupDir 'tools' 'check-all.ps1')

    function New-FakeFacts {
        # 모든 선언 항목이 기준을 통과하는 PC 의 사실. 시험마다 필요한 키만 바꾼다.
        param([string]$PcSetupDir)
        $decl = (Read-Declarations -PcSetupDir $PcSetupDir).Rows
        $wingetIds = @($decl['apps'] + $decl['dev-tools'] | Where-Object { $_['원천'] -eq 'winget' } | ForEach-Object { $_['원천 힌트'] })
        $msstoreIds = @($decl['apps'] + $decl['dev-tools'] | Where-Object { $_['원천'] -eq 'winget msstore' } | ForEach-Object { $_['원천 힌트'] })
        $repo = Get-RepoRoot -PcSetupDir $PcSetupDir
        $skillNames = @('alpha', 'beta')
        $installed = @(foreach ($r in @($decl['external-skills'] | Where-Object { $_['방법'] -eq 'npx' })) {
                foreach ($n in $skillNames) {
                    [pscustomobject]@{ name = $n; source = $r['저장소']; agents = @('Claude Code', 'Codex', 'Antigravity CLI') }
                }
            })
        $repos = @{}
        foreach ($r in @($decl['external-skills'] | Where-Object { $_['방법'] -eq 'npx' })) {
            $repos[$r['저장소']] = @{ Ok = $true; Reason = ''; Names = $skillNames }
        }
        $plugins = @($decl['external-skills'] | Where-Object { $_['방법'] -eq 'Claude 플러그인' } | ForEach-Object { @{ Id = $_['플러그인']; Scope = 'user'; Repository = '' } })
        $userPath = @('C:\claude\bin', 'C:\pnpm', 'C:\agy', 'C:\flutter\bin')
        return @{
            RepoRoot                = $repo
            UserPath                = $userPath
            UserEnv                 = @{ ANYTHING_REPO = $repo; PNPM_HOME = 'C:\pnpm' }
            Commands                = @{ nvm = 'C:\nvm\nvm.exe'; node = 'C:\node\node.exe'; pnpm = 'C:\pnpm\pnpm.exe'; npx = 'C:\node\npx.cmd'; scoop = 'C:\scoop\scoop.ps1'; go = 'C:\go\go.exe'; bun = 'C:\bun\bun.exe'; claude = 'C:\claude\bin\claude.exe'; agy = 'C:\agy\agy.exe'; flutter = 'C:\flutter\bin\flutter.bat' }
            Registry                = @{ ExecutionPolicy = 'RemoteSigned'; DeveloperMode = 1; LongPaths = 1; DenyTSConnections = 0; RdpUserAuth = 1; HibernateEnabled = 0; HideFileExt = 0; Hidden = 1; SearchboxTaskbarMode = 1 }
            Power                   = @{ StandbyAc = 0; VideoAc = 900 }
            RdpFirewallEnabled      = @('True', 'True', 'True')
            Winget                  = @{ Ok = $true; Winget = $wingetIds; Msstore = $msstoreIds }
            Programs                = @('Google Chrome', 'RaiDrive Mount', 'CMake', 'DBeaver 25.0', 'Microsoft SQL Server 2019 LocalDB ', 'Microsoft SQL Server 2025 LocalDB ')
            Fonts                   = @(@{ Name = 'D2Coding & D2Coding ligature (TrueType)'; Exists = $true })
            NvmVersion              = '2.0.1'
            NodeVersion             = 'v26.1.0'
            Video                   = @(@{ Name = 'NVIDIA GeForce'; Vendor = 'NVIDIA'; DeviceId = 'PCI\VEN_10DE' })
            DisplayDrivers          = @(@{ DeviceId = 'PCI\VEN_10DE'; Provider = 'NVIDIA' })
            OldGit                  = @{ Folder = $false; PathItem = $false }
            PesterCurrentUserVersions = @('6.0.0')
            Npx                     = @{ Ok = $true; Installed = $installed; Repos = $repos }
            ClaudePlugins           = @(@{ Label = '~/.claude'; Plugins = $plugins })
            ScoopApps               = @('git-filter-repo', 'nano')
            WindowsTerminalPackaged = $true
            PnpmGlobal              = @($decl['dev-tools'] | Where-Object { $_['원천'] -eq 'pnpm' } | ForEach-Object { $_['원천 힌트'] })
            GoBin                   = ''
            WslPackage              = $true
            VirtualMachinePlatform  = $true
            WslDistros              = @('Ubuntu-24.04')
            UnityEditors            = @()
        }
    }

    function Get-ReportFor {
        # 가짜 사실과 가짜 실행기로 보고서를 만든다. -Check 를 부른 인자는 $script:invoked 에 쌓인다.
        param([hashtable]$Facts, [string[]]$Categories, [string]$LinkLine = '그대로', [string]$InstallLine = '그대로', [hashtable]$Choices)
        $script:invoked = [System.Collections.Generic.List[string]]::new()
        $log = $script:invoked
        $decl = (Read-Declarations -PcSetupDir $script:pcSetupDir).Rows
        $link = { param($a) $log.Add("link:$($a.Target)"); $LinkLine }.GetNewClosure()
        $install = { param($p) $log.Add("install:$p"); $InstallLine }.GetNewClosure()
        if (-not $Categories) { $Categories = @($script:CategoryOrder | ForEach-Object { $_.Id }) }
        return Get-CheckReport -Categories $Categories -Declarations $decl -Facts $Facts -PcSetupDir $script:pcSetupDir -LinkConfigInvoker $link -InstallCheckInvoker $install -Choices $Choices
    }

    function Get-Item1 {
        param($Report, [string]$Id)
        foreach ($c in $Report.categories) {
            foreach ($i in $c.items) {
                if ($i.id -eq $Id) { return $i }
            }
        }
        throw "항목 없음: $Id"
    }
}

Describe 'check-all.ps1 선언 읽기' {
    It '표 앞의 절 제목을 Section 으로 붙이고, 칸 전체가 코드 한 조각일 때만 백틱을 뗀다' {
        $rows = Get-DeclarationRows -Lines @(
            '## 가'
            '| 이름 | 힌트 |'
            '|---|---|'
            '| a | ' + [char]96 + 'x.y' + [char]96 + ' |'
            ''
            '## 나'
            '| 이름 | 힌트 |'
            '|---|---|'
            '| b | npm 패키지 ' + [char]96 + 'pnpm' + [char]96 + ' |'
        )
        $rows.Count | Should -Be 2
        $rows[0]['_Section'] | Should -Be '가'
        $rows[0]['힌트'] | Should -Be 'x.y'
        $rows[1]['_Section'] | Should -Be '나'
        $rows[1]['힌트'] | Should -Be ('npm 패키지 ' + [char]96 + 'pnpm' + [char]96)
    }

    It '실제 선언의 모든 줄이 항목 하나가 되고, 항목 id 가 겹치지 않는다' {
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir)
        $decl = (Read-Declarations -PcSetupDir $script:pcSetupDir).Rows
        foreach ($c in $report.categories) {
            if ($c.id -eq 'fixed') { continue }
            @($c.items).Count | Should -Be @($decl[$c.id]).Count
        }
        $ids = @($report.categories | ForEach-Object { $_.items } | ForEach-Object { $_.id })
        @($ids | Sort-Object -Unique).Count | Should -Be $ids.Count
    }

    It '분류 순서는 고정 → Windows 설정 → 앱 → 외부 스킬 → 설정 파일 → 저장소 도구 → 개발툴 이다' {
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir)
        @($report.categories | ForEach-Object { $_.id }) | Should -Be @('fixed', 'windows-settings', 'apps', 'external-skills', 'config-files', 'repo-tools', 'dev-tools')
    }

    It '모든 항목이 정해진 상태 말 가운데 하나이고, 기준을 통과한 PC 에는 수동 확인 항목이 없다' {
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir)
        $allowed = @('그대로', '다름', '할 일', '확인 못 함', '실패', '승격 안에서 확인', '수동 확인')
        foreach ($i in @($report.categories | ForEach-Object { $_.items })) {
            $allowed | Should -Contain $i.status
            $i.status | Should -Not -Be '수동 확인'
        }
    }

    It '같은 사실이면 JSON 이 한 글자도 다르지 않다' {
        $facts = New-FakeFacts -PcSetupDir $script:pcSetupDir
        $a = Get-ReportFor -Facts $facts | ConvertTo-Json -Depth 8
        $b = Get-ReportFor -Facts $facts | ConvertTo-Json -Depth 8
        $a | Should -Be $b
    }

    It 'Invoke-Main 은 쉼표로 나눈 분류에서도 모르는 분류를 찾아 PC 를 읽기 전에 종료 코드 1 을 돌려준다' {
        $r = Invoke-Main -Category @('fixed,nope') -PcSetupDir $script:pcSetupDir
        $r.ExitCode | Should -Be 1
        $r.Error | Should -Match '모르는 분류: nope'
    }

    It 'Invoke-Main 은 모르는 분류를 받으면 PC 를 읽기 전에 종료 코드 1 을 돌려준다' {
        $r = Invoke-Main -Category @('nope') -PcSetupDir $script:pcSetupDir
        $r.ExitCode | Should -Be 1
        $r.Error | Should -Match '모르는 분류: nope'
    }
}

Describe 'check-all.ps1 판정' {
    BeforeEach {
        $script:facts = New-FakeFacts -PcSetupDir $script:pcSetupDir
    }

    It '저장소 폴더는 스킬 폴더가 아니라 git 저장소의 맨 위 폴더다' {
        $root = Get-RepoRoot -PcSetupDir $script:pcSetupDir
        Join-Path $root '.claude' 'skills' 'pc-setup' | Should -Be $script:pcSetupDir
        Test-Path -LiteralPath (Join-Path $root '.git') | Should -BeTrue
        (Get-SetupFacts -Categories 'fixed' -PcSetupDir $script:pcSetupDir -Declarations @{}).RepoRoot | Should -Be $root
    }

    It 'ANYTHING_REPO 가 저장소 폴더와 다르면 다름이다' {
        $script:facts.UserEnv.ANYTHING_REPO = 'C:\elsewhere'
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'fixed') 'fixed/ANYTHING_REPO'
        $i.status | Should -Be '다름'
    }

    It '원격 데스크톱 방화벽 규칙 그룹이 없으면 맞추지 않고 실패다' {
        $script:facts.RdpFirewallEnabled = @()
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'windows-settings') 'windows-settings/원격 데스크톱'
        $i.status | Should -Be '실패'
        $i.elevate | Should -BeTrue
    }

    It '전원의 AC 화면 끄기가 15분이 아니면 다름이다' {
        $script:facts.Power.VideoAc = 600
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'windows-settings') 'windows-settings/전원'
        $i.status | Should -Be '다름'
        $i.detail | Should -Match '600'
    }

    It '모르는 Windows 설정 이름은 수동 확인이다' {
        (Get-WindowsSettingResult -Name '새 설정' -Facts $script:facts)[0] | Should -Be '수동 확인'
    }

    It 'winget 목록에 ID 가 없으면 다름이고, machine 범위 winget 앱은 승격 항목이다' {
        $script:facts.Winget.Winget = @($script:facts.Winget.Winget | Where-Object { $_ -ne '7zip.7zip' })
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/7-Zip'
        $i.status | Should -Be '다름'
        $i.elevate | Should -BeTrue
        $i.source | Should -Be 'winget'
        $i.hint | Should -Be '7zip.7zip'
    }

    It 'winget 목록을 읽지 못하면 winget 앱은 확인 못 함이다' {
        $script:facts.Winget = @{ Ok = $false; Winget = @(); Msstore = @() }
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/Git'
        $i.status | Should -Be '확인 못 함'
    }

    It 'nvm 1.x 는 버전 다름이다' {
        $script:facts.NvmVersion = '1.2.2'
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/nvm'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '버전 다름: 1.2.2 / 2.x'
    }

    It 'Node 가 버전 줄과 다르면 버전 다름이다' {
        $script:facts.NodeVersion = 'v24.3.0'
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/Node'
        $i.detail | Should -Be '버전 다름: v24.3.0 / 26'
    }

    It 'Node 26 이 있어도 nvm 이 없으면 Node 는 다름이다' {
        $script:facts.Commands.nvm = $null
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/Node'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be 'nvm 없음'
    }

    It 'Chrome Beta 만 있으면 Chrome 은 다름이다' {
        $script:facts.Programs = @('Google Chrome Beta')
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/Chrome'
        $i.status | Should -Be '다름'
    }

    It '현재 사용자 범위 Pester 가 <Versions> 이면 <Status> 다' -ForEach @(
        @{ Versions = @(); Status = '다름'; Detail = '설치 안 됨' }
        @{ Versions = @('5.7.1'); Status = '다름'; Detail = '버전 다름: 5.7.1 / 6 이상' }
        @{ Versions = @('5.7.1', '6.0.0'); Status = '그대로'; Detail = '' }
        @{ Versions = @('10.0.1'); Status = '그대로'; Detail = '' }
    ) {
        $script:facts.PesterCurrentUserVersions = $Versions
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/Pester'
        $i.status | Should -Be $Status
        $i.detail | Should -Be $Detail
        $i.elevate | Should -BeFalse
    }

    It 'NVIDIA 장치의 드라이버 제공자가 NVIDIA 가 아니면 할 일이다' {
        $script:facts.DisplayDrivers = @(@{ DeviceId = 'PCI\VEN_10DE'; Provider = 'Microsoft' })
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/NVIDIA 드라이버'
        $i.status | Should -Be '할 일'
    }

    It '옛 Git 이 남아 있으면 Git 결과와 따로 할 일을 붙인다' {
        $script:facts.OldGit.PathItem = $true
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/Git'
        $i.status | Should -Be '그대로'
        $i.todo | Should -Contain '옛 Git 정리(PATH 항목·폴더)'
    }

    It 'npx 스킬 하나에 에이전트가 빠지면 다름이고, 빠진 스킬 이름을 적는다' {
        $script:facts.Npx.Installed = @($script:facts.Npx.Installed | Where-Object { -not ($_.name -eq 'beta' -and $_.source -eq 'mattpocock/skills') }) + @(
            [pscustomobject]@{ name = 'beta'; source = 'mattpocock/skills'; agents = @('Claude Code') })
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/mattpocock skills'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '맞지 않는 스킬 1개: beta'
    }

    It '스킬 목록을 받지 못하면 확인 못 함이다' {
        $script:facts.Npx.Repos['mattpocock/skills'] = @{ Ok = $false; Reason = '시간 초과 (180초)'; Names = @() }
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/mattpocock skills'
        $i.status | Should -Be '확인 못 함'
        $i.detail | Should -Be '시간 초과 (180초)'
    }

    It 'npx 저장소와 같은 저장소의 Claude 플러그인이 있으면 중복 플러그인 할 일을 붙인다' {
        $script:facts.ClaudePlugins[0].Plugins += @{ Id = 'skills@matt'; Scope = 'user'; Repository = 'https://github.com/mattpocock/skills' }
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/mattpocock skills'
        $i.todo | Should -Contain '~/.claude 의 skills@matt 플러그인 제거 (스킬이 두 번 로드됨)'
    }

    It 'Claude 플러그인이 없는 폴더가 있고 claude 명령도 없으면 할 일이다' {
        $script:facts.ClaudePlugins = @(@{ Label = '~/.claude'; Plugins = @() })
        $script:facts.Commands.claude = $null
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/pstack'
        $i.status | Should -Be '할 일'
        $i.detail | Should -Be 'Claude Code 설치 뒤 셋업을 다시 실행'
    }

    It 'Claude 플러그인이 project 범위로만 있으면 다름이고 그 폴더를 적는다' {
        $script:facts.ClaudePlugins += @{ Label = '~/.claude-sub'; Plugins = @(@{ Id = 'pstack@cursor-plugins'; Scope = 'project'; Repository = '' }) }
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/pstack'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '설치 안 된 Claude 폴더: ~/.claude-sub'
    }

    It '설정 파일은 link-config.ps1 -Check 줄로 정하고, 정본은 pc-setup 기준 절대 경로다' {
        $report = Get-ReportFor -Facts $script:facts -Categories 'config-files' -LinkLine '다름: 없음'
        $i = Get-Item1 $report 'config-files/nano'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '다름: 없음'
        $i.mode | Should -Be 'Link'
        $script:invoked.Count | Should -Be 3
    }

    It '거는 방법 칸을 link-config.ps1 -Mode 로 바꾼다' {
        $rows = @(
            [ordered]@{ '설정 파일' = 'a'; '원래 자리' = '~/.a'; '거는 방법' = '링크'; '저장소 정본' = 'config/a' }
            [ordered]@{ '설정 파일' = 'b'; '원래 자리' = '~/.b'; '거는 방법' = '로컬 파일이 include'; '저장소 정본' = 'config/b' }
            [ordered]@{ '설정 파일' = 'c'; '원래 자리' = '~/.c'; '거는 방법' = '로컬 파일에 정본 값을 합침'; '저장소 정본' = 'config/c' }
        )
        $items = Get-ConfigFileItems -Rows $rows -Facts $script:facts -PcSetupDir $script:pcSetupDir -Invoker { '그대로' }
        @($items | ForEach-Object { $_.mode }) | Should -Be @('Link', 'GitInclude', 'JsonMerge')
    }

    It 'Windows Terminal 은 링크가 아니라 로컬 파일에 정본 값을 합친다(JsonMerge)' {
        $report = Get-ReportFor -Facts $script:facts -Categories 'config-files'
        (Get-Item1 $report 'config-files/Windows Terminal').mode | Should -Be 'JsonMerge'
        (Get-Item1 $report 'config-files/nano').mode | Should -Be 'Link'
    }

    It '모르는 거는 방법은 link-config.ps1 을 부르지 않고 확인 못 함이다' {
        $rows = @([ordered]@{ '설정 파일' = 'x'; '원래 자리' = '~/.x'; '거는 방법' = '복사'; '저장소 정본' = 'config/x' })
        $items = Get-ConfigFileItems -Rows $rows -Facts $script:facts -PcSetupDir $script:pcSetupDir -Invoker { throw 'called' }
        $items[0].status | Should -Be '확인 못 함'
        $items[0].detail | Should -Be '모르는 거는 방법: 복사'
    }

    It 'Windows Terminal 이 없으면 링크를 확인하지 않고 할 일이다' {
        $script:facts.WindowsTerminalPackaged = $false
        $script:facts.Winget.Winget = @($script:facts.Winget.Winget | Where-Object { $_ -ne 'Microsoft.WindowsTerminal' })
        $report = Get-ReportFor -Facts $script:facts -Categories 'config-files'
        $i = Get-Item1 $report 'config-files/Windows Terminal'
        $i.status | Should -Be '할 일'
        $i.detail | Should -Be 'Windows Terminal 설치 뒤 셋업을 다시 실행'
        @($script:invoked | Where-Object { $_ -match 'WindowsTerminal' }).Count | Should -Be 0
    }

    It '승격 저장소 도구도 -Check 를 부르고, 줄이 <Line> 이면 <Status> 다' -ForEach @(
        @{ Line = '그대로'; Status = '그대로'; Detail = '' }
        @{ Line = '할 일: env 파일 작성'; Status = '할 일'; Detail = 'env 파일 작성' }
        @{ Line = '다름 (작업 경로 다름)'; Status = '다름'; Detail = '다름 (작업 경로 다름)' }
        @{ Line = '확인 못 함: 관리자 필요'; Status = '승격 안에서 확인'; Detail = '관리자 필요' }
        @{ Line = ''; Status = '승격 안에서 확인'; Detail = 'install.ps1 출력을 읽지 못함' }
    ) {
        $report = Get-ReportFor -Facts $script:facts -Categories 'repo-tools' -InstallLine $Line
        $i = Get-Item1 $report 'repo-tools/rdp-notify'
        $i.status | Should -Be $Status
        $i.detail | Should -Be $Detail
        $i.elevate | Should -BeTrue
        @($script:invoked | Where-Object { $_ -match 'rdp-notify\\install\.ps1$' }).Count | Should -Be 1
    }

    It '일반 권한 저장소 도구의 확인 못 함은 승격 안에서 확인으로 바꾸지 않는다' {
        $report = Get-ReportFor -Facts $script:facts -Categories 'repo-tools' -InstallLine '확인 못 함: 관리자 필요'
        $i = Get-Item1 $report 'repo-tools/agent-rules'
        $i.status | Should -Be '확인 못 함'
        $i.elevate | Should -BeFalse
    }

    It 'install.ps1 -Check 줄을 <Line> → <Status> 로 읽는다' -ForEach @(
        @{ Line = '그대로'; Status = '그대로'; Detail = ''; Todo = @() }
        @{ Line = '다름 (~/.codex/statusline/statusline.py)'; Status = '다름'; Detail = '다름 (~/.codex/statusline/statusline.py)'; Todo = @() }
        @{ Line = '할 일: env 파일 작성'; Status = '할 일'; Detail = 'env 파일 작성'; Todo = @() }
        @{ Line = '다름 (작업) · 할 일: env 파일 작성'; Status = '다름'; Detail = '다름 (작업)'; Todo = @('env 파일 작성') }
        @{ Line = '실패: 권한'; Status = '실패'; Detail = '실패: 권한'; Todo = @() }
        @{ Line = '확인 못 함: 관리자 필요'; Status = '확인 못 함'; Detail = '관리자 필요'; Todo = @() }
        @{ Line = ''; Status = '확인 못 함'; Detail = 'install.ps1 출력을 읽지 못함'; Todo = @() }
    ) {
        $r = ConvertFrom-InstallCheckLine -Line $Line
        $r.Status | Should -Be $Status
        $r.Detail | Should -Be $Detail
        @($r.Todo).Count | Should -Be @($Todo).Count
    }

    It '없는 개발툴은 원천별 틀로 만든 설치 안내를 단 할 일이다' -ForEach @(
        @{ Source = 'winget'; Hint = 'Fork.Fork'; Scope = 'user'; Note = ''; Guide = 'winget install --id Fork.Fork -e --scope user' }
        @{ Source = 'winget'; Hint = 'Paseo.Paseo'; Scope = ''; Note = ''; Guide = 'winget install --id Paseo.Paseo -e' }
        @{ Source = 'winget msstore'; Hint = 'XP8CBJ40XLBWKX'; Scope = ''; Note = ''; Guide = 'winget install --id XP8CBJ40XLBWKX -e --source msstore' }
        @{ Source = 'scoop'; Hint = 'main/nano'; Scope = ''; Note = ''; Guide = 'scoop install main/nano' }
        @{ Source = 'pnpm'; Hint = 'opencode-ai'; Scope = ''; Note = ''; Guide = 'pnpm add -g opencode-ai' }
        @{ Source = 'go'; Hint = 'golang.org/x/tools/gopls'; Scope = ''; Note = ''; Guide = 'go install golang.org/x/tools/gopls@latest' }
        @{ Source = 'winget'; Hint = 'Unity.Unity.2022'; Scope = ''; Note = 'Unity Hub 에서 설치해도 된다'; Guide = 'winget install --id Unity.Unity.2022 -e (Unity Hub 에서 설치해도 된다)' }
        @{ Source = '공식 배포'; Hint = 'x'; Scope = ''; Note = '공식 문서를 본다'; Guide = '공식 문서를 본다' }
    ) {
        Get-DevToolGuide -Source $Source -Hint $Hint -Scope $Scope -Note $Note | Should -Be $Guide
    }

    It '개발툴 항목은 절 제목을 group 으로, 원천·힌트·범위를 함께 낸다' {
        $script:facts.Winget.Winget = @($script:facts.Winget.Winget | Where-Object { $_ -ne 'Fork.Fork' })
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/Fork'
        $i.status | Should -Be '할 일'
        $i.detail | Should -Be 'winget install --id Fork.Fork -e --scope user'
        $i.group | Should -Be 'Git·버전 관리'
        $i.scope | Should -Be 'user'
    }

    It '없는 개발툴에 고르면 실행할 설치 명령을 install 로 낸다' -ForEach @(
        @{ Source = 'winget'; Hint = 'JesseDuffield.lazygit'; Scope = 'user'; Install = 'winget install --id JesseDuffield.lazygit -e --scope user --accept-package-agreements --accept-source-agreements --disable-interactivity' }
        @{ Source = 'winget'; Hint = 'Unity.Unity.2022'; Scope = ''; Install = 'winget install --id Unity.Unity.2022 -e --accept-package-agreements --accept-source-agreements --disable-interactivity' }
        @{ Source = 'winget msstore'; Hint = 'XP8CBJ40XLBWKX'; Scope = ''; Install = 'winget install --id XP8CBJ40XLBWKX -e --source msstore --accept-package-agreements --accept-source-agreements --disable-interactivity' }
        @{ Source = 'scoop'; Hint = 'main/nano'; Scope = ''; Install = 'scoop install main/nano' }
        @{ Source = 'pnpm'; Hint = 'opencode-ai'; Scope = ''; Install = 'pnpm add -g opencode-ai' }
        @{ Source = 'go'; Hint = 'golang.org/x/tools/gopls'; Scope = ''; Install = 'go install golang.org/x/tools/gopls@latest' }
        @{ Source = '공식 배포'; Hint = 'Bun 공식 설치 스크립트'; Scope = ''; Install = '' }
    ) {
        Get-DevToolInstall -Source $Source -Hint $Hint -Scope $Scope | Should -BeExactly $Install
    }

    It 'VS Code·lazygit 이 없으면 둘 다 할 일이고, 설치 명령이 있으며 승격 항목이 아니다' {
        $script:facts.Winget.Winget = @($script:facts.Winget.Winget | Where-Object { $_ -notin @('Microsoft.VisualStudioCode', 'JesseDuffield.lazygit') })
        $script:facts.GoBin = $TestDrive
        foreach ($exe in @('gopls', 'staticcheck', 'buf', 'protoc-gen-go', 'protoc-gen-go-grpc')) {
            Set-Content -LiteralPath (Join-Path $TestDrive "$exe.exe") -Value '' -Encoding UTF8
        }
        $report = Get-ReportFor -Facts $script:facts -Categories 'dev-tools'
        foreach ($id in @('dev-tools/VS Code', 'dev-tools/lazygit')) {
            $i = Get-Item1 $report $id
            $i.status | Should -Be '할 일'
            $i.install | Should -Match '^winget install --id \S+ -e --scope user '
            $i.elevate | Should -BeFalse
        }
        @($report.categories[0].items | Where-Object { $_.status -ne '그대로' }).Count | Should -Be 2
    }

    It 'machine 범위 winget 개발툴은 승격 항목이다' {
        $script:facts.Winget.Winget = @($script:facts.Winget.Winget | Where-Object { $_ -ne 'Notepad++.Notepad++' })
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/Notepad++'
        $i.status | Should -Be '할 일'
        $i.elevate | Should -BeTrue
        $i.install | Should -Match '--scope machine'
    }

    It '공식 배포 개발툴은 없어도 설치 명령이 비어 있다 (셋업이 설치하지 않는다)' {
        $script:facts.Commands.bun = $null
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/Bun'
        $i.status | Should -Be '할 일'
        $i.install | Should -BeExactly ''
        $i.detail | Should -Match 'Bun 공식 문서'
    }

    It 'scoop 이 없으면 scoop 개발툴은 설치 명령이 비고, scoop 을 먼저 설치하라는 할 일이다' {
        $script:facts.Commands.scoop = $null
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/nano'
        $i.status | Should -Be '할 일'
        $i.detail | Should -BeExactly 'scoop 을 먼저 설치한 뒤 scoop install main/nano'
        $i.install | Should -BeExactly ''
    }

    It '설치된 개발툴은 설치 명령이 비어 있다' {
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/Fork'
        $i.status | Should -Be '그대로'
        $i.install | Should -BeExactly ''
    }

    It 'Unity 에디터는 winget 에 없어도 Hub 설치 폴더에 그 버전 줄 폴더가 있으면 그대로다' {
        $script:facts.Winget.Winget = @($script:facts.Winget.Winget | Where-Object { $_ -ne 'Unity.Unity.2022' })
        $script:facts.UnityEditors = @('2022.3.10f1')
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/Unity 2022 에디터'
        $i.status | Should -Be '그대로'
    }

    It 'Claude Code 폴더가 사용자 PATH 맨 앞이 아니면 -Prepend 할 일이다' {
        $script:facts.UserPath = @('C:\pnpm', 'C:\claude\bin')
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/Claude Code'
        $i.status | Should -Be '할 일'
        $i.detail | Should -Be 'pwsh -NoProfile -File tools/add-user-path.ps1 -Entry C:\claude\bin -Prepend'
    }

    It 'WSL 패키지는 있고 VirtualMachinePlatform 이 꺼져 있으면 할 일: 재부팅 이다' {
        $script:facts.VirtualMachinePlatform = $false
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/WSL'
        $i.status | Should -Be '할 일'
        $i.detail | Should -Be '재부팅'
    }
}

Describe 'check-all.ps1 skills 목록 읽기' {
    It "'Found N skills' 의 N 과 뽑은 이름 수가 같을 때만 Ok 다" {
        $out = "◇  Found 2 skills" + [Environment]::NewLine + "│    alpha" + [Environment]::NewLine + "│      설명" + [Environment]::NewLine + "│    beta"
        $r = ConvertFrom-SkillsListOutput -Result @{ ExitCode = 0; Output = $out; TimedOut = $false; NotFound = $false }
        $r.Ok | Should -BeTrue
        $r.Names | Should -Be @('alpha', 'beta')

        $bad = ConvertFrom-SkillsListOutput -Result @{ ExitCode = 0; Output = ($out -replace 'Found 2', 'Found 3'); TimedOut = $false; NotFound = $false }
        $bad.Ok | Should -BeFalse
        $bad.Reason | Should -Be '스킬 목록을 읽지 못함'
    }

    It 'npx 가 없거나 시간을 넘기면 정해진 까닭을 낸다' {
        (ConvertFrom-SkillsListOutput -Result @{ NotFound = $true; TimedOut = $false }).Reason | Should -Be 'npx 없음'
        (ConvertFrom-SkillsListOutput -Result @{ NotFound = $false; TimedOut = $true }).Reason | Should -Match '^시간 초과'
    }
}

Describe 'check-all.ps1 PC 로컬 선택 파일' {
    BeforeAll {
        function Write-ChoicesFile {
            param([string]$Text)
            $path = Join-Path $TestDrive 'choices.json'
            [System.IO.File]::WriteAllText($path, $Text, [System.Text.UTF8Encoding]::new($false))
            return $path
        }
    }

    It '파일이 없으면 오류 없이 빈 선택이다' {
        $c = Read-Choices -Path (Join-Path $TestDrive 'nope\choices.json')
        $c.Error | Should -Be ''
        @($c.skip).Count | Should -Be 0
        @($c.keep).Count | Should -Be 0
        @($c.install).Count | Should -Be 0
    }

    It '목록을 파일 순서대로 읽는다' {
        $c = Read-Choices -Path (Write-ChoicesFile '{"skip":["apps/Discord","apps/iCloud"],"keep":["apps/nvm"]}')
        $c.Error | Should -Be ''
        $c.skip | Should -Be @('apps/Discord', 'apps/iCloud')
        $c.keep | Should -Be @('apps/nvm')
        @($c.install).Count | Should -Be 0
    }

    It '<Text> 는 Error 를 채우고 빈 선택으로 둔다' -ForEach @(
        @{ Text = '{not json' }
        @{ Text = '[1]' }
        @{ Text = '{"skip":"apps/Discord"}' }
        @{ Text = '{"skip":[1]}' }
    ) {
        param($Text)
        $c = Read-Choices -Path (Write-ChoicesFile $Text)
        $c.Error | Should -Not -BeNullOrEmpty
        @($c.skip).Count | Should -Be 0
    }

    It '선언 id 는 고정 항목과 선언 표 첫 칸으로 만들고, 보고서의 id 와 같다' {
        $decl = (Read-Declarations -PcSetupDir $script:pcSetupDir).Rows
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir)
        $reportIds = @($report.categories | ForEach-Object { $_.items } | ForEach-Object { $_.id })
        $ids = Get-DeclaredItemIds -Declarations $decl
        $ids | Should -Be $reportIds
    }

    It '선택을 항목의 choice 로 붙이고, status 는 바꾸지 않는다' {
        $facts = New-FakeFacts -PcSetupDir $script:pcSetupDir
        $facts.NvmVersion = '1.2.2'
        $plain = Get-ReportFor -Facts $facts
        $choices = @{ Path = 'C:\x\choices.json'; Error = ''; skip = @('windows-settings/개발자 모드', 'dev-tools/Fork'); keep = @('apps/nvm'); install = @('dev-tools/VS Code') }
        $report = Get-ReportFor -Facts $facts -Choices $choices
        (Get-Item1 $report 'windows-settings/개발자 모드').choice | Should -Be 'skip'
        (Get-Item1 $report 'dev-tools/Fork').choice | Should -Be 'skip'
        (Get-Item1 $report 'apps/nvm').choice | Should -Be 'keep'
        (Get-Item1 $report 'dev-tools/VS Code').choice | Should -Be 'install'
        (Get-Item1 $report 'apps/Git').choice | Should -Be ''
        (Get-Item1 $report 'apps/nvm').status | Should -Be (Get-Item1 $plain 'apps/nvm').status
        $report.choices.path | Should -Be 'C:\x\choices.json'
        @($report.choices.ignored).Count | Should -Be 0
    }

    It '선언에 없는 id, 그 선택을 둘 수 없는 분류의 id, 두 번째로 나온 id 는 쓰지 않고 ignored 에 알린다' {
        $choices = @{ Path = ''; Error = ''; skip = @('apps/없는 앱', 'fixed/ANYTHING_REPO', 'apps/Discord'); keep = @('dev-tools/Fork', 'apps/Discord'); install = @('apps/nvm') }
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir) -Choices $choices
        $report.choices.ignored | Should -Be @('skip: apps/없는 앱', 'skip: fixed/ANYTHING_REPO', 'keep: dev-tools/Fork', 'keep: apps/Discord', 'install: apps/nvm')
        (Get-Item1 $report 'apps/Discord').choice | Should -Be 'skip'
        (Get-Item1 $report 'dev-tools/Fork').choice | Should -Be ''
        (Get-Item1 $report 'fixed/ANYTHING_REPO').choice | Should -Be ''
    }

    It '-Category 로 고른 분류 밖의 선택도 ignored 에 넣지 않는다' {
        $choices = @{ Path = ''; Error = ''; skip = @('dev-tools/Fork') }
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir) -Categories 'apps' -Choices $choices
        @($report.choices.ignored).Count | Should -Be 0
    }

    It '선택 파일을 읽지 못했으면 error 를 알리고 선택을 쓰지 않는다' {
        $choices = Read-Choices -Path (Write-ChoicesFile '{not json')
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir) -Choices $choices
        $report.choices.error | Should -Not -BeNullOrEmpty
        @($report.categories | ForEach-Object { $_.items } | Where-Object { $_.choice }).Count | Should -Be 0
    }

    It '같은 사실과 같은 선택이면 JSON 이 한 글자도 다르지 않다' {
        $facts = New-FakeFacts -PcSetupDir $script:pcSetupDir
        $choices = @{ Path = 'C:\x\choices.json'; Error = ''; skip = @('apps/Discord', 'apps/없는 앱') }
        $a = Get-ReportFor -Facts $facts -Choices $choices | ConvertTo-Json -Depth 8
        $b = Get-ReportFor -Facts $facts -Choices $choices | ConvertTo-Json -Depth 8
        $a | Should -Be $b
    }
}
