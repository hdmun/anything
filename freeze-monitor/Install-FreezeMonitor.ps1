#Requires -Version 5.1
<#
.SYNOPSIS
    멈춤 기록기(FreezeMonitor.ps1)를 설치·제거하고 상태를 본다. 관리자 권한이 필요 없다.

.DESCRIPTION
    설치하면:
    - FreezeMonitor.ps1 을 %LOCALAPPDATA%\FreezeMonitor 로 복사한다. 저장소에서 브랜치를 바꿔도 기록기가 사라지지 않게 한다.
    - HKCU 의 Run 키에 FreezeMonitor 값을 만든다. 로그온할 때마다 숨은 창으로 기록기가 뜬다.
    - 돌고 있는 기록기를 멈추고 새 파일로 다시 띄운다.

    기록은 %LOCALAPPDATA%\FreezeMonitor\logs\freeze-YYYYMMDD.csv 에 남는다. 14일이 지난 파일은 기록기가 지운다.

    Windows PowerShell 5.1 에서 한글이 깨지지 않도록 이 파일은 UTF-8 BOM 포함으로 저장한다.

.EXAMPLE
    .\Install-FreezeMonitor.ps1
    설치한다. 이미 있으면 파일을 바꾸고 다시 띄운다.

.EXAMPLE
    .\Install-FreezeMonitor.ps1 -Status
    돌고 있는지, 마지막 기록이 몇 초 전인지 본다.

.EXAMPLE
    .\Install-FreezeMonitor.ps1 -Uninstall
    자동 실행을 지우고 기록기를 멈춘다. 기록 파일은 남긴다.
#>
[CmdletBinding()]
param(
    [switch]$Uninstall,
    [switch]$Status
)

$ErrorActionPreference = 'Stop'

$Source = Join-Path $PSScriptRoot 'FreezeMonitor.ps1'
$InstallDir = Join-Path $env:LOCALAPPDATA 'FreezeMonitor'
$Target = Join-Path $InstallDir 'FreezeMonitor.ps1'
$LogDir = Join-Path $InstallDir 'logs'
$RunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$ValueName = 'FreezeMonitor'
$Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Target`""

function Get-MonitorProcess {
    # 설치본뿐 아니라 저장소에서 직접 띄운 기록기도 찾는다 (같은 뮤텍스를 잡고 있으면 설치본이 뜨지 못한다).
    # 앞에 \ 를 붙여 이 스크립트(Install-FreezeMonitor.ps1)는 고르지 않는다.
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object { $_.CommandLine -and $_.CommandLine -like '*\FreezeMonitor.ps1*' })
}

function Stop-Monitor {
    foreach ($p in Get-MonitorProcess) {
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        Write-Host "기록기 PID $($p.ProcessId) 를 멈췄다."
    }
}

function Show-Status {
    # 하나만 있으면 함수 반환값이 배열에서 풀린다. PS 5.1 의 CimInstance 는 그때 .Count 가 비어서 다시 감싼다.
    $procs = @(Get-MonitorProcess)
    if ($procs.Count) { Write-Host "실행 중: PID $(($procs | ForEach-Object ProcessId) -join ', ')" } else { Write-Host '실행 중이 아니다.' }
    $run = (Get-ItemProperty -Path $RunKey -Name $ValueName -ErrorAction SilentlyContinue).$ValueName
    if ($run) { Write-Host "자동 실행: 켜짐 ($run)" } else { Write-Host '자동 실행: 꺼짐' }
    $last = Get-ChildItem -Path $LogDir -Filter 'freeze-*.csv' -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -Last 1
    if ($last) {
        $line = Get-Content -Path $last.FullName -Tail 1
        $ts = ($line -split ',')[0]
        try {
            $age = ((Get-Date) - [datetime]::ParseExact($ts, 'yyyy-MM-dd HH:mm:ss.fff', [Globalization.CultureInfo]::InvariantCulture)).TotalSeconds
            Write-Host ("마지막 기록: {0} ({1:0}초 전) - {2}" -f $ts, $age, $last.FullName)
        } catch { Write-Host "마지막 기록 줄을 읽지 못했다: $line" }
    } else { Write-Host "기록 파일이 아직 없다: $LogDir" }
    $err = Join-Path $LogDir 'monitor-errors.txt'
    if (Test-Path $err) { Write-Host "기록기 오류 (최근 5줄):"; Get-Content $err -Tail 5 | ForEach-Object { "  $_" } }
}

if ($Status) { Show-Status; exit 0 }

if ($Uninstall) {
    Remove-ItemProperty -Path $RunKey -Name $ValueName -ErrorAction SilentlyContinue
    Write-Host '자동 실행을 지웠다.'
    Stop-Monitor
    Write-Host "기록 파일은 남겼다: $LogDir (필요 없으면 직접 지운다)"
    exit 0
}

if (-not (Test-Path $Source)) { Write-Host "기록기 파일이 없다: $Source"; exit 1 }

New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
Stop-Monitor
Copy-Item -Path $Source -Destination $Target -Force
Set-ItemProperty -Path $RunKey -Name $ValueName -Value "powershell.exe $Arguments"
Start-Process -FilePath 'powershell.exe' -ArgumentList $Arguments -WindowStyle Hidden
Write-Host "설치했다. 기록기: $Target"
Write-Host "기록 위치: $LogDir"
Write-Host '로그온할 때마다 자동으로 뜬다. 10초 뒤 상태를 확인한다...'
Start-Sleep -Seconds 10
Show-Status
