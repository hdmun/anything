#Requires -Version 5.1
<#
.SYNOPSIS
    모니터 끄기·켜기를 되풀이해 "화면이 꺼지거나 켜지는 순간 멈춘다"는 가설을 몇 분 안에 시험한다.

.DESCRIPTION
    멈춤을 일부러 일으키려는 시험이다. 열린 작업을 저장한 뒤 PC 앞(콘솔 세션)에서 실행한다.
    RDP 안에서는 실제 모니터가 꺼지지 않으므로 실행하지 않고 끝낸다.

    한 번 = 모니터 끄기(SC_MONITORPOWER) → OffSec 초 기다림 → 마우스를 1픽셀 움직여 켜기 → OnSec 초 기다림.
    OffSec 은 모니터가 "신호 없음"·대기 상태로 들어갈 만큼 둔다.
    단계마다 %LOCALAPPDATA%\FreezeMonitor\logs\display-cycle-YYYYMMDD.txt 에 바로 내려쓴다.
    멈추면 그 파일의 마지막 줄이 "몇 번째, 끄던 중/켜던 중" 을 알려 준다.
    기록기(FreezeMonitor.ps1)가 돌고 있어야 멈추기 직전 상태가 같이 남는다.

    결과 읽기:
    - 시험 중 멈춘다: 화면 전환이 방아쇠다. 그래픽카드·드라이버·모니터 연결 쪽이 1순위다.
      그다음 그래픽카드를 빼고 내장 그래픽으로 같은 시험을 한다. 거기서 안 멈추면 그래픽카드가 원인이다.
    - 끝까지 안 멈춘다: 이 방아쇠로는 재현되지 않는다. 화면 전환이 원인이 아니라는 뜻은 아니다.

    Windows PowerShell 5.1 에서 한글이 깨지지 않도록 이 파일은 UTF-8 BOM 포함으로 저장한다.

.EXAMPLE
    .\Test-DisplayCycle.ps1
    20번(약 9분) 되풀이한다.

.EXAMPLE
    .\Test-DisplayCycle.ps1 -Cycles 60 -OffSec 30
    더 길게, 모니터가 깊은 대기에 들어갈 만큼 오래 꺼 둔다.

.EXAMPLE
    .\Test-DisplayCycle.ps1 -DryRun -Cycles 2 -OffSec 3 -OnSec 3
    모니터를 건드리지 않고 기록만 써 본다.
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 500)][int]$Cycles = 20,
    [ValidateRange(3, 600)][int]$OffSec = 15,
    [ValidateRange(3, 600)][int]$OnSec = 10,
    [string]$LogDir = (Join-Path $env:LOCALAPPDATA 'FreezeMonitor\logs'),
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace FreezeMonitorTest {
    public static class Monitor {
        [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);
        // SM_REMOTESESSION. RDP 로 붙었다 콘솔로 돌아와도 지금 상태를 알려 준다.
        public static bool IsRemote() { return GetSystemMetrics(0x1000) != 0; }
        [DllImport("user32.dll")] static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll")] static extern void mouse_event(uint flags, int dx, int dy, uint data, UIntPtr extra);
        [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint flags);
        // HWND_BROADCAST, WM_SYSCOMMAND, SC_MONITORPOWER, 2 = 끄기. SendMessage 는 응답 없는 창 때문에 걸릴 수 있어 PostMessage 를 쓴다.
        public static void Off() { PostMessage(new IntPtr(0xFFFF), 0x0112, new IntPtr(0xF170), new IntPtr(2)); }
        // 사용자 입력이 있어야 다시 켜진다. 마우스를 1픽셀 갔다 오게 하고, 화면이 필요하다고도 알린다.
        public static void On() {
            mouse_event(0x0001, 1, 0, 0, UIntPtr.Zero);
            mouse_event(0x0001, -1, 0, 0, UIntPtr.Zero);
            SetThreadExecutionState(0x00000002);
        }
    }
}
'@

# PC 앞(콘솔)인지 지금 상태로 판단한다. $env:SESSIONNAME 은 로그온 때 값이 남아서 RDP 와 콘솔을 오가면 틀린다.
$current = (qwinsta | Where-Object { $_ -match '^>' } | Select-Object -First 1)
$sessionName = if ($current) { ($current.TrimStart('>').Trim() -split '\s+')[0] } else { '?' }
if (-not $DryRun -and ([FreezeMonitorTest.Monitor]::IsRemote() -or $sessionName -ne 'console')) {
    Write-Host "PC 앞(콘솔)에서 실행한다. 지금 세션: $sessionName. RDP 안에서는 실제 모니터가 꺼지지 않는다."
    exit 1
}

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$path = Join-Path $LogDir ('display-cycle-{0}.txt' -f (Get-Date -Format 'yyyyMMdd'))
$utf8 = New-Object System.Text.UTF8Encoding($false)
$stream = New-Object IO.FileStream($path, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite, 4096, [IO.FileOptions]::WriteThrough)
function Write-Step([string]$text) {
    $line = '{0:yyyy-MM-dd HH:mm:ss.fff} {1}' -f (Get-Date), $text
    $b = $utf8.GetBytes($line + "`r`n")
    $stream.Write($b, 0, $b.Length)
    $stream.Flush($true)
    Write-Host $line
}

$monitorRunning = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*\FreezeMonitor.ps1*' }).Count -gt 0
if (-not $monitorRunning) { Write-Host '주의: 기록기(FreezeMonitor.ps1)가 돌고 있지 않다. 멈춰도 직전 상태가 남지 않는다.' }

Write-Step ("start cycles=$Cycles off=${OffSec}s on=${OnSec}s dryrun=$DryRun monitor=$monitorRunning session=$sessionName")
try {
    for ($i = 1; $i -le $Cycles; $i++) {
        Write-Step "cycle $i/$Cycles off"
        if (-not $DryRun) { [FreezeMonitorTest.Monitor]::Off() }
        Start-Sleep -Seconds $OffSec
        Write-Step "cycle $i/$Cycles on"
        if (-not $DryRun) { [FreezeMonitorTest.Monitor]::On() }
        Start-Sleep -Seconds $OnSec
    }
    Write-Step 'done (멈추지 않았다)'
} finally {
    if (-not $DryRun) { [FreezeMonitorTest.Monitor]::On() }
    $stream.Dispose()
}
