BeforeAll {
    $script:pcSetupDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path $script:pcSetupDir 'tools' 'check-all.ps1')

    function New-FakeFacts {
        # 모든 선언 항목이 기준을 통과하는 PC 의 사실. 시험마다 필요한 키만 바꾼다.
        param([string]$PcSetupDir)
        $decl = (Read-Declarations -PcSetupDir $PcSetupDir).Rows
        $wingetIds = @($decl['apps'] + $decl['dev-tools'] | Where-Object { $_['원천'] -eq 'winget' } | ForEach-Object { $_['원천 힌트'] })
        $msstoreIds = @($decl['apps'] | Where-Object { $_['원천'] -eq 'winget msstore' } | ForEach-Object { $_['원천 힌트'] })
        $repo = Get-RepoRoot -PcSetupDir $PcSetupDir
        # '전체' 줄의 저장소는 alpha·beta 를 낸다고 본다. Codex 가 없는 줄은 -a antigravity 로 설치한 모양이다.
        $agentsRoot = 'C:\home\.agents\skills'
        $antigravityRoot = 'C:\home\.gemini\config\skills'
        $repos = @{}
        $links = @{}
        $installed = @(foreach ($r in @($decl['external-skills'] | Where-Object { $_['방법'] -eq 'npx' })) {
                if (Test-AllSkills $r) {
                    $names = @('alpha', 'beta')
                    $repos[$r['저장소']] = @{ Ok = $true; Reason = ''; Names = $names }
                } else {
                    $names = Get-DeclaredSkillNames $r
                }
                if ((Get-RowAgents $r) -notcontains 'Codex') {
                    foreach ($n in $names) {
                        [pscustomobject]@{ name = $n; path = "$antigravityRoot\$n"; source = $r['저장소']; agents = @('Antigravity') }
                    }
                    continue
                }
                foreach ($n in $names) {
                    $links[$n] = "$agentsRoot\$n"
                    [pscustomobject]@{ name = $n; path = "$agentsRoot\$n"; source = $r['저장소']; agents = @('Claude Code', 'Codex', 'Antigravity CLI') }
                }
            })
        $plugins = @($decl['external-skills'] | Where-Object { $_['방법'] -eq 'Claude 플러그인' } | ForEach-Object { @{ Id = $_['플러그인']; Scope = 'user'; Repository = '' } })
        $pwshDir = 'C:\home\AppData\Local\Programs\PowerShell\7'
        $windowsAppsDir = 'C:\home\AppData\Local\Microsoft\WindowsApps'
        $userPath = @('C:\claude\bin', $pwshDir, 'C:\agy', $windowsAppsDir)
        return @{
            RepoRoot                = $repo
            UserPath                = $userPath
            UserEnv                 = @{ ANYTHING_REPO = $repo }
            Commands                = @{ nvm = 'C:\nvm\nvm.exe'; node = 'C:\node\node.exe'; npx = 'C:\node\npx.cmd'; claude = 'C:\claude\bin\claude.exe'; agy = 'C:\agy\agy.exe'; codex = 'C:\codex\codex.exe' }
            Registry                = @{ ExecutionPolicy = 'RemoteSigned'; DeveloperMode = 1; LongPaths = 1; DenyTSConnections = 0; RdpUserAuth = 1; HibernateEnabled = 0; HideFileExt = 0; Hidden = 1; SearchboxTaskbarMode = 1 }
            Power                   = @{ StandbyAc = 0; VideoAc = 900 }
            RdpFirewallEnabled      = @('True', 'True', 'True')
            Winget                  = @{ Ok = $true; Winget = $wingetIds; Msstore = $msstoreIds }
            Programs                = @('Google Chrome', 'RaiDrive Mount')
            Fonts                   = @(@{ Name = 'D2Coding & D2Coding ligature (TrueType)'; Exists = $true })
            NvmVersion              = '2.0.1'
            NodeVersion             = 'v26.1.0'
            Video                   = @(@{ Name = 'NVIDIA GeForce'; Vendor = 'NVIDIA'; DeviceId = 'PCI\VEN_10DE' })
            DisplayDrivers          = @(@{ DeviceId = 'PCI\VEN_10DE'; Provider = 'NVIDIA' })
            PowerShell7             = @{ TargetDir = $pwshDir; WindowsAppsDir = $windowsAppsDir; StandaloneExe = $true; ResolvedPath = "$pwshDir\pwsh.exe"; AppxPackages = @() }
            OldGit                  = @{ Folder = $false; PathItem = $false }
            PesterCurrentUserVersions = @('6.0.0')
            Npx                     = @{ Ok = $true; Installed = $installed; Repos = $repos }
            ClaudePlugins           = @(@{ Label = '~/.claude'; Plugins = $plugins })
            SkillFolders            = @(@{ Label = '~/.claude-sub'; Path = 'C:\home\.claude-sub\skills'; Links = $links })
            AgentsSkillsRoot        = $agentsRoot
            AntigravitySkillNames   = @('alpha', 'beta')
        }
    }

    function Get-ReportFor {
        # 가짜 사실과 가짜 실행기로 보고서를 만든다. -Check 를 부른 인자는 $script:invoked 에 쌓인다.
        param([hashtable]$Facts, [string[]]$Categories, [string]$LinkLine = '그대로', [hashtable]$Choices)
        $script:invoked = [System.Collections.Generic.List[string]]::new()
        $log = $script:invoked
        $decl = (Read-Declarations -PcSetupDir $script:pcSetupDir).Rows
        $link = { param($a) $log.Add("link:$($a.Target)"); $LinkLine }.GetNewClosure()
        if (-not $Categories) { $Categories = @($script:CategoryOrder | ForEach-Object { $_.Id }) }
        return Get-CheckReport -Categories $Categories -Declarations $decl -Facts $Facts -PcSetupDir $script:pcSetupDir -LinkConfigInvoker $link -Choices $Choices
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

    It '분류마다 declarations.md 의 자기 절만 읽고, 절이 없으면 그 이름을 Missing 에 담는다' {
        $decl = Read-Declarations -PcSetupDir $script:pcSetupDir
        $decl.Missing | Should -BeNullOrEmpty
        @($decl.Rows['windows-settings'])[0].Keys | Should -Contain '원하는 상태'
        @($decl.Rows['apps'] | Where-Object { $_['_Section'] -ne '앱' }).Count | Should -Be 0
        @($decl.Rows['config-files'])[0].Keys | Should -Contain '거는 방법'

        $text = Get-Content -LiteralPath (Join-Path $script:pcSetupDir 'declarations.md') -Raw -Encoding UTF8
        Set-Content -LiteralPath (Join-Path $TestDrive 'declarations.md') -Encoding UTF8 -Value ($text -replace '(?m)^## 외부 스킬', '## 다른 이름')
        (Read-Declarations -PcSetupDir $TestDrive).Missing | Should -Be 'declarations.md 「외부 스킬」'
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

    It '분류 순서는 고정 → Windows 설정 → 앱 → 외부 스킬 → 설정 파일 → 개발툴 이다' {
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir)
        @($report.categories | ForEach-Object { $_.id }) | Should -Be @('fixed', 'windows-settings', 'apps', 'external-skills', 'config-files', 'dev-tools')
    }

    It '모든 항목이 정해진 상태 말 가운데 하나이고, 기준을 통과한 PC 에는 수동 확인 항목이 없다' {
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir)
        $allowed = @('그대로', '다름', '할 일', '확인 못 함', '실패', '수동 확인')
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

    It '글꼴은 현재 사용자용과 모든 사용자용을 모두 읽는다' {
        Mock Get-ItemProperty { [pscustomobject]@{ 'User (TrueType)' = 'u.ttf' } } -ParameterFilter { $LiteralPath -like 'HKCU:*Fonts' }
        Mock Get-ItemProperty { [pscustomobject]@{ 'D2Coding (TrueType)' = 'd.ttc' } } -ParameterFilter { $LiteralPath -like 'HKLM:*Fonts' }
        Mock Test-Path { @($LiteralPath)[0] -eq (Join-Path $env:SystemRoot 'Fonts\d.ttc') }
        $fonts = Get-InstalledFonts
        @($fonts | ForEach-Object { $_.Name }) | Should -Be @('User (TrueType)', 'D2Coding (TrueType)')
        @($fonts | ForEach-Object { $_.Exists }) | Should -Be @($false, $true)
    }

    It 'PowerShell 7 이 아예 없으면 설치 안 됨이다' {
        $script:facts.PowerShell7.StandaloneExe = $false
        $script:facts.PowerShell7.ResolvedPath = $null
        $script:facts.PowerShell7.AppxPackages = @()
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/PowerShell 7'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '설치 안 됨'
        $i.elevate | Should -BeFalse
    }

    It 'PowerShell 7 MSIX 패키지가 남아 있으면 다름이고 제거 필요를 알린다' {
        $script:facts.PowerShell7.AppxPackages = @('Microsoft.PowerShell_7.7.1.0_x64__8wekyb3d8bbwe')
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/PowerShell 7'
        $i.status | Should -Be '다름'
        $i.detail | Should -Match 'MSIX 패키지 설치됨'
    }

    It 'PowerShell 7 이 사용자 PATH 에서 WindowsApps 뒤에 있거나 없으면 다름이다' {
        $pwshDir = $script:facts.PowerShell7.TargetDir
        $appsDir = $script:facts.PowerShell7.WindowsAppsDir
        $script:facts.UserPath = @('C:\claude\bin', $appsDir, $pwshDir)
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/PowerShell 7'
        $i.status | Should -Be '다름'
        $i.detail | Should -Match 'WindowsApps 뒤'

        $script:facts.UserPath = @('C:\claude\bin', $appsDir)
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/PowerShell 7'
        $i.status | Should -Be '다름'
        $i.detail | Should -Match '사용자 PATH 에'
    }

    It 'PowerShell 7 실행 경로가 독립 ZIP 이 아닌 WindowsApps 로 잡히면 다름이다' {
        $script:facts.PowerShell7.ResolvedPath = "$($script:facts.PowerShell7.WindowsAppsDir)\pwsh.exe"
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'apps') 'apps/PowerShell 7'
        $i.status | Should -Be '다름'
        $i.detail | Should -Match 'pwsh 경로가 다름'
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

    It 'npx 스킬이 없거나, Claude Code 에 없거나, ~/.agents/skills 밖에 있거나, 다른 저장소 것이면 다름이고 이름을 적는다' {
        $mine = @{}
        foreach ($e in @($script:facts.Npx.Installed | Where-Object { $_.source -eq 'mattpocock/skills' })) { $mine[$e.name] = $e }
        $script:facts.Npx.Installed = @($script:facts.Npx.Installed | Where-Object { $_ -ne $mine['grilling'] })
        $mine['grill-me'].agents = @('Codex', 'Antigravity CLI')
        $mine['research'].path = 'C:\home\.claude\skills\research'
        $mine['prototype'].source = 'someone/else'
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/mattpocock skills'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '맞지 않는 스킬 4개: grill-me, grilling, prototype, research'
    }

    It 'Codex·agy 폴더가 없어 목록에 그 에이전트가 나오지 않아도 ~/.agents/skills 에 있으면 그대로다' {
        foreach ($e in @($script:facts.Npx.Installed | Where-Object { $_.source -in @('mattpocock/skills', 'backnotprop/pstack') })) { $e.agents = @('Claude Code') }
        $report = Get-ReportFor -Facts $script:facts -Categories 'external-skills'
        (Get-Item1 $report 'external-skills/mattpocock skills').status | Should -Be '그대로'
        (Get-Item1 $report 'external-skills/pstack').status | Should -Be '그대로'
    }

    It 'Codex 가 없는 Antigravity CLI 줄은 ~/.gemini/config/skills 에 있으면 그대로다 (목록의 agents 가 <Agents>, path 가 <Path>)' -ForEach @(
        @{ Agents = @('Antigravity'); Path = 'C:\home\.gemini\config\skills\alpha' }
        @{ Agents = @(); Path = 'C:\home\.gemini\config\skills\alpha' }
        @{ Agents = @('Antigravity', 'Codex', 'Gemini CLI'); Path = 'C:\home\.agents\skills\alpha' }
    ) {
        $e = @($script:facts.Npx.Installed | Where-Object { $_.source -eq 'epoko77-ai/im-not-ai' -and $_.name -eq 'alpha' })[0]
        $e.agents = $Agents
        $e.path = $Path
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/im-not-ai (Antigravity)'
        $i.status | Should -Be '그대로'
        $i.detail | Should -Be ''
    }

    It 'Codex 가 없는 Antigravity CLI 줄은 스킬이 다른 자리에만 있거나 다른 저장소 것이면 다름이고 이름을 적는다' {
        $mine = @{}
        foreach ($e in @($script:facts.Npx.Installed | Where-Object { $_.source -eq 'epoko77-ai/im-not-ai' })) { $mine[$e.name] = $e }
        $mine['alpha'].path = 'C:\home\.agents\skills\alpha'
        $mine['alpha'].agents = @('Antigravity CLI', 'Gemini CLI')
        $script:facts.AntigravitySkillNames = @('beta')
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/im-not-ai (Antigravity)'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '맞지 않는 스킬 1개: alpha'

        $mine['beta'].source = 'someone/else'
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/im-not-ai (Antigravity)'
        $i.detail | Should -Be '맞지 않는 스킬 2개: alpha, beta'
    }

    It '서브 Claude 폴더에 연결이 없거나 다른 것이 있으면 다름이고 폴더와 이름을 적는다' {
        $script:facts.SkillFolders[0].Links.Remove('grilling')
        $script:facts.SkillFolders[0].Links['wayfinder'] = ''
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/mattpocock skills'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '~/.claude-sub 에 연결 안 된 스킬 1개: grilling / ~/.claude-sub 에 이름이 같은 다른 스킬 1개: wayfinder'
    }

    It '서브 Claude 폴더가 없는 PC 도 그대로다' {
        $script:facts.SkillFolders = @()
        (Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/pstack').status | Should -Be '그대로'
    }

    It 'npx 줄의 플러그인 칸에 적은 플러그인이 있으면 제거 할 일을 붙인다' {
        $script:facts.ClaudePlugins[0].Plugins += @{ Id = 'pstack@cursor-plugins'; Scope = 'user'; Repository = '' }
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/pstack'
        $i.status | Should -Be '그대로'
        $i.todo | Should -Be @('~/.claude 의 pstack@cursor-plugins 플러그인 제거 (스킬이 두 번 로드됨)')
    }

    It '스킬 목록을 받지 못하면 확인 못 함이다' {
        $script:facts.Npx.Repos['backnotprop/pstack'] = @{ Ok = $false; Reason = '시간 초과 (180초)'; Names = @() }
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/pstack'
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
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/fluent-korean'
        $i.status | Should -Be '할 일'
        $i.detail | Should -Be 'Claude Code 설치 뒤 셋업을 다시 실행'
    }

    It 'Claude 플러그인이 project 범위로만 있으면 다름이고 그 폴더를 적는다' {
        $script:facts.ClaudePlugins += @{ Label = '~/.claude-sub'; Plugins = @(@{ Id = 'fluent-korean@fluent-korean'; Scope = 'project'; Repository = '' }) }
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'external-skills') 'external-skills/fluent-korean'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '설치 안 된 Claude 폴더: ~/.claude-sub'
    }

    It '설정 파일은 link-config.ps1 -Check 줄로 정하고, 정본은 pc-setup 기준 절대 경로다' {
        $report = Get-ReportFor -Facts $script:facts -Categories 'config-files' -LinkLine '다름: 없음'
        $i = Get-Item1 $report 'config-files/git 사용자 설정'
        $i.status | Should -Be '다름'
        $i.detail | Should -Be '다름: 없음'
        $i.mode | Should -Be 'GitInclude'
        $script:invoked.Count | Should -Be 1
    }

    It '거는 방법 칸을 link-config.ps1 -Mode 로 바꾼다' {
        $rows = @(
            [ordered]@{ '설정 파일' = 'b'; '원래 자리' = '~/.b'; '거는 방법' = '로컬 파일이 include'; '저장소 정본' = 'config/b' }
        )
        $items = Get-ConfigFileItems -Rows $rows -PcSetupDir $script:pcSetupDir -Invoker { '그대로' }
        @($items | ForEach-Object { $_.mode }) | Should -Be @('GitInclude')
    }

    It '모르는 거는 방법은 link-config.ps1 을 부르지 않고 확인 못 함이다' {
        $rows = @([ordered]@{ '설정 파일' = 'x'; '원래 자리' = '~/.x'; '거는 방법' = '복사'; '저장소 정본' = 'config/x' })
        $items = Get-ConfigFileItems -Rows $rows -PcSetupDir $script:pcSetupDir -Invoker { throw 'called' }
        $items[0].status | Should -Be '확인 못 함'
        $items[0].detail | Should -Be '모르는 거는 방법: 복사'
    }

    It '없는 winget 개발툴은 설치 안내와 고르면 실행할 설치 명령을 단 할 일이다' {
        $script:facts.Winget.Winget = @($script:facts.Winget.Winget | Where-Object { $_ -notin @('Gitleaks.Gitleaks', 'GitHub.cli') })
        $report = Get-ReportFor -Facts $script:facts -Categories 'dev-tools'
        $i = Get-Item1 $report 'dev-tools/Gitleaks'
        $i.status | Should -Be '할 일'
        $i.detail | Should -BeExactly 'winget install --id Gitleaks.Gitleaks -e --scope user'
        $i.install | Should -BeExactly 'winget install --id Gitleaks.Gitleaks -e --scope user --accept-package-agreements --accept-source-agreements --disable-interactivity'
        $i.group | Should -Be 'GitHub'
        $i.scope | Should -Be 'user'
        $i.elevate | Should -BeFalse
        (Get-Item1 $report 'dev-tools/GitHub CLI').elevate | Should -BeTrue
        @($report.categories[0].items | Where-Object { $_.status -ne '그대로' }).Count | Should -Be 2
    }

    It 'winget 목록을 읽지 못하면 winget 개발툴은 확인 못 함이다' {
        $script:facts.Winget = @{ Ok = $false; Winget = @(); Msstore = @() }
        (Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/Orca').status | Should -Be '확인 못 함'
    }

    It '공식 배포 <Name> 은 명령이 없으면 설치 안내만 있고 설치 명령은 비어 있다 (셋업이 설치하지 않는다)' -ForEach @(
        @{ Name = 'Claude Code'; Command = 'claude' }
        @{ Name = 'agy'; Command = 'agy' }
        @{ Name = 'Codex CLI'; Command = 'codex' }
    ) {
        $script:facts.Commands[$Command] = $null
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') "dev-tools/$Name"
        $i.status | Should -Be '할 일'
        $i.install | Should -BeExactly ''
        $i.detail | Should -Match '공식 문서'
    }

    It '모르는 개발툴은 수동 확인이다' -ForEach @(
        @{ Source = 'scoop' }
        @{ Source = '공식 배포' }
    ) {
        $row = [ordered]@{ '개발툴' = '새 도구'; '원천' = $Source; '원천 힌트' = 'x'; '범위' = ''; '설치 안내' = '' }
        (Get-DevToolResult -Row $row -Facts $script:facts)[0] | Should -Be '수동 확인'
    }

    It '설치된 개발툴은 설치 명령이 비어 있다' {
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/Orca'
        $i.status | Should -Be '그대로'
        $i.install | Should -BeExactly ''
    }

    It 'Claude Code 폴더가 사용자 PATH 맨 앞이 아니면 -Prepend 할 일이다' {
        $script:facts.UserPath = @('C:\first', 'C:\claude\bin')
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/Claude Code'
        $i.status | Should -Be '할 일'
        $i.detail | Should -Be 'pwsh -NoProfile -File tools/add-user-path.ps1 -Entry C:\claude\bin -Prepend'
    }

    It 'agy 폴더가 사용자 PATH 에 없으면 PATH 를 넣는 할 일이다' {
        $script:facts.UserPath = @('C:\claude\bin')
        $i = Get-Item1 (Get-ReportFor -Facts $script:facts -Categories 'dev-tools') 'dev-tools/agy'
        $i.status | Should -Be '할 일'
        $i.detail | Should -Be 'pwsh -NoProfile -File tools/add-user-path.ps1 -Entry C:\agy'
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

Describe 'check-all.ps1 외부 스킬 사실 수집' {
    It 'skills CLI 는 CLAUDE_CONFIG_DIR 를 빼고 부른다' {
        Mock Invoke-External { @{ ExitCode = 0; Output = '[]'; TimedOut = $false; NotFound = $false } }
        Invoke-SkillsCli -Arguments @('list', '-g') | Out-Null
        Should -Invoke Invoke-External -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'npx' -and ($Arguments -join ' ') -eq '-y skills list -g' -and $RemoveEnv -contains 'CLAUDE_CONFIG_DIR' }
    }

    It 'Invoke-External 은 RemoveEnv 의 환경 변수만 자식에게서 뺀다' {
        $env:PC_SETUP_TEST_GONE = 'gone'
        $env:PC_SETUP_TEST_KEPT = 'kept'
        try {
            $r = Invoke-External -FilePath 'pwsh' -Arguments @('-NoProfile', '-Command', '"[$env:PC_SETUP_TEST_GONE][$env:PC_SETUP_TEST_KEPT]"') -RemoveEnv @('PC_SETUP_TEST_GONE')
            $r.Output.Trim() | Should -Be '[][kept]'
            $env:PC_SETUP_TEST_GONE | Should -Be 'gone'
        } finally {
            Remove-Item Env:PC_SETUP_TEST_GONE, Env:PC_SETUP_TEST_KEPT -ErrorAction SilentlyContinue
        }
    }

    It "저장소의 스킬 목록은 '전체' 줄만 받는다" {
        Mock Get-NpxSkillFacts { @{ Ok = $true; Installed = @(); Repos = @{} } }
        Mock Get-ClaudeFolders { , @() }
        $rows = @(
            [ordered]@{ '방법' = 'npx'; '저장소' = 'a/all'; '스킬' = '전체' }
            [ordered]@{ '방법' = 'npx'; '저장소' = 'a/some'; '스킬' = 'x, y' }
            [ordered]@{ '방법' = 'Claude 플러그인'; '저장소' = 'a/plugin'; '스킬' = '' }
        )
        Get-ExternalSkillFacts -Rows $rows | Out-Null
        Should -Invoke Get-NpxSkillFacts -Times 1 -Exactly -ParameterFilter { ($Repos -join ',') -eq 'a/all' }
    }

    It 'Antigravity 스킬은 SKILL.md 가 든 폴더만 세고, 폴더가 없으면 빈 목록이다' {
        $root = Join-Path (Get-Item -LiteralPath 'TestDrive:/').FullName 'antigravity'
        Mock Get-AntigravitySkillsRoot { $root }
        (Get-AntigravitySkillNames).Count | Should -Be 0
        New-Item -ItemType Directory -Path "$root\alpha", "$root\empty" -Force | Out-Null
        Set-Content -LiteralPath "$root\alpha\SKILL.md" -Value 'alpha'
        Get-AntigravitySkillNames | Should -Be @('alpha')
    }

    It '서브 폴더의 링크는 끝 대상까지 따라가고, ~/.claude 와 skills 전체가 링크인 폴더는 뺀다' {
        $root = Join-Path (Get-Item -LiteralPath 'TestDrive:/').FullName 'links'
        $store = Join-Path $root '.agents\skills'
        foreach ($p in @("$store\direct", "$store\chained", "$root\.claude\skills", "$root\.claude-a\skills\real", "$root\.claude-b", "$root\.claude-c")) {
            New-Item -ItemType Directory -Path $p -Force | Out-Null
        }
        New-Item -ItemType Junction -Path "$root\.claude\skills\chained" -Target "$store\chained" | Out-Null
        New-Item -ItemType Junction -Path "$root\.claude-a\skills\direct" -Target "$store\direct" | Out-Null
        New-Item -ItemType Junction -Path "$root\.claude-a\skills\chained" -Target "$root\.claude\skills\chained" | Out-Null
        New-Item -ItemType Junction -Path "$root\.claude-b\skills" -Target "$root\.claude\skills" | Out-Null

        $folders = @('.claude', '.claude-a', '.claude-b', '.claude-c' | ForEach-Object { @{ Label = "~/$_"; Path = "$root\$_" } })
        $facts = Get-SkillFolderFacts -Folders $folders -HomeDir $root
        @($facts | ForEach-Object { $_.Label }) | Should -Be @('~/.claude-a', '~/.claude-c')
        $facts[0].Links['direct'] | Should -Be "$store\direct"
        $facts[0].Links['chained'] | Should -Be "$store\chained"
        $facts[0].Links['real'] | Should -Be ''
        $facts[1].Links.Count | Should -Be 0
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
        $choices = @{ Path = 'C:\x\choices.json'; Error = ''; skip = @('windows-settings/개발자 모드', 'dev-tools/Gitleaks'); keep = @('apps/nvm'); install = @('dev-tools/Orca') }
        $report = Get-ReportFor -Facts $facts -Choices $choices
        (Get-Item1 $report 'windows-settings/개발자 모드').choice | Should -Be 'skip'
        (Get-Item1 $report 'dev-tools/Gitleaks').choice | Should -Be 'skip'
        (Get-Item1 $report 'apps/nvm').choice | Should -Be 'keep'
        (Get-Item1 $report 'dev-tools/Orca').choice | Should -Be 'install'
        (Get-Item1 $report 'apps/Git').choice | Should -Be ''
        (Get-Item1 $report 'apps/nvm').status | Should -Be (Get-Item1 $plain 'apps/nvm').status
        $report.choices.path | Should -Be 'C:\x\choices.json'
        @($report.choices.ignored).Count | Should -Be 0
    }

    It '선언에 없는 id, 그 선택을 둘 수 없는 분류의 id, 두 번째로 나온 id 는 쓰지 않고 ignored 에 알린다' {
        $choices = @{ Path = ''; Error = ''; skip = @('apps/없는 앱', 'fixed/ANYTHING_REPO', 'apps/Discord'); keep = @('dev-tools/Gitleaks', 'apps/Discord'); install = @('apps/nvm') }
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir) -Choices $choices
        $report.choices.ignored | Should -Be @('skip: apps/없는 앱', 'skip: fixed/ANYTHING_REPO', 'keep: dev-tools/Gitleaks', 'keep: apps/Discord', 'install: apps/nvm')
        (Get-Item1 $report 'apps/Discord').choice | Should -Be 'skip'
        (Get-Item1 $report 'dev-tools/Gitleaks').choice | Should -Be ''
        (Get-Item1 $report 'fixed/ANYTHING_REPO').choice | Should -Be ''
    }

    It '없앤 분류(저장소 도구)의 id 는 ignored 에 알리고 쓰지 않는다' {
        $choices = @{ Path = ''; Error = ''; skip = @('repo-tools/rdp-notify') }
        $report = Get-ReportFor -Facts (New-FakeFacts -PcSetupDir $script:pcSetupDir) -Choices $choices
        $report.choices.error | Should -Be ''
        $report.choices.ignored | Should -Be @('skip: repo-tools/rdp-notify')
    }

    It '-Category 로 고른 분류 밖의 선택도 ignored 에 넣지 않는다' {
        $choices = @{ Path = ''; Error = ''; skip = @('dev-tools/Gitleaks') }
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
