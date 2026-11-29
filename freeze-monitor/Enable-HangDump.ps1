#Requires -Version 5.1
<#
.SYNOPSIS
    멈춘 순간의 커널 상태를 덤프로 남길 수 있게 한다. 관리자 PowerShell 에서 실행하고, 다시 부팅해야 적용된다.

.DESCRIPTION
    지금 설정으로는 멈춤(블루스크린 없는 정지)에서 아무 덤프도 남지 않는다. 이 스크립트는 두 가지를 켠다.

    1. 키보드 강제 블루스크린: 멈췄을 때 "오른쪽 Ctrl 을 누른 채 Scroll Lock 두 번" 을 누르면
       Windows 가 일부러 블루스크린(0xE2 MANUALLY_INITIATED_CRASH)을 내고 덤프를 쓴다.
       - 덤프가 생기면: 커널은 살아 있었다 → 덤프에서 어떤 드라이버가 걸려 있었는지 볼 수 있다.
       - 아무 반응이 없으면: 판단을 미룬다. 하드웨어가 섰을 수도 있지만, USB 키보드 입력은 USB 스택을 거치므로
         USB 쪽(예: USB Wi-Fi 동글 드라이버)이 높은 IRQL 에서 붙잡혀 있어도 똑같이 보인다.
         보드에 PS/2 포트가 있으면 PS/2 키보드로 시험하는 편이 더 잘 가른다 (i8042prt 도 같이 켠다).
       - 켠 뒤에는 다시 부팅하고, 멀쩡할 때 한 번 일부러 눌러 C:\Windows\MEMORY.DMP 가 생기는지 확인한다.
         확인하지 않으면 실제로 멈췄을 때 덤프가 안 남아도 원인을 알 수 없다.
       - 키보드에 Scroll Lock 이 없으면 Dump1Keys·Dump2Key 로 다른 키 조합을 정한다
         (Microsoft 문서 "Forcing a system crash from the keyboard").
    2. 커널 메모리 덤프: 지금은 작은 덤프(3)라 정보가 적다. 커널 덤프(2)로 바꾼다.
       페이지 파일이 2GB 고정이라 커널 덤프가 들어가지 않으므로, 전용 덤프 파일을 따로 둔다.

    바꾸는 값 (바꾸기 전 값은 %ProgramData%\FreezeMonitor\hangdump-backup.json 에 남기고 -Revert 로 되돌린다):
    - HKLM\SYSTEM\CurrentControlSet\Services\kbdhid\Parameters    CrashOnCtrlScroll = 1   (USB 키보드)
    - HKLM\SYSTEM\CurrentControlSet\Services\i8042prt\Parameters  CrashOnCtrlScroll = 1   (PS/2 키보드)
    - HKLM\SYSTEM\CurrentControlSet\Control\CrashControl
        CrashDumpEnabled     = 2                        (커널 메모리 덤프)
        DedicatedDumpFile    = C:\FreezeMonitorDump.sys (부팅 때 DumpFileSizeMB 크기로 미리 만들어 둔다)
        DumpFileSize         = DumpFileSizeMB
        AlwaysKeepMemoryDump = 1                        (디스크가 모자라도 덤프를 지우지 않는다)

    덤프가 생기면 다음 부팅 때 C:\Windows\MEMORY.DMP 로 옮겨진다.

    Windows PowerShell 5.1 에서 한글이 깨지지 않도록 이 파일은 UTF-8 BOM 포함으로 저장한다.

.EXAMPLE
    .\Enable-HangDump.ps1
    켠다. 다시 부팅해야 적용된다.

.EXAMPLE
    .\Enable-HangDump.ps1 -Revert
    바꾸기 전 값으로 되돌린다. 다시 부팅해야 적용된다.

.EXAMPLE
    .\Enable-HangDump.ps1 -Show
    지금 값만 보여 준다. 관리자 권한이 필요 없다.
#>
[CmdletBinding()]
param(
    [switch]$Revert,
    [switch]$Show,
    [ValidateRange(1024, 65536)][int]$DumpFileSizeMB = 8192
)

$ErrorActionPreference = 'Stop'

$BackupDir = Join-Path $env:ProgramData 'FreezeMonitor'
$BackupPath = Join-Path $BackupDir 'hangdump-backup.json'
$Crash = 'HKLM:\SYSTEM\CurrentControlSet\Control\CrashControl'
$Settings = @(
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\kbdhid\Parameters'; Name = 'CrashOnCtrlScroll'; Type = 'DWord'; Value = 1 },
    @{ Path = 'HKLM:\SYSTEM\CurrentControlSet\Services\i8042prt\Parameters'; Name = 'CrashOnCtrlScroll'; Type = 'DWord'; Value = 1 },
    @{ Path = $Crash; Name = 'CrashDumpEnabled'; Type = 'DWord'; Value = 2 },
    @{ Path = $Crash; Name = 'DedicatedDumpFile'; Type = 'String'; Value = 'C:\FreezeMonitorDump.sys' },
    @{ Path = $Crash; Name = 'DumpFileSize'; Type = 'DWord'; Value = $DumpFileSizeMB },
    @{ Path = $Crash; Name = 'AlwaysKeepMemoryDump'; Type = 'DWord'; Value = 1 }
)

# 키가 없을 때만 만든다. 레지스트리에서 New-Item -Force 는 있는 키를 지우고 새로 만들어서 안의 값이 모두 사라진다.
# 없는 키에만 -Force 를 써서 중간 키까지 만든다.
function Confirm-Key([string]$Path) {
    if (-not (Test-Path -Path $Path)) { New-Item -Path $Path -Force | Out-Null }
}

# 키보드 드라이버 서비스가 없는 PC 에서는 서비스 키를 새로 만들지 않고 건너뛴다
function Test-Applicable($s) {
    if ($s.Path -notmatch '\\Services\\[^\\]+\\Parameters$') { return $true }
    return (Test-Path -Path (Split-Path -Path $s.Path -Parent))
}

function Get-Current($s) {
    $item = Get-ItemProperty -Path $s.Path -Name $s.Name -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $null }
    return $item.($s.Name)
}

function Show-Current {
    foreach ($s in $Settings) {
        $v = Get-Current $s
        $shown = if ($null -eq $v) { '(없음)' } else { $v }
        Write-Host ("{0}\{1} = {2}" -f ($s.Path -replace '^HKLM:\\SYSTEM\\CurrentControlSet\\', ''), $s.Name, $shown)
    }
}

if ($Show) { Show-Current; exit 0 }

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host '관리자 권한이 필요하다. Win + X → 터미널(관리자) 로 연 창에서 다시 실행한다.'
    exit 1
}

if ($Revert) {
    if (-not (Test-Path $BackupPath)) { Write-Host "백업이 없다: $BackupPath"; exit 1 }
    $backup = Get-Content -Path $BackupPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($b in $backup) {
        if ($b.Existed) {
            Confirm-Key $b.Path
            New-ItemProperty -Path $b.Path -Name $b.Name -PropertyType $b.Type -Value $b.Value -Force | Out-Null
        } else {
            Remove-ItemProperty -Path $b.Path -Name $b.Name -ErrorAction SilentlyContinue
        }
    }
    Remove-Item -Path $BackupPath -Force
    Write-Host '바꾸기 전 값으로 되돌렸다. 다시 부팅해야 적용된다.'
    Write-Host '전용 덤프 파일 C:\FreezeMonitorDump.sys 는 다시 부팅한 뒤 지워도 된다.'
    Show-Current
    exit 0
}

# 백업은 처음 한 번만 만든다. 두 번째 실행에서 덮어쓰면 이미 바뀐 값이 원래 값으로 남는다.
if (Test-Path $BackupPath) {
    Write-Host "백업이 이미 있다 (처음 실행 때 값): $BackupPath"
} else {
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    $backup = foreach ($s in $Settings) {
        $v = Get-Current $s
        [pscustomobject]@{ Path = $s.Path; Name = $s.Name; Type = $s.Type; Existed = ($null -ne $v); Value = $v }
    }
    $backup | ConvertTo-Json | Set-Content -Path $BackupPath -Encoding UTF8
    Write-Host "바꾸기 전 값을 남겼다: $BackupPath"
}

foreach ($s in $Settings) {
    if (-not (Test-Applicable $s)) { Write-Host "건너뜀 (서비스 없음): $($s.Path)"; continue }
    Confirm-Key $s.Path
    New-ItemProperty -Path $s.Path -Name $s.Name -PropertyType $s.Type -Value $s.Value -Force | Out-Null
}
Show-Current

$free = [math]::Round((Get-PSDrive C).Free / 1GB)
Write-Host ''
Write-Host "켰다. 다시 부팅해야 적용된다. (C: 남은 공간 ${free}GB, 전용 덤프 파일 $([math]::Round($DumpFileSizeMB / 1024))GB 를 쓴다)"
Write-Host ''
Write-Host '다시 부팅한 뒤 한 번 시험한다 (열린 문서는 저장해 둔다):'
Write-Host '  오른쪽 Ctrl 을 누른 채 Scroll Lock 두 번 → 블루스크린(MANUALLY_INITIATED_CRASH) → 자동 재부팅'
Write-Host '  → C:\Windows\MEMORY.DMP 가 생겼으면 준비 끝. 안 생겼으면 덤프가 남지 않는 상태다.'
Write-Host ''
Write-Host '멈췄을 때 순서:'
Write-Host '  1. NumLock 키를 몇 번 눌러 LED 가 바뀌는지 본다 (바뀌면 커널과 USB 입력이 살아 있다. 안 바뀌어도 단정하지 않는다)'
Write-Host '  2. 다른 기기에서 이 PC 로 ping 이 되는지 본다'
Write-Host '  3. 오른쪽 Ctrl 을 누른 채 Scroll Lock 을 두 번 누른다 → 블루스크린이 뜨면 100% 까지 기다린다'
Write-Host '  4. 1분 넘게 아무 반응이 없으면 그때 리셋한다'
