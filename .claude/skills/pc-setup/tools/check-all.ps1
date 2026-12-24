# 선언 표를 읽어 분류별 확인 결과를 JSON 으로 내는 읽기 전용 스크립트.
# 사용: pwsh -NoProfile -File tools/check-all.ps1 [-Category <분류 id>[,<분류 id>...]] [-ChoicesPath <선택 파일>]
#   분류 id: fixed, windows-settings, apps, external-skills, config-files, repo-tools, dev-tools (빼면 전부)
#   -ChoicesPath: PC 로컬 선택 파일 경로. 빼면 ~/.config/pc-setup/choices.json. 항목마다 그 선택을 choice 로 붙인다.
# PC 상태를 바꾸지 않는다. 설정 파일·저장소 도구(승격 도구 포함)는 일반 권한 -Check 로만 부른다.
# 표준 출력에 JSON 하나를 쓴다. 형식은 SETUP.md 「check-all.ps1 출력」에 있다.
# 모르는 분류를 받거나 선언 파일을 읽지 못하면 표준 오류에 까닭을 쓰고 종료 코드 1, 그 밖에는 0 이다.
param(
    [string[]]$Category,
    [string]$ChoicesPath
)

$script:CategoryOrder = @(
    [ordered]@{ Id = 'fixed'; Name = '고정 항목'; File = $null }
    [ordered]@{ Id = 'windows-settings'; Name = 'Windows 설정'; File = 'windows-settings.md' }
    [ordered]@{ Id = 'apps'; Name = '앱'; File = 'apps.md' }
    [ordered]@{ Id = 'external-skills'; Name = '외부 스킬'; File = 'external-skills.md' }
    [ordered]@{ Id = 'config-files'; Name = '설정 파일'; File = 'config-files.md' }
    [ordered]@{ Id = 'repo-tools'; Name = '저장소 도구'; File = 'repo-tools.md' }
    [ordered]@{ Id = 'dev-tools'; Name = '개발툴'; File = 'dev-tools.md' }
)

$script:NpxTimeoutSec = 180

# ---------------------------------------------------------------- 선언 읽기

function Get-MarkdownTables {
    # md 글의 표를 읽는다 → @( @{ Section; Header = [string[]]; Rows = @([string[]], ...) }, ... )
    # 연속한 '|' 줄 묶음 하나가 표 하나다. 둘째 줄(구분 줄)은 건너뛴다. Section 은 표 앞의 마지막 '## ' 제목이다.
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$Lines)

    $tables = [System.Collections.Generic.List[object]]::new()
    $block = [System.Collections.Generic.List[string]]::new()
    $section = ''
    foreach ($line in @($Lines) + @('')) {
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

function Get-DeclarationRows {
    # 선언 md 글의 모든 표 줄을 머리 칸 이름으로 찾는 사전으로 바꾼다 → @( [ordered]@{ <칸>=<값>; _Section=<절> }, ... )
    # 칸 값 전체가 코드 한 조각(`x`)이면 백틱을 뗀다.
    param([Parameter(Mandatory)][AllowEmptyString()][string[]]$Lines)

    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($table in (Get-MarkdownTables -Lines $Lines)) {
        foreach ($row in $table.Rows) {
            $entry = [ordered]@{}
            for ($i = 0; $i -lt $table.Header.Count; $i++) {
                $value = if ($i -lt $row.Count) { $row[$i] } else { '' }
                $value = $value.Trim()
                if ($value -match '^`([^`]*)`$') { $value = $Matches[1] }
                $entry[$table.Header[$i]] = $value
            }
            $entry['_Section'] = $table.Section
            $result.Add($entry)
        }
    }
    return , $result.ToArray()
}

# ---------------------------------------------------------------- 항목

function New-CheckItem {
    # 출력 JSON 의 항목 하나. 키 순서가 출력 순서다.
    param(
        [Parameter(Mandatory)][string]$CategoryId,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Status,
        [string]$Detail = '',
        [bool]$Elevate = $false,
        [string[]]$Todo = @(),
        [System.Collections.IDictionary]$Extra
    )
    $item = [ordered]@{
        id      = "$CategoryId/$Name"
        name    = $Name
        status  = $Status
        detail  = $Detail
        elevate = $Elevate
        todo    = [string[]]@($Todo)
    }
    if ($Extra) {
        foreach ($k in $Extra.Keys) {
            $item[$k] = $Extra[$k]
        }
    }
    return $item
}

function Test-ElevateCell {
    param([string]$Value)
    return ($Value -eq '필요')
}

# ---------------------------------------------------------------- 사실 수집 (PC 를 읽기만 한다)

function Invoke-External {
    # 외부 명령을 시간 제한 안에서 실행한다 → @{ ExitCode; Output; TimedOut; NotFound }
    # 표준 출력과 표준 오류를 UTF-8 로 받아 합친다. 시간을 넘기면 프로세스 트리를 끝낸다.
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$Arguments = @(),
        [int]$TimeoutSec = 60
    )
    $cmd = Get-Command -Name $FilePath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) {
        return @{ ExitCode = $null; Output = ''; TimedOut = $false; NotFound = $true }
    }
    $exe = $cmd.Source
    $argList = @($Arguments)
    if ($exe -match '\.(cmd|bat)$') {
        $argList = @('/d', '/c', $exe) + $argList
        $exe = Join-Path $env:SystemRoot 'System32\cmd.exe'
    }
    $psi = [System.Diagnostics.ProcessStartInfo]::new($exe)
    foreach ($a in $argList) {
        $psi.ArgumentList.Add($a)
    }
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $psi.StandardErrorEncoding = [System.Text.UTF8Encoding]::new($false)
    $psi.Environment['NO_COLOR'] = '1'
    $proc = [System.Diagnostics.Process]::Start($psi)
    $proc.StandardInput.Close()
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
        try { $proc.Kill($true) } catch { }
        return @{ ExitCode = $null; Output = ''; TimedOut = $true; NotFound = $false }
    }
    $proc.WaitForExit()
    return @{ ExitCode = $proc.ExitCode; Output = ($outTask.Result + $errTask.Result); TimedOut = $false; NotFound = $false }
}

function Remove-Ansi {
    param([AllowEmptyString()][string]$Text)
    return ($Text -replace '\x1B\[[0-9;?]*[A-Za-z]', '')
}

function Get-RegistryValue {
    # 레지스트리 값 하나. 없으면 $null.
    param([string]$Path, [string]$Name)
    try {
        $item = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop
        return $item.$Name
    } catch {
        return $null
    }
}

function ConvertTo-NormalPath {
    # 환경 변수를 풀고 끝의 '\' 를 떼어, 경로를 비교할 수 있는 모양으로 만든다.
    param([AllowEmptyString()][AllowNull()][string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return '' }
    return ([Environment]::ExpandEnvironmentVariables($Path.Trim())).TrimEnd('\', '/')
}

function Get-UserPathEntries {
    $raw = [Environment]::GetEnvironmentVariable('Path', 'User')
    return , [string[]]@(($raw -split ';') | Where-Object { $_ -ne '' } | ForEach-Object { ConvertTo-NormalPath $_ })
}

function Get-WingetFacts {
    # winget export 한 번으로 winget·msstore 원천의 설치 ID 를 읽는다 → @{ Ok; Winget = [string[]]; Msstore = [string[]] }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("check-all-winget-{0}.json" -f [guid]::NewGuid().ToString('N'))
    try {
        $r = Invoke-External -FilePath 'winget' -Arguments @('export', '-o', $tmp, '--accept-source-agreements', '--disable-interactivity') -TimeoutSec 180
        if ($r.NotFound -or $r.TimedOut -or -not (Test-Path -LiteralPath $tmp)) {
            return @{ Ok = $false; Winget = @(); Msstore = @() }
        }
        $json = Get-Content -LiteralPath $tmp -Raw -Encoding UTF8 | ConvertFrom-Json
        $winget = [System.Collections.Generic.List[string]]::new()
        $msstore = [System.Collections.Generic.List[string]]::new()
        foreach ($src in @($json.Sources)) {
            $ids = [string[]]@($src.Packages | ForEach-Object { $_.PackageIdentifier })
            if ($src.SourceDetails.Name -eq 'msstore') { $msstore.AddRange($ids) } else { $winget.AddRange($ids) }
        }
        return @{ Ok = $true; Winget = $winget.ToArray(); Msstore = $msstore.ToArray() }
    } catch {
        return @{ Ok = $false; Winget = @(); Msstore = @() }
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

function Get-InstalledProgramNames {
    # Windows 의 설치된 프로그램 목록(HKLM·WOW6432Node·HKCU Uninstall 키)의 DisplayName
    $roots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    )
    $names = foreach ($root in $roots) {
        Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue | ForEach-Object {
            (Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue).DisplayName
        }
    }
    return , [string[]]@($names | Where-Object { $_ } | Sort-Object -Unique)
}

function Get-UserFonts {
    # 현재 사용자 글꼴 → @( @{ Name; Exists } )
    $key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    $fontDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
    $props = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
    if (-not $props) { return , @() }
    $list = foreach ($p in $props.PSObject.Properties) {
        if ($p.Name -like 'PS*') { continue }
        $file = [string]$p.Value
        if (-not [System.IO.Path]::IsPathRooted($file)) { $file = Join-Path $fontDir $file }
        @{ Name = $p.Name; Exists = (Test-Path -LiteralPath $file -PathType Leaf) }
    }
    return , @($list)
}

function Get-CommandPath {
    param([string]$Name)
    $cmd = Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

function Get-FirstLine {
    param([AllowEmptyString()][AllowNull()][string]$Text)
    $line = @((Remove-Ansi $Text) -split "\r?\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' }) | Select-Object -First 1
    if ($null -eq $line) { return '' }
    return $line
}

function Get-ClaudeFolders {
    # Claude 폴더: ~/.claude 와 서브 계정 폴더(../claude-statusline/README.md 기준) → @( @{ Label; Path } )
    $list = [System.Collections.Generic.List[object]]::new()
    $main = Join-Path $HOME '.claude'
    if (Test-Path -LiteralPath $main -PathType Container) { $list.Add(@{ Label = '~/.claude'; Path = $main }) }
    foreach ($d in @(Get-ChildItem -LiteralPath $HOME -Directory -Force -Filter '.claude-*' -ErrorAction SilentlyContinue | Sort-Object Name)) {
        if ((Test-Path -LiteralPath (Join-Path $d.FullName 'settings.json')) -or (Test-Path -LiteralPath (Join-Path $d.FullName '.credentials.json'))) {
            $list.Add(@{ Label = "~/$($d.Name)"; Path = $d.FullName })
        }
    }
    $accounts = Join-Path $HOME '.agent-accounts\claude'
    foreach ($d in @(Get-ChildItem -LiteralPath $accounts -Directory -Force -ErrorAction SilentlyContinue | Sort-Object Name)) {
        $list.Add(@{ Label = "~/.agent-accounts/claude/$($d.Name)"; Path = $d.FullName })
    }
    return , $list.ToArray()
}

function Get-ClaudePluginFacts {
    # Claude 폴더마다 installed_plugins.json 을 읽는다 → @( @{ Label; Plugins = @( @{ Id; Scope; Repository } ) } )
    param([object[]]$Folders)
    $result = foreach ($f in $Folders) {
        $plugins = [System.Collections.Generic.List[object]]::new()
        $file = Join-Path $f.Path 'plugins\installed_plugins.json'
        if (Test-Path -LiteralPath $file) {
            try {
                $json = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
                foreach ($p in @($json.plugins.PSObject.Properties)) {
                    foreach ($entry in @($p.Value)) {
                        $repo = ''
                        if ($entry.installPath) {
                            $pj = Join-Path $entry.installPath '.claude-plugin\plugin.json'
                            if (Test-Path -LiteralPath $pj) {
                                try {
                                    $meta = Get-Content -LiteralPath $pj -Raw -Encoding UTF8 | ConvertFrom-Json
                                    $repo = if ($meta.repository -is [string]) { $meta.repository } elseif ($meta.repository) { [string]$meta.repository.url } else { '' }
                                } catch { }
                            }
                        }
                        $plugins.Add(@{ Id = $p.Name; Scope = [string]$entry.scope; Repository = $repo })
                    }
                }
            } catch { }
        }
        @{ Label = $f.Label; Plugins = $plugins.ToArray() }
    }
    return , @($result)
}

function ConvertFrom-SkillsListOutput {
    # 'skills add <저장소> -l' 출력에서 스킬 이름을 뽑는다. 'Found N skills' 의 N 과 수가 같아야 Ok 다.
    param([hashtable]$Result)
    if ($Result.NotFound) { return @{ Ok = $false; Reason = 'npx 없음'; Names = @() } }
    if ($Result.TimedOut) { return @{ Ok = $false; Reason = "시간 초과 ($($script:NpxTimeoutSec)초)"; Names = @() } }
    if ($Result.ExitCode -ne 0) { return @{ Ok = $false; Reason = '스킬 목록을 받지 못함'; Names = @() } }
    $text = Remove-Ansi $Result.Output
    $found = [regex]::Match($text, 'Found (\d+) skills?')
    $names = @(foreach ($line in ($text -split "\r?\n")) {
            if ($line -match '^│ {4}(\S+)\s*$') { $Matches[1] }
        })
    if (-not $found.Success -or [int]$found.Groups[1].Value -ne $names.Count) {
        return @{ Ok = $false; Reason = '스킬 목록을 읽지 못함'; Names = @() }
    }
    return @{ Ok = $true; Reason = ''; Names = [string[]]$names }
}

function Get-NpxSkillFacts {
    # 전역 설치 목록과, npx 줄의 저장소마다 스킬 이름 목록 → @{ Ok; Installed = @(...); Repos = @{ <저장소> = @{ Ok; Reason; Names } } }
    param([string[]]$Repos)
    $facts = @{ Ok = $false; Installed = @(); Repos = @{} }
    $list = Invoke-External -FilePath 'npx' -Arguments @('-y', 'skills', 'list', '-g', '--json') -TimeoutSec $script:NpxTimeoutSec
    if (-not $list.NotFound -and -not $list.TimedOut -and $list.ExitCode -eq 0) {
        try {
            $text = Remove-Ansi $list.Output
            $start = $text.IndexOf('[')
            if ($start -ge 0) {
                $facts.Installed = @($text.Substring($start) | ConvertFrom-Json)
                $facts.Ok = $true
            }
        } catch { }
    }
    foreach ($repo in $Repos) {
        $r = Invoke-External -FilePath 'npx' -Arguments @('-y', 'skills', 'add', $repo, '-l') -TimeoutSec $script:NpxTimeoutSec
        $facts.Repos[$repo] = ConvertFrom-SkillsListOutput -Result $r
    }
    return $facts
}

function Get-PowerAcIndex {
    # 지금 전원 구성표의 AC 설정 값(초). powercfg 출력의 마지막 두 0x 값이 AC·DC 순서다. 읽지 못하면 $null.
    param([string]$Subgroup, [string]$Setting)
    $r = Invoke-External -FilePath 'powercfg' -Arguments @('/query', 'SCHEME_CURRENT', $Subgroup, $Setting) -TimeoutSec 30
    if ($r.NotFound -or $r.TimedOut -or $r.ExitCode -ne 0) { return $null }
    $hex = @([regex]::Matches($r.Output, ':\s*0x([0-9a-fA-F]+)') | ForEach-Object { $_.Groups[1].Value })
    if ($hex.Count -lt 2) { return $null }
    return [Convert]::ToInt64($hex[$hex.Count - 2], 16)
}

function Get-RepoRoot {
    # 스킬 폴더(<저장소>/.claude/skills/pc-setup)가 든 저장소의 맨 위 폴더
    param([Parameter(Mandatory)][string]$PcSetupDir)
    return (Resolve-Path (Join-Path $PcSetupDir '..' '..' '..')).Path
}

function Get-SetupFacts {
    # 고른 분류에 필요한 사실만 모은다. 판정 함수는 이 사전만 읽는다.
    param(
        [string[]]$Categories,
        [string]$PcSetupDir,
        [hashtable]$Declarations
    )
    $need = { param([string[]]$ids) @($ids | Where-Object { $Categories -contains $_ }).Count -gt 0 }
    $f = @{}

    $f.RepoRoot = Get-RepoRoot -PcSetupDir $PcSetupDir
    $f.UserPath = Get-UserPathEntries
    $f.UserEnv = @{
        ANYTHING_REPO = [Environment]::GetEnvironmentVariable('ANYTHING_REPO', 'User')
        PNPM_HOME     = [Environment]::GetEnvironmentVariable('PNPM_HOME', 'User')
    }
    $f.Commands = @{}
    foreach ($c in @('nvm', 'node', 'pnpm', 'npx', 'scoop', 'go', 'bun', 'claude', 'agy', 'flutter')) {
        $f.Commands[$c] = Get-CommandPath $c
    }

    if (& $need @('windows-settings')) {
        $f.Registry = @{
            ExecutionPolicy      = Get-RegistryValue 'HKCU:\Software\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell' 'ExecutionPolicy'
            DeveloperMode        = Get-RegistryValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' 'AllowDevelopmentWithoutDevLicense'
            LongPaths            = Get-RegistryValue 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled'
            DenyTSConnections    = Get-RegistryValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections'
            RdpUserAuth          = Get-RegistryValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' 'UserAuthentication'
            HibernateEnabled     = Get-RegistryValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'
            HideFileExt          = Get-RegistryValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'HideFileExt'
            Hidden               = Get-RegistryValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'Hidden'
            SearchboxTaskbarMode = Get-RegistryValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode'
        }
        $f.Power = @{
            StandbyAc = Get-PowerAcIndex -Subgroup 'SUB_SLEEP' -Setting 'STANDBYIDLE'
            VideoAc   = Get-PowerAcIndex -Subgroup 'SUB_VIDEO' -Setting 'VIDEOIDLE'
        }
        # 원격 데스크톱 규칙 그룹의 Enabled 값들. 그룹이 없으면 빈 배열이다.
        $f.RdpFirewallEnabled = [string[]]@(Get-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.Enabled })
    }

    if (& $need @('apps', 'dev-tools', 'config-files')) {
        $f.Winget = Get-WingetFacts
    }
    if (& $need @('apps', 'dev-tools')) {
        $f.Programs = Get-InstalledProgramNames
    }
    if (& $need @('apps')) {
        $f.Fonts = Get-UserFonts
        $f.NvmVersion = if ($f.Commands.nvm) { Get-FirstLine (Invoke-External -FilePath 'nvm' -Arguments @('version') -TimeoutSec 30).Output } else { '' }
        $f.NodeVersion = if ($f.Commands.node) { Get-FirstLine (Invoke-External -FilePath 'node' -Arguments @('--version') -TimeoutSec 30).Output } else { '' }
        $f.Video = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object {
                @{ Name = [string]$_.Name; Vendor = [string]$_.AdapterCompatibility; DeviceId = [string]$_.PNPDeviceID }
            })
        $f.DisplayDrivers = @(Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass='DISPLAY'" -ErrorAction SilentlyContinue | ForEach-Object {
                @{ DeviceId = [string]$_.DeviceID; Provider = [string]$_.DriverProviderName }
            })
        $oldGitCmd = ConvertTo-NormalPath (Join-Path $env:LOCALAPPDATA 'Programs\Git\cmd')
        # 현재 사용자 범위 Pester 의 버전 폴더 이름(예: 6.0.0). Windows 에 함께 든 모든 사용자 범위 Pester 는 보지 않는다.
        $docs = [Environment]::GetFolderPath('MyDocuments')
        $f.PesterCurrentUserVersions = [string[]]@(foreach ($m in @('PowerShell\Modules\Pester', 'WindowsPowerShell\Modules\Pester')) {
                Get-ChildItem -LiteralPath (Join-Path $docs $m) -Directory -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -as [version] } | ForEach-Object { $_.Name }
            })
        $f.OldGit = @{
            Folder   = Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Programs\Git')
            PathItem = @($f.UserPath | Where-Object { $_ -ieq $oldGitCmd }).Count -gt 0
        }
    }
    if (& $need @('external-skills')) {
        $repos = [string[]]@($Declarations['external-skills'] | Where-Object { $_['방법'] -eq 'npx' } | ForEach-Object { $_['저장소'] } | Select-Object -Unique)
        $f.Npx = Get-NpxSkillFacts -Repos $repos
        $f.ClaudePlugins = Get-ClaudePluginFacts -Folders (Get-ClaudeFolders)
    }
    if (& $need @('dev-tools', 'config-files')) {
        $scoopRoot = if ($env:SCOOP) { $env:SCOOP } else { Join-Path $HOME 'scoop' }
        $f.ScoopApps = [string[]]@(Get-ChildItem -LiteralPath (Join-Path $scoopRoot 'apps') -Directory -ErrorAction SilentlyContinue |
                Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'current') } | ForEach-Object { $_.Name })
        $f.WindowsTerminalPackaged = Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState') -PathType Container
    }
    if (& $need @('dev-tools')) {
        $f.PnpmGlobal = [string[]]@()
        if ($f.Commands.pnpm) {
            $r = Invoke-External -FilePath 'pnpm' -Arguments @('ls', '-g', '--json', '--depth=0') -TimeoutSec 60
            try {
                $f.PnpmGlobal = [string[]]@(@($r.Output | ConvertFrom-Json) | ForEach-Object { if ($_.dependencies) { $_.dependencies.PSObject.Properties.Name } })
            } catch { }
        }
        $f.GoBin = ''
        if ($f.Commands.go) {
            $gopath = Get-FirstLine (Invoke-External -FilePath 'go' -Arguments @('env', 'GOPATH') -TimeoutSec 30).Output
            if ($gopath) { $f.GoBin = Join-Path ($gopath -split ';')[0] 'bin' }
        }
        $f.WslPackage = @(Get-AppxPackage -Name 'MicrosoftCorporationII.WindowsSubsystemForLinux' -ErrorAction SilentlyContinue).Count -gt 0
        $vmp = Get-CimInstance Win32_OptionalFeature -Filter "Name='VirtualMachinePlatform'" -ErrorAction SilentlyContinue
        $f.VirtualMachinePlatform = if ($vmp) { [int]$vmp.InstallState -eq 1 } else { $false }
        $f.WslDistros = [string[]]@(Get-ChildItem -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' -ErrorAction SilentlyContinue | ForEach-Object {
                (Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue).DistributionName
            } | Where-Object { $_ })
        $hubEditor = 'C:\Program Files\Unity\Hub\Editor'
        $hubFile = Join-Path $env:APPDATA 'UnityHub\secondaryInstallPath.json'
        if (Test-Path -LiteralPath $hubFile) {
            try {
                $p = Get-Content -LiteralPath $hubFile -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($p) { $hubEditor = [string]$p }
            } catch { }
        }
        $f.UnityEditors = [string[]]@(Get-ChildItem -LiteralPath $hubEditor -Directory -ErrorAction SilentlyContinue |
                Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'Editor\Unity.exe') } | ForEach-Object { $_.Name })
    }
    return $f
}

# ---------------------------------------------------------------- 판정 (사실 → 항목, PC 를 보지 않는다)

function Format-Value {
    param($Value)
    if ($null -eq $Value) { return '없음' }
    return [string]$Value
}

function Test-Has {
    # 목록에 조건을 만족하는 값이 하나라도 있는가
    param([object[]]$List, [scriptblock]$Where)
    return (@(@($List) | Where-Object $Where).Count -gt 0)
}

function Get-FixedItems {
    param([hashtable]$Facts)
    $now = $Facts.UserEnv.ANYTHING_REPO
    if ((ConvertTo-NormalPath $now) -ieq (ConvertTo-NormalPath $Facts.RepoRoot)) {
        return , @(New-CheckItem -CategoryId 'fixed' -Name 'ANYTHING_REPO' -Status '그대로')
    }
    return , @(New-CheckItem -CategoryId 'fixed' -Name 'ANYTHING_REPO' -Status '다름' -Detail "지금: $(Format-Value $now) / 기대: $($Facts.RepoRoot)")
}

function Get-WindowsSettingResult {
    # 설정 이름 하나 → @(<상태>, <설명>)
    param([string]$Name, [hashtable]$Facts)
    $reg = $Facts.Registry
    switch ($Name) {
        'Windows PowerShell 5.1 실행 정책' {
            if ($reg.ExecutionPolicy -eq 'RemoteSigned') { return @('그대로', '') }
            return @('다름', "지금: $(Format-Value $reg.ExecutionPolicy)")
        }
        '개발자 모드' { if ($reg.DeveloperMode -eq 1) { return @('그대로', '') }; return @('다름', '꺼짐') }
        '긴 경로' { if ($reg.LongPaths -eq 1) { return @('그대로', '') }; return @('다름', '꺼짐') }
        '원격 데스크톱' {
            $fw = @($Facts.RdpFirewallEnabled)
            if ($fw.Count -eq 0) { return @('실패', '원격 데스크톱 방화벽 규칙이 없다') }
            $diff = @()
            if ($reg.DenyTSConnections -ne 0) { $diff += '연결 허용 꺼짐' }
            if ($reg.RdpUserAuth -ne 1) { $diff += 'NLA 꺼짐' }
            if (Test-Has $fw { $_ -ne 'True' }) { $diff += '방화벽 규칙 꺼짐' }
            if ($diff.Count -eq 0) { return @('그대로', '') }
            return @('다름', ($diff -join ', '))
        }
        '최대 절전' {
            if ($null -eq $reg.HibernateEnabled -or $reg.HibernateEnabled -eq 0) { return @('그대로', '') }
            return @('다름', '켜짐')
        }
        '전원' {
            $p = $Facts.Power
            if ($null -eq $p.StandbyAc -or $null -eq $p.VideoAc) { return @('확인 못 함', 'powercfg 출력을 읽지 못함') }
            $diff = @()
            if ($p.StandbyAc -ne 0) { $diff += "AC 절전 $($p.StandbyAc)초" }
            if ($p.VideoAc -ne 900) { $diff += "AC 화면 끄기 $($p.VideoAc)초" }
            if ($diff.Count -eq 0) { return @('그대로', '') }
            return @('다름', ($diff -join ', '))
        }
        '파일 확장자 표시' { if ($reg.HideFileExt -eq 0) { return @('그대로', '') }; return @('다름', '꺼짐') }
        '숨김 파일 표시' { if ($reg.Hidden -eq 1) { return @('그대로', '') }; return @('다름', '꺼짐') }
        '작업 표시줄 검색' {
            if ($reg.SearchboxTaskbarMode -eq 1) { return @('그대로', '') }
            return @('다름', "지금 값: $(Format-Value $reg.SearchboxTaskbarMode)")
        }
    }
    return @('수동 확인', 'check-all 이 확인 방법을 모르는 설정')
}

function Get-WindowsSettingItems {
    param([object[]]$Rows, [hashtable]$Facts)
    $items = foreach ($row in $Rows) {
        $r = Get-WindowsSettingResult -Name $row['설정'] -Facts $Facts
        New-CheckItem -CategoryId 'windows-settings' -Name $row['설정'] -Status $r[0] -Detail $r[1] -Elevate (Test-ElevateCell $row['승격'])
    }
    return , @($items)
}

function Test-WingetInstalled {
    # winget·winget msstore 원천의 확인 → '그대로' | '없음' | '확인 못 함'
    param([string]$Source, [string]$Hint, [hashtable]$Facts)
    if (-not $Facts.Winget.Ok) { return '확인 못 함' }
    $ids = if ($Source -eq 'winget msstore') { $Facts.Winget.Msstore } else { $Facts.Winget.Winget }
    if (Test-Has $ids { $_ -ceq $Hint }) { return '그대로' }
    return '없음'
}

function Get-AppResult {
    # 앱 한 줄 → @(<상태>, <설명>, <할 일 배열>)
    param([System.Collections.IDictionary]$Row, [hashtable]$Facts)
    $name = $Row['앱']
    $source = $Row['원천']
    if ($source -in @('winget', 'winget msstore')) {
        $todo = @()
        if ($name -eq 'Git' -and ($Facts.OldGit.Folder -or $Facts.OldGit.PathItem)) { $todo += '옛 Git 정리(PATH 항목·폴더)' }
        switch (Test-WingetInstalled -Source $source -Hint $Row['원천 힌트'] -Facts $Facts) {
            '그대로' { return @('그대로', '', $todo) }
            '없음' { return @('다름', '설치 안 됨', $todo) }
        }
        return @('확인 못 함', 'winget 목록을 읽지 못함', $todo)
    }
    switch ($name) {
        'Chrome' {
            if (Test-Has $Facts.Programs { $_ -ceq 'Google Chrome' }) { return @('그대로', '', @()) }
            return @('다름', '설치 안 됨', @())
        }
        'nvm' {
            if (-not $Facts.Commands.nvm) { return @('다름', '설치 안 됨', @()) }
            if ($Facts.NvmVersion -notmatch '^v?2\.') { return @('다름', "버전 다름: $($Facts.NvmVersion) / 2.x", @()) }
            return @('그대로', '', @())
        }
        'Node' {
            $line = $Row['버전 줄']
            if (-not $Facts.Commands.nvm) { return @('다름', 'nvm 없음', @()) }
            if (-not $Facts.NodeVersion) { return @('다름', '설치 안 됨', @()) }
            if ($Facts.NodeVersion -notmatch ('^v?' + [regex]::Escape($line) + '\.')) { return @('다름', "버전 다름: $($Facts.NodeVersion) / $line", @()) }
            return @('그대로', '', @())
        }
        'pnpm' {
            $diff = @()
            if (-not $Facts.Commands.pnpm) { $diff += 'pnpm 명령 없음' }
            if (-not $Facts.UserEnv.PNPM_HOME) { $diff += 'PNPM_HOME 없음' }
            elseif ($Facts.UserPath -notcontains (ConvertTo-NormalPath $Facts.UserEnv.PNPM_HOME)) { $diff += 'PNPM_HOME 이 사용자 PATH 에 없음' }
            if ($diff.Count -gt 0) { return @('다름', ($diff -join ', '), @()) }
            return @('그대로', '', @())
        }
        'RaiDrive' {
            if (Test-Has $Facts.Programs { $_.StartsWith('RaiDrive') }) { return @('그대로', '', @()) }
            return @('다름', '설치 안 됨', @())
        }
        'D2Coding' {
            if (Test-Has $Facts.Fonts { $_.Name.StartsWith('D2Coding') -and $_.Exists }) { return @('그대로', '', @()) }
            return @('다름', '설치 안 됨', @())
        }
        'Pester' {
            $versions = @($Facts.PesterCurrentUserVersions | ForEach-Object { [version]$_ } | Sort-Object -Descending)
            if ($versions.Count -eq 0) { return @('다름', '설치 안 됨', @()) }
            if ($versions[0].Major -lt 6) { return @('다름', "버전 다름: $($versions[0]) / 6 이상", @()) }
            return @('그대로', '', @())
        }
        'NVIDIA 드라이버' {
            foreach ($dev in @($Facts.Video | Where-Object { $_.Vendor -match 'NVIDIA' -or $_.Name -match 'NVIDIA' })) {
                $drv = @($Facts.DisplayDrivers | Where-Object { $_.DeviceId -eq $dev.DeviceId }) | Select-Object -First 1
                if (-not $drv -or $drv.Provider -notmatch 'NVIDIA') { return @('할 일', 'NVIDIA 드라이버 설치', @()) }
            }
            return @('그대로', '', @())
        }
    }
    return @('수동 확인', 'check-all 이 확인 방법을 모르는 앱', @())
}

function Get-AppItems {
    param([object[]]$Rows, [hashtable]$Facts)
    $items = foreach ($row in $Rows) {
        $r = Get-AppResult -Row $row -Facts $Facts
        $elevate = (Test-ElevateCell $row['승격']) -or ($row['원천'] -eq 'winget' -and $row['범위'] -eq 'machine')
        New-CheckItem -CategoryId 'apps' -Name $row['앱'] -Status $r[0] -Detail $r[1] -Todo $r[2] -Elevate $elevate -Extra ([ordered]@{
                source = $row['원천']; hint = $row['원천 힌트']; scope = $row['범위']
            })
    }
    return , @($items)
}

function Get-ExternalSkillItems {
    param([object[]]$Rows, [hashtable]$Facts)
    $items = foreach ($row in $Rows) {
        $repo = $row['저장소']
        $agents = @($row['에이전트'] -split '·' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $status = '그대로'
        $detail = ''
        $todo = @()
        switch ($row['방법']) {
            'npx' {
                $repoFacts = $Facts.Npx.Repos[$repo]
                if (-not $Facts.Npx.Ok) { $status = '확인 못 함'; $detail = '전역 스킬 목록을 읽지 못함' }
                elseif (-not $repoFacts -or -not $repoFacts.Ok) { $status = '확인 못 함'; $detail = $(if ($repoFacts) { $repoFacts.Reason } else { '스킬 목록을 받지 못함' }) }
                else {
                    $bad = @(foreach ($skill in $repoFacts.Names) {
                            $hit = @($Facts.Npx.Installed | Where-Object { $_.name -eq $skill -and $_.source -eq $repo }) | Select-Object -First 1
                            if (-not $hit -or (Test-Has $agents { @($hit.agents) -notcontains $_ })) { $skill }
                        })
                    if ($bad.Count -gt 0) { $status = '다름'; $detail = "맞지 않는 스킬 $($bad.Count)개: $((@($bad) | Sort-Object) -join ', ')" }
                }
                if ($agents -contains 'Claude Code') {
                    $pattern = 'github\.com[/:]' + [regex]::Escape($repo) + '(\.git)?/?$'
                    foreach ($folder in @($Facts.ClaudePlugins)) {
                        foreach ($p in @($folder.Plugins)) {
                            if ($p.Repository -and ($p.Repository -eq $repo -or $p.Repository -match $pattern)) {
                                $todo += "$($folder.Label) 의 $($p.Id) 플러그인 제거 (스킬이 두 번 로드됨)"
                            }
                        }
                    }
                }
            }
            'Claude 플러그인' {
                $plugin = $row['플러그인']
                $folders = @($Facts.ClaudePlugins)
                $missing = @(foreach ($folder in $folders) {
                        if (-not (Test-Has $folder.Plugins { $_.Id -eq $plugin -and $_.Scope -eq 'user' })) { $folder.Label }
                    })
                if ($folders.Count -eq 0) { $missing = @('~/.claude') }
                if ($missing.Count -gt 0) {
                    if (-not $Facts.Commands.claude) { $status = '할 일'; $detail = 'Claude Code 설치 뒤 셋업을 다시 실행' }
                    else { $status = '다름'; $detail = "설치 안 된 Claude 폴더: $($missing -join ', ')" }
                }
            }
            default { $status = '수동 확인'; $detail = 'check-all 이 모르는 방법' }
        }
        New-CheckItem -CategoryId 'external-skills' -Name $row['외부 스킬'] -Status $status -Detail $detail -Todo $todo -Extra ([ordered]@{ method = $row['방법'] })
    }
    return , @($items)
}

function Get-ConfigFileTarget {
    # 원래 자리 칸 → 이 PC 의 절대 경로. 모르면 빈 글.
    param([string]$Name, [string]$Cell, [hashtable]$Facts)
    if ($Name -eq 'Windows Terminal') {
        # winget·Microsoft Store 판(패키지 판)이 읽는 자리
        if ($Facts.WindowsTerminalPackaged) {
            return (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json')
        }
        return ''
    }
    if ($Cell -match '^~[/\\]') { return (Join-Path $HOME $Cell.Substring(2)).Replace('/', '\') }
    return ''
}

# config-files.md 의 거는 방법 칸 → link-config.ps1 -Mode
$script:ConfigFileModes = @{
    '링크'                     = 'Link'
    '로컬 파일이 include'      = 'GitInclude'
    '로컬 파일에 정본 값을 합침' = 'JsonMerge'
}

function Get-ConfigFileItems {
    # Invoker: @{ Source; Target; Mode } → link-config.ps1 -Check 출력 한 줄. 테스트에서 바꿔 끼운다.
    param([object[]]$Rows, [hashtable]$Facts, [string]$PcSetupDir, [scriptblock]$Invoker)
    # 원래 자리가 개발툴 설치에 기대는 설정 파일
    $devDependency = @{
        'Windows Terminal' = @{ Source = 'winget'; Hint = 'Microsoft.WindowsTerminal' }
        'nano'             = @{ Source = 'scoop'; Hint = 'main/nano' }
    }
    $items = foreach ($row in $Rows) {
        $name = $row['설정 파일']
        $mode = $script:ConfigFileModes[$row['거는 방법']]
        $sourcePath = Join-Path $PcSetupDir ($row['저장소 정본'].Replace('/', '\'))
        $target = Get-ConfigFileTarget -Name $name -Cell $row['원래 자리'] -Facts $Facts
        if (-not $mode) {
            New-CheckItem -CategoryId 'config-files' -Name $name -Status '확인 못 함' -Detail "모르는 거는 방법: $($row['거는 방법'])" -Extra ([ordered]@{ mode = ''; target = $target })
            continue
        }
        $line = if ($target) { [string](& $Invoker @{ Source = $sourcePath; Target = $target; Mode = $mode }) } else { '' }
        $status = '그대로'
        $detail = ''
        if ($line -ne '그대로') {
            $dep = $devDependency[$name]
            $depMissing = $false
            if ($dep) {
                $depMissing = if ($dep.Source -eq 'scoop') { $Facts.ScoopApps -notcontains ($dep.Hint -split '/')[-1] } else { (Test-WingetInstalled -Source $dep.Source -Hint $dep.Hint -Facts $Facts) -eq '없음' }
            }
            $word = ($line -split '[\s:]', 2)[0]
            if ($depMissing) { $status = '할 일'; $detail = "$name 설치 뒤 셋업을 다시 실행" }
            elseif (-not $target) { $status = '확인 못 함'; $detail = '원래 자리를 찾지 못함' }
            elseif ($word -eq '다름') { $status = '다름'; $detail = $line }
            elseif ($word -eq '실패') { $status = '실패'; $detail = $line }
            else { $status = '확인 못 함'; $detail = 'link-config.ps1 출력을 읽지 못함' }
        }
        New-CheckItem -CategoryId 'config-files' -Name $name -Status $status -Detail $detail -Extra ([ordered]@{ mode = $mode; target = $target })
    }
    return , @($items)
}

function ConvertFrom-InstallCheckLine {
    # install.ps1 -Check 출력 한 줄 → @{ Status; Detail; Todo }
    param([AllowEmptyString()][AllowNull()][string]$Line)
    if ($null -eq $Line) { $Line = '' }
    $todo = @()
    $main = $Line
    $sep = ' · 할 일:'
    $idx = $Line.IndexOf($sep)
    if ($idx -ge 0) {
        $todo += $Line.Substring($idx + $sep.Length).Trim()
        $main = $Line.Substring(0, $idx)
    }
    if ($main -eq '그대로') { return @{ Status = '그대로'; Detail = ''; Todo = $todo } }
    if ($main.StartsWith('할 일:')) { return @{ Status = '할 일'; Detail = $main.Substring('할 일:'.Length).Trim(); Todo = $todo } }
    if ($main -match '^다름\b') { return @{ Status = '다름'; Detail = $main; Todo = $todo } }
    if ($main -match '^실패\b') { return @{ Status = '실패'; Detail = $main; Todo = $todo } }
    if ($main.StartsWith('확인 못 함:')) { return @{ Status = '확인 못 함'; Detail = $main.Substring('확인 못 함:'.Length).Trim(); Todo = $todo } }
    return @{ Status = '확인 못 함'; Detail = 'install.ps1 출력을 읽지 못함'; Todo = $todo }
}

function Get-RepoToolItems {
    # Invoker: <install.ps1 경로> → -Check 출력 한 줄. 테스트에서 바꿔 끼운다.
    param([object[]]$Rows, [hashtable]$Facts, [scriptblock]$Invoker)
    $items = foreach ($row in $Rows) {
        $name = $row['도구']
        $elevate = Test-ElevateCell $row['승격']
        $install = Join-Path $Facts.RepoRoot (Join-Path ($row['저장소 위치'].Replace('/', '\')) 'install.ps1')
        $parsed = ConvertFrom-InstallCheckLine -Line ([string](& $Invoker $install))
        $status = $parsed.Status
        if ($elevate -and $status -eq '확인 못 함') {
            # 승격 도구를 일반 권한으로 확인하지 못했다(예: rdp-notify 등록 흔적 없음). 승격 단계 안에서 확인하고 맞춘다.
            $status = '승격 안에서 확인'
        }
        New-CheckItem -CategoryId 'repo-tools' -Name $name -Status $status -Detail $parsed.Detail -Elevate $elevate -Todo $parsed.Todo
    }
    return , @($items)
}

function Get-DevToolGuide {
    # 설치 안내: 원천별 틀에 원천 힌트·범위를 넣고 설치 안내 칸을 덧붙인다. 공식 배포는 칸을 그대로 쓴다.
    param([string]$Source, [string]$Hint, [string]$Scope, [string]$Note)
    $cmd = switch ($Source) {
        'winget' { if ($Scope) { "winget install --id $Hint -e --scope $Scope" } else { "winget install --id $Hint -e" } }
        'winget msstore' { "winget install --id $Hint -e --source msstore" }
        'scoop' { "scoop install $Hint" }
        'pnpm' { "pnpm add -g $Hint" }
        'go' { "go install $Hint@latest" }
        default { $null }
    }
    if ($null -eq $cmd) { return $Note }
    if ($Note) { return "$cmd ($Note)" }
    return $cmd
}

function Get-DevToolInstall {
    # 사람이 고르면 셋업이 실행할 설치 명령. 공식 배포처럼 셋업이 실행하지 않는 원천은 빈 글이다.
    param([string]$Source, [string]$Hint, [string]$Scope)
    $agree = '--accept-package-agreements --accept-source-agreements --disable-interactivity'
    switch ($Source) {
        'winget' { if ($Scope) { return "winget install --id $Hint -e --scope $Scope $agree" }; return "winget install --id $Hint -e $agree" }
        'winget msstore' { return "winget install --id $Hint -e --source msstore $agree" }
        'scoop' { return "scoop install $Hint" }
        'pnpm' { return "pnpm add -g $Hint" }
        'go' { return "go install $Hint@latest" }
    }
    return ''
}

function Get-DevToolResult {
    # 개발툴 한 줄 → @(<상태>, <설명>, <설치 명령>). 상태는 그대로 | 할 일 | 확인 못 함 | 수동 확인
    # 설치 명령은 없는 개발툴을 사람이 고르면 셋업이 실행할 명령이다. 셋업이 설치할 수 없으면 빈 글이다.
    param([System.Collections.IDictionary]$Row, [hashtable]$Facts)
    $name = $Row['개발툴']
    $source = $Row['원천']
    $hint = $Row['원천 힌트']
    $guide = Get-DevToolGuide -Source $source -Hint $hint -Scope $Row['범위'] -Note $Row['설치 안내']
    $todo = @('할 일', $guide, (Get-DevToolInstall -Source $source -Hint $hint -Scope $Row['범위']))
    switch ($source) {
        { $_ -in @('winget', 'winget msstore') } {
            $r = Test-WingetInstalled -Source $source -Hint $hint -Facts $Facts
            if ($r -eq '그대로') { return @('그대로', '') }
            if ($name -match '^Unity (\S+) 에디터$') {
                $line = $Matches[1]
                if (Test-Has $Facts.UnityEditors { $_.StartsWith("$line.") }) { return @('그대로', '') }
            }
            if ($r -eq '확인 못 함') { return @('확인 못 함', 'winget 목록을 읽지 못함') }
            return $todo
        }
        'scoop' {
            if ($Facts.Commands.scoop -and ($Facts.ScoopApps -contains ($hint -split '/')[-1])) { return @('그대로', '') }
            if (-not $Facts.Commands.scoop) { return @('할 일', "scoop 을 먼저 설치한 뒤 $guide", '') }
            return $todo
        }
        'pnpm' {
            $ok = $Facts.Commands.pnpm -and ($Facts.PnpmGlobal -contains $hint)
            if ($ok -and $name -eq 'Codex CLI') {
                $ok = $Facts.UserEnv.PNPM_HOME -and ($Facts.UserPath -contains (ConvertTo-NormalPath $Facts.UserEnv.PNPM_HOME))
            }
            if ($ok) { return @('그대로', '') }
            return $todo
        }
        'go' {
            if ($Facts.GoBin -and (Test-Path -LiteralPath (Join-Path $Facts.GoBin ((($hint -split '/')[-1]) + '.exe')))) { return @('그대로', '') }
            return $todo
        }
        '공식 배포' {
            switch ($name) {
                'Bun' { if ($Facts.Commands.bun) { return @('그대로', '') }; return $todo }
                'CMake' { if (Test-Has $Facts.Programs { $_ -ceq 'CMake' }) { return @('그대로', '') }; return $todo }
                'DBeaver' { if (Test-Has $Facts.Programs { $_.StartsWith('DBeaver') }) { return @('그대로', '') }; return $todo }
                'SQL Server LocalDB 2019·2025' {
                    if ((Test-Has $Facts.Programs { $_.StartsWith('Microsoft SQL Server 2019 LocalDB') }) -and
                        (Test-Has $Facts.Programs { $_.StartsWith('Microsoft SQL Server 2025 LocalDB') })) { return @('그대로', '') }
                    return $todo
                }
                'Ubuntu 24.04' { if ($Facts.WslPackage -and ($Facts.WslDistros -contains 'Ubuntu-24.04')) { return @('그대로', '') }; return $todo }
                'WSL' {
                    if ($Facts.WslPackage -and $Facts.VirtualMachinePlatform) { return @('그대로', '') }
                    if ($Facts.WslPackage) { return @('할 일', '재부팅') }
                    return $todo
                }
                'Claude Code' {
                    if (-not $Facts.Commands.claude) { return $todo }
                    $dir = ConvertTo-NormalPath (Split-Path -Parent $Facts.Commands.claude)
                    if (@($Facts.UserPath).Count -gt 0 -and $Facts.UserPath[0] -ieq $dir) { return @('그대로', '') }
                    return @('할 일', "pwsh -NoProfile -File tools/add-user-path.ps1 -Entry $dir -Prepend")
                }
                'agy' {
                    if (-not $Facts.Commands.agy) { return $todo }
                    $dir = ConvertTo-NormalPath (Split-Path -Parent $Facts.Commands.agy)
                    if ($Facts.UserPath -contains $dir) { return @('그대로', '') }
                    return @('할 일', "pwsh -NoProfile -File tools/add-user-path.ps1 -Entry $dir")
                }
                'Flutter' {
                    if ($Facts.Commands.flutter -and ($Facts.UserPath -contains (ConvertTo-NormalPath (Split-Path -Parent $Facts.Commands.flutter)))) { return @('그대로', '') }
                    return $todo
                }
            }
        }
    }
    return @('수동 확인', 'check-all 이 확인 방법을 모르는 개발툴')
}

function Get-DevToolItems {
    param([object[]]$Rows, [hashtable]$Facts)
    $items = foreach ($row in $Rows) {
        $r = Get-DevToolResult -Row $row -Facts $Facts
        $install = if ($r.Count -gt 2) { [string]$r[2] } else { '' }
        $elevate = ($row['원천'] -in @('winget', 'winget msstore')) -and $row['범위'] -eq 'machine'
        New-CheckItem -CategoryId 'dev-tools' -Name $row['개발툴'] -Status $r[0] -Detail $r[1] -Elevate $elevate -Extra ([ordered]@{
                group = $row['_Section']; source = $row['원천']; hint = $row['원천 힌트']; scope = $row['범위']; install = $install
            })
    }
    return , @($items)
}

# ---------------------------------------------------------------- PC 로컬 선택 파일

# 선택 종류 → 그 선택을 둘 수 있는 분류. skip 은 고정 항목만 빼고 모두.
$script:ChoiceKinds = [ordered]@{
    skip    = @('windows-settings', 'apps', 'external-skills', 'config-files', 'repo-tools', 'dev-tools')
    keep    = @('apps')
    install = @('dev-tools')
}

function Get-DefaultChoicesPath {
    return (Join-Path $HOME '.config\pc-setup\choices.json')
}

function Read-Choices {
    # 선택 파일을 읽는다 → @{ Path; Error; skip; keep; install } (목록은 [string[]])
    # 파일이 없으면 빈 선택이다. 읽지 못하거나 형식이 틀리면 Error 에 까닭을 담고 빈 선택으로 둔다.
    param([Parameter(Mandatory)][string]$Path)
    $result = @{ Path = $Path; Error = '' }
    foreach ($k in $script:ChoiceKinds.Keys) { $result[$k] = [string[]]@() }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $result }
    try {
        $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
        $data = if ([string]::IsNullOrWhiteSpace($raw)) { $null } else { $raw | ConvertFrom-Json -ErrorAction Stop }
    } catch {
        $result.Error = "JSON 을 읽지 못함: $($_.Exception.Message)"
        return $result
    }
    if ($data -isnot [System.Management.Automation.PSCustomObject]) {
        $result.Error = 'JSON 객체가 아님'
        return $result
    }
    $lists = @{}
    foreach ($k in $script:ChoiceKinds.Keys) {
        $prop = $data.PSObject.Properties[$k]
        if (-not $prop -or $null -eq $prop.Value) { $lists[$k] = [string[]]@(); continue }
        $values = @($prop.Value)
        if ($prop.Value -isnot [array] -or (Test-Has $values { $_ -isnot [string] })) {
            $result.Error = "$k 가 글 목록이 아님"
            return $result
        }
        $lists[$k] = [string[]]$values
    }
    foreach ($k in $lists.Keys) { $result[$k] = $lists[$k] }
    return $result
}

function Get-DeclaredItemIds {
    # 선언의 모든 항목 id(분류 순서). 각 분류의 항목 이름은 그 선언 표의 첫 칸이다.
    param([hashtable]$Declarations)
    $ids = foreach ($c in $script:CategoryOrder) {
        if ($c.Id -eq 'fixed') { 'fixed/ANYTHING_REPO'; continue }
        foreach ($row in @($Declarations[$c.Id])) {
            "$($c.Id)/$($row[@($row.Keys)[0]])"
        }
    }
    return , [string[]]@($ids)
}

function Resolve-Choices {
    # 선택 파일의 id 를 선언과 맞춘다 → @{ Map = @{ <id> = <선택> }; Ignored = [string[]] }
    # 쓰지 않은 줄(선언에 없는 id, 그 선택을 둘 수 없는 분류의 id, 앞 목록에 이미 나온 id)은
    # '<선택>: <id>' 꼴로 Ignored 에 skip → keep → install, 파일 순서대로 담는다.
    param([hashtable]$Choices, [hashtable]$Declarations)
    $declared = [System.Collections.Generic.HashSet[string]]::new([string[]](Get-DeclaredItemIds -Declarations $Declarations))
    $map = @{}
    $ignored = [System.Collections.Generic.List[string]]::new()
    foreach ($kind in $script:ChoiceKinds.Keys) {
        foreach ($id in @($Choices[$kind] | Where-Object { $_ })) {
            $category = ($id -split '/', 2)[0]
            if ($declared.Contains($id) -and ($script:ChoiceKinds[$kind] -contains $category) -and -not $map.ContainsKey($id)) {
                $map[$id] = $kind
            } else {
                $ignored.Add("$($kind): $id")
            }
        }
    }
    return @{ Map = $map; Ignored = [string[]]$ignored.ToArray() }
}

# ---------------------------------------------------------------- 묶기

function Get-CheckReport {
    # 분류마다 판정한 결과를 하나로 묶는다 → [ordered]@{ repo; choices = [ordered]@{ path; error; ignored }; categories = @( [ordered]@{ id; name; items } ) }
    # Choices 는 Read-Choices 의 결과다. 빼면 선택이 없는 것으로 본다. 항목의 status 는 선택과 상관없이 확인 결과 그대로다.
    param(
        [string[]]$Categories,
        [hashtable]$Declarations,
        [hashtable]$Facts,
        [string]$PcSetupDir,
        [scriptblock]$LinkConfigInvoker,
        [scriptblock]$InstallCheckInvoker,
        [hashtable]$Choices
    )
    if (-not $Choices) { $Choices = @{ Path = ''; Error = '' } }
    $resolved = Resolve-Choices -Choices $Choices -Declarations $Declarations
    $out = foreach ($c in $script:CategoryOrder) {
        if ($Categories -notcontains $c.Id) { continue }
        $rows = $Declarations[$c.Id]
        $items = switch ($c.Id) {
            'fixed' { Get-FixedItems -Facts $Facts }
            'windows-settings' { Get-WindowsSettingItems -Rows $rows -Facts $Facts }
            'apps' { Get-AppItems -Rows $rows -Facts $Facts }
            'external-skills' { Get-ExternalSkillItems -Rows $rows -Facts $Facts }
            'config-files' { Get-ConfigFileItems -Rows $rows -Facts $Facts -PcSetupDir $PcSetupDir -Invoker $LinkConfigInvoker }
            'repo-tools' { Get-RepoToolItems -Rows $rows -Facts $Facts -Invoker $InstallCheckInvoker }
            'dev-tools' { Get-DevToolItems -Rows $rows -Facts $Facts }
        }
        foreach ($item in @($items)) {
            $item['choice'] = if ($resolved.Map.ContainsKey($item.id)) { $resolved.Map[$item.id] } else { '' }
        }
        [ordered]@{ id = $c.Id; name = $c.Name; items = @($items) }
    }
    $choiceInfo = [ordered]@{ path = [string]$Choices.Path; error = [string]$Choices.Error; ignored = [string[]]$resolved.Ignored }
    return [ordered]@{ repo = $Facts.RepoRoot; choices = $choiceInfo; categories = @($out) }
}

function Read-Declarations {
    # 분류 id → 선언 줄 목록. 읽지 못한 파일이 있으면 그 이름을 Missing 에 담는다.
    param([string]$PcSetupDir)
    $declarations = @{}
    foreach ($c in $script:CategoryOrder) {
        if (-not $c.File) { continue }
        $path = Join-Path $PcSetupDir $c.File
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            return @{ Missing = $c.File; Rows = $null }
        }
        $declarations[$c.Id] = Get-DeclarationRows -Lines @(Get-Content -LiteralPath $path -Encoding UTF8)
    }
    return @{ Missing = $null; Rows = $declarations }
}

function Invoke-Main {
    # → @{ Json; ExitCode; Error }
    param([string[]]$Category, [string]$PcSetupDir, [string]$ChoicesPath)

    $known = @($script:CategoryOrder | ForEach-Object { $_.Id })
    # pwsh -File 은 배열을 넘기지 못하므로 쉼표로 나눈 글도 받는다.
    $asked = @($Category | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $chosen = if ($asked.Count -gt 0) { $asked } else { $known }
    $unknown = @($chosen | Where-Object { $known -notcontains $_ })
    if ($unknown.Count -gt 0) {
        return @{ Json = $null; ExitCode = 1; Error = "모르는 분류: $($unknown -join ', ') (가능: $($known -join ', '))" }
    }
    $decl = Read-Declarations -PcSetupDir $PcSetupDir
    if ($decl.Missing) {
        return @{ Json = $null; ExitCode = 1; Error = "선언 파일을 읽지 못함: $($decl.Missing)" }
    }

    # 규칙 9: 이 셸 안의 PATH 만 레지스트리 값으로 다시 만든다(레지스트리는 쓰지 않는다).
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')

    if (-not $ChoicesPath) { $ChoicesPath = Get-DefaultChoicesPath }
    $choices = Read-Choices -Path $ChoicesPath

    $facts = Get-SetupFacts -Categories $chosen -PcSetupDir $PcSetupDir -Declarations $decl.Rows
    $linkConfig = Join-Path $PcSetupDir 'tools\link-config.ps1'
    $linkInvoker = {
        param($a)
        Get-FirstLine (Invoke-External -FilePath 'pwsh' -Arguments @('-NoProfile', '-File', $linkConfig, '-Source', $a.Source, '-Target', $a.Target, '-Mode', $a.Mode, '-Check') -TimeoutSec 60).Output
    }.GetNewClosure()
    $installInvoker = {
        param($path)
        if (-not (Test-Path -LiteralPath $path)) { return '' }
        Get-FirstLine (Invoke-External -FilePath 'pwsh' -Arguments @('-NoProfile', '-File', $path, '-Check') -TimeoutSec 120).Output
    }
    $report = Get-CheckReport -Categories $chosen -Declarations $decl.Rows -Facts $facts -PcSetupDir $PcSetupDir -LinkConfigInvoker $linkInvoker -InstallCheckInvoker $installInvoker -Choices $choices
    return @{ Json = ($report | ConvertTo-Json -Depth 8); ExitCode = 0; Error = $null }
}

if ($MyInvocation.InvocationName -ne '.') {
    $savedOutputEncoding = [Console]::OutputEncoding
    $code = 1
    try {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $outcome = Invoke-Main -Category $Category -PcSetupDir (Resolve-Path (Join-Path $PSScriptRoot '..')).Path -ChoicesPath $ChoicesPath
        if ($outcome.Error) {
            [Console]::Error.WriteLine($outcome.Error)
        } else {
            [Console]::Out.WriteLine($outcome.Json)
        }
        $code = $outcome.ExitCode
    } finally {
        [Console]::OutputEncoding = $savedOutputEncoding
    }
    exit $code
}
