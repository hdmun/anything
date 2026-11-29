#Requires -Version 5.1
<#
.SYNOPSIS
    PC 멈춤 직전 상태를 몇 초마다 CSV 한 줄로 남긴다. 줄마다 디스크까지 내려써서 강제 리셋 뒤에도 남는다.

.DESCRIPTION
    보통은 Install-FreezeMonitor.ps1 이 이 파일을 %LOCALAPPDATA%\FreezeMonitor 로 복사하고,
    로그온할 때 숨은 창으로 실행되게 건다. 관리자 권한이 필요 없다.
    같은 이름(-InstanceName)으로 이미 돌고 있으면 아무것도 하지 않고 끝난다.

    한 줄 = 한 표본이다. 열 설명은 README.md 의 "기록 열" 을 본다.
    - 매 표본: CPU·DPC·인터럽트·C-state·클럭, 메모리·풀·핸들, 디스크 지연·큐, 네트워크 처리량, 열 영역 온도, 게이트웨이 ping
    - 느린 표본(SlowEvery 번째마다): CPU 상위 프로세스, 메모리 상위 프로세스, GPU(nvidia-smi), Wi-Fi 신호, 세션 상태
    - 앞 표본과의 간격이 IntervalSec 의 3배를 넘으면 note 열에 stall=초 를 남긴다 (잠깐 멈췄다 풀린 흔적)

    Windows PowerShell 5.1 에서 한글이 깨지지 않도록 이 파일은 UTF-8 BOM 포함으로 저장한다.

.EXAMPLE
    .\FreezeMonitor.ps1 -MaxSamples 5 -LogDir $env:TEMP\fm-test -InstanceName FreezeMonitorTest
    5줄만 쓰고 끝낸다. 설치된 기록기와 겹치지 않게 이름을 바꿔 시험한다.
#>
[CmdletBinding()]
param(
    [string]$LogDir = (Join-Path $env:LOCALAPPDATA 'FreezeMonitor\logs'),
    [ValidateRange(1, 60)][int]$IntervalSec = 2,
    [ValidateRange(1, 100)][int]$SlowEvery = 5,
    [ValidateRange(1, 365)][int]$KeepDays = 14,
    [ValidateRange(0, 2147483647)][int]$MaxSamples = 0,
    [string]$InstanceName = 'FreezeMonitor'
)

$ErrorActionPreference = 'Continue'
$MonitorVersion = 3
$Inv = [Globalization.CultureInfo]::InvariantCulture
$NCpu = [Environment]::ProcessorCount
$OemEncoding = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
$Utf8 = New-Object System.Text.UTF8Encoding($false)

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$ErrorLogPath = Join-Path $LogDir 'monitor-errors.txt'

# ---- 같은 이름으로 하나만 돈다 ----
$createdNew = $false
try {
    $Mutex = New-Object System.Threading.Mutex($true, "Global\$InstanceName-$([Environment]::UserName)", [ref]$createdNew)
} catch {
    $Mutex = New-Object System.Threading.Mutex($true, "Local\$InstanceName-$([Environment]::UserName)", [ref]$createdNew)
}
if (-not $createdNew) { exit 0 }

$script:LastErr = @{}
function Write-MonitorError([string]$Kind, [string]$Message) {
    # 같은 종류 오류는 5분에 한 번만 남긴다
    $now = Get-Date
    if ($script:LastErr.ContainsKey($Kind) -and ($now - $script:LastErr[$Kind]).TotalSeconds -lt 300) { return }
    $script:LastErr[$Kind] = $now
    try { [IO.File]::AppendAllText($ErrorLogPath, ('{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}{3}' -f $now, $Kind, $Message, [Environment]::NewLine), $Utf8) } catch {}
}

# ---- 바깥 도구는 시간 제한을 두고 부른다 (GPU 드라이버 등이 걸리면 기록기까지 멈추지 않게) ----
function Invoke-Tool([string]$FilePath, [string]$Arguments, [int]$TimeoutMs, [Text.Encoding]$Encoding) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    if ($Encoding) { $psi.StandardOutputEncoding = $Encoding }
    $p = [System.Diagnostics.Process]::Start($psi)
    try {
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutMs)) {
            try { $p.Kill() } catch {}
            return $null
        }
        if (-not $outTask.Wait(2000)) { return $null }
        $out = $outTask.Result
        # 표준 출력이 비었으면 오류 출력을 돌려준다 (예: nvidia-smi 의 "GPU is lost")
        if ([string]::IsNullOrWhiteSpace($out) -and $errTask.Wait(1000)) { $out = $errTask.Result }
        return $out
    } finally {
        # 며칠씩 돌므로 프로세스 핸들을 바로 놓는다 (GC 를 기다리면 핸들 수가 계속 는다)
        $p.Dispose()
    }
}

# ---- 실제 모니터(콘솔 화면) 켜짐·꺼짐 ----
# 멈췄을 때 "화면에 아무것도 안 나온다" 가 이미 꺼져 있던 화면인지, 멈추며 꺼진 것인지 가르려고 남긴다.
# 관리자 권한 없이 전원 설정 알림(GUID_CONSOLE_DISPLAY_STATE)을 콜백으로 받는다. 등록하면 지금 상태가 바로 한 번 온다.
$DisplaySource = @'
using System;
using System.Runtime.InteropServices;
using System.Threading;
namespace FreezeMonitorNative {
    public static class ConsoleDisplay {
        public delegate uint Callback(IntPtr context, uint type, IntPtr setting);
        [DllImport("powrprof.dll")]
        static extern uint PowerSettingRegisterNotification(ref Guid settingGuid, uint flags, IntPtr recipient, out IntPtr handle);
        const uint DEVICE_NOTIFY_CALLBACK = 2;
        const uint PBT_POWERSETTINGCHANGE = 0x8013;
        static Guid ConsoleDisplayState = new Guid("6FE69556-704A-47A0-8F24-C28D936FDA47");
        static Callback keep;
        static IntPtr parameters = IntPtr.Zero;
        static IntPtr handle = IntPtr.Zero;
        public static volatile int State = -1;   // 0 꺼짐, 1 켜짐, 2 어둡게
        static long changes = 0;
        static long lastChangeUtcTicks = 0;
        public static long Changes { get { return Interlocked.Read(ref changes); } }
        public static DateTime LastChangeUtc { get { return new DateTime(Interlocked.Read(ref lastChangeUtcTicks), DateTimeKind.Utc); } }
        public static uint Start() {
            if (handle != IntPtr.Zero) return 0;
            keep = new Callback(OnChange);   // GC 가 콜백을 치우지 않게 잡아 둔다
            parameters = Marshal.AllocHGlobal(IntPtr.Size * 2);
            Marshal.WriteIntPtr(parameters, 0, Marshal.GetFunctionPointerForDelegate(keep));
            Marshal.WriteIntPtr(parameters, IntPtr.Size, IntPtr.Zero);
            return PowerSettingRegisterNotification(ref ConsoleDisplayState, DEVICE_NOTIFY_CALLBACK, parameters, out handle);
        }
        static uint OnChange(IntPtr context, uint type, IntPtr setting) {
            if (type == PBT_POWERSETTINGCHANGE && setting != IntPtr.Zero) {
                // POWERBROADCAST_SETTING: GUID(16) + DataLength(4) + Data
                int len = Marshal.ReadInt32(setting, 16);
                State = len >= 4 ? Marshal.ReadInt32(setting, 20) : Marshal.ReadByte(setting, 20);
                Interlocked.Exchange(ref lastChangeUtcTicks, DateTime.UtcNow.Ticks);
                Interlocked.Increment(ref changes);
            }
            return 0;
        }
    }
}
'@
$script:DisplayOk = $false
$script:LastDisplayChanges = 0
try {
    Add-Type -TypeDefinition $DisplaySource -ErrorAction Stop
    $rc = [FreezeMonitorNative.ConsoleDisplay]::Start()
    if ($rc -eq 0) { $script:DisplayOk = $true } else { Write-MonitorError 'display' "PowerSettingRegisterNotification=$rc" }
} catch { Write-MonitorError 'display' $_.Exception.Message }

$NvSmi = Join-Path $env:WINDIR 'System32\nvidia-smi.exe'
if (-not (Test-Path $NvSmi)) {
    $found = Get-ChildItem (Join-Path $env:WINDIR 'System32\DriverStore\FileRepository\nv*\nvidia-smi.exe') -ErrorAction SilentlyContinue | Select-Object -First 1
    $NvSmi = if ($found) { $found.FullName } else { $null }
}

function Get-GpuFields {
    # 온도, 사용률, 전력, 클럭, 메모리, P-state, PCIe 세대·폭, 팬. 실패면 note 에 남길 문자열을 돌려준다.
    # 카드가 버스에서 떨어지면 nvidia-smi 가 "GPU is lost" 같은 문구를 낸다. 그 문구를 그대로 남긴다.
    if (-not $NvSmi) { return 'no-nvsmi' }
    $o = Invoke-Tool $NvSmi '--query-gpu=temperature.gpu,utilization.gpu,power.draw,clocks.gr,memory.used,pstate,pcie.link.gen.current,pcie.link.width.current,fan.speed --format=csv,noheader,nounits' 5000 $null
    if ($null -eq $o) { return 'gpu-timeout' }
    $first = ($o -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
    if (-not $first) { return 'gpu-empty' }
    $f = @($first.Split(',') | ForEach-Object { $_.Trim() })
    if ($f.Count -lt 9 -or $f[0] -notmatch '^\d') {
        $text = ($o -replace '[\r\n,]+', ' ').Trim()
        if ($text.Length -gt 120) { $text = $text.Substring(0, 120) }
        return "gpu-err=$text"
    }
    return , $f
}

function Get-WifiText {
    $o = Invoke-Tool 'netsh.exe' 'wlan show interfaces' 5000 $OemEncoding
    if ($null -eq $o) { return 'timeout' }
    $state = $null; $signal = $null; $rx = $null
    foreach ($line in ($o -split "`r?`n")) {
        if ($line -notmatch '^\s*(.+?)\s*:\s(.*)$') { continue }
        $k = $Matches[1].Trim(); $v = $Matches[2].Trim()
        if (-not $state -and ($k -eq 'State' -or $k -eq '상태')) { $state = $v }
        elseif (-not $signal -and ($k -eq 'Signal' -or $k -eq '신호')) { $signal = $v }
        elseif (-not $rx -and ($k -like 'Receive rate*' -or $k -like '수신 속도*')) { $rx = $v }
    }
    if (-not $state) { return 'none' }
    return ('{0}/{1}/{2}Mbps' -f $state, $signal, $rx)
}

function Get-SessionText {
    # 예: console=Conn;rdp-tcp#0=Active  (누가 어떤 경로로 붙어 있었는지)
    $o = Invoke-Tool (Join-Path $env:WINDIR 'System32\qwinsta.exe') '' 5000 $OemEncoding
    if ($null -eq $o) { return 'timeout' }
    $parts = foreach ($line in ($o -split "`r?`n")) {
        $t = @($line.Trim().TrimStart('>') -split '\s+' | Where-Object { $_ })
        if ($t.Count -lt 3) { continue }
        if ($t[0] -ne 'console' -and $t[0] -notlike 'rdp-tcp#*') { continue }
        for ($i = 1; $i -lt $t.Count - 1; $i++) {
            if ($t[$i] -match '^\d+$') { "$($t[0])=$($t[$i + 1])"; break }
        }
    }
    return ($parts -join ';')
}

function Get-Gateway {
    try {
        foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($nic.OperationalStatus -ne 'Up') { continue }
            foreach ($g in $nic.GetIPProperties().GatewayAddresses) {
                if ($g.Address.AddressFamily -eq 'InterNetwork' -and $g.Address.ToString() -ne '0.0.0.0') { return $g.Address.ToString() }
            }
        }
    } catch { Write-MonitorError 'gateway' $_.Exception.Message }
    return $null
}

# ---- 성능 카운터 (영어 경로. 한국어 Windows 에서도 Get-Counter 는 영어 이름을 받는다) ----
$CounterPaths = @(
    '\Processor(*)\% Processor Time',
    '\Processor(*)\% DPC Time',
    '\Processor(*)\% Interrupt Time',
    '\Processor(_Total)\DPCs Queued/sec',
    '\Processor(_Total)\Interrupts/sec',
    '\Processor(_Total)\% C1 Time',
    '\Processor(_Total)\% C2 Time',
    '\Processor(_Total)\% C3 Time',
    '\Processor Information(_Total)\% Processor Performance',
    '\Processor Information(_Total)\Processor Frequency',
    '\System\Processor Queue Length',
    '\System\Context Switches/sec',
    '\System\Processes',
    '\System\Threads',
    '\System\System Up Time',
    '\Memory\Available MBytes',
    '\Memory\Committed Bytes',
    '\Memory\Commit Limit',
    '\Memory\Pool Nonpaged Bytes',
    '\Memory\Pool Paged Bytes',
    '\Memory\Pages/sec',
    '\Process(_Total)\Handle Count',
    '\Process(*)\% Processor Time',
    '\Process(*)\Working Set - Private',
    '\PhysicalDisk(_Total)\Avg. Disk sec/Read',
    '\PhysicalDisk(_Total)\Avg. Disk sec/Write',
    '\PhysicalDisk(_Total)\Current Disk Queue Length',
    '\PhysicalDisk(_Total)\% Idle Time',
    '\PhysicalDisk(_Total)\Disk Bytes/sec',
    '\Network Interface(*)\Bytes Total/sec',
    '\Thermal Zone Information(*)\Temperature',
    '\Thermal Zone Information(*)\% Passive Limit',
    '\Thermal Zone Information(*)\Throttle Reasons'
)

function Get-SetName([string]$path) {
    if ($path -match '^\\\\[^\\]+\\([^(\\]+)') { return $Matches[1] }
    return ''
}

# 이 PC 에 없는 카운터는 뺀다 (없으면 Get-Counter 전체가 실패할 수 있다).
# 한 번 읽어서 돌아온 표본에 없는 경로만 뺀다. 오류만 보고 빼면 안 된다:
# 프로세스 카운터는 읽는 사이 끝난 프로세스 때문에 거의 늘 '잘못된 표본' 오류를 낸다.
$seen = @{}
$probe = Get-Counter -Counter $CounterPaths -MaxSamples 1 -ErrorAction SilentlyContinue
if ($probe) {
    foreach ($cs in $probe.CounterSamples) { $seen[(Get-SetName $cs.Path) + '|' + $cs.Path.Substring($cs.Path.LastIndexOf('\') + 1)] = $true }
}
$badPaths = @(foreach ($p in $CounterPaths) {
    if ($p -match '^\\([^(\\]+)(?:\(.*\))?\\([^\\]+)$' -and -not $seen[$Matches[1].ToLowerInvariant() + '|' + $Matches[2].ToLowerInvariant()]) { $p }
})
foreach ($p in $badPaths) { Write-MonitorError "counter-missing-$p" $p }
$CounterPaths = @($CounterPaths | Where-Object { $badPaths -notcontains $_ })

$Columns = @(
    'ts', 'uptime_s', 'note',
    'cpu_pct', 'cpu_max_core', 'dpc_pct', 'dpc_max_core', 'intr_pct', 'intr_max_core', 'dpcs_s', 'intrs_s',
    'c1_pct', 'c2_pct', 'c3_pct', 'perf_pct', 'mhz', 'pq_len', 'ctxsw_s',
    'mem_avail_mb', 'commit_mb', 'commit_limit_mb', 'pool_np_mb', 'pool_p_mb', 'pages_s', 'handles', 'threads', 'procs',
    'disk_rd_ms', 'disk_wr_ms', 'disk_q', 'disk_idle_pct', 'disk_mbs',
    'net_wifi_kbs', 'net_eth_kbs', 'ping_ms',
    'tz_c', 'tz_passive_pct', 'tz_throttle',
    'gpu_c', 'gpu_util', 'gpu_w', 'gpu_mhz', 'gpu_mem_mb', 'gpu_pstate', 'gpu_pcie', 'gpu_fan',
    'wifi', 'sessions', 'top_cpu', 'top_mem',
    'display'
)
$HeaderLine = $Columns -join ','

function Format-Num($v, [string]$fmt = '0.#') {
    if ($null -eq $v) { return '' }
    return ([double]$v).ToString($fmt, $Inv)
}

$CsvSpecial = [char[]]@(',', '"', "`r", "`n")
function ConvertTo-CsvLine($row) {
    $fields = foreach ($c in $Columns) {
        $v = $row[$c]
        if ($null -eq $v) { '' ; continue }
        $s = [string]$v
        if ($s.IndexOfAny($CsvSpecial) -ge 0) { '"' + $s.Replace('"', '""') + '"' } else { $s }
    }
    return ($fields -join ',')
}

# ---- 파일: 날짜별 CSV, 줄마다 디스크까지 내려쓴다 ----
$script:Day = $null
$script:Stream = $null
function Remove-OldLogs {
    $limit = (Get-Date).Date.AddDays(-$KeepDays)
    Get-ChildItem -Path $LogDir -Filter 'freeze-*.csv' -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt $limit } | Remove-Item -Force -ErrorAction SilentlyContinue
}
function Write-Line([string]$line) {
    $day = (Get-Date).ToString('yyyyMMdd')
    if ($day -ne $script:Day) {
        if ($script:Stream) { try { $script:Stream.Dispose() } catch {} }
        # 같은 날 파일이 있어도 열 구성이 다르면(기록기를 고친 뒤) freeze-날짜_2.csv 처럼 새 파일에 쓴다
        $path = Join-Path $LogDir "freeze-$day.csv"
        $k = 1
        while ((Test-Path $path) -and ((Get-Content -Path $path -TotalCount 1 -Encoding UTF8) -ne $HeaderLine)) {
            $k++
            $path = Join-Path $LogDir "freeze-${day}_$k.csv"
        }
        $isNew = -not (Test-Path $path)
        $script:Stream = New-Object IO.FileStream($path, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite, 4096, [IO.FileOptions]::WriteThrough)
        $script:Day = $day
        if ($isNew) { $h = $Utf8.GetBytes($HeaderLine + "`r`n"); $script:Stream.Write($h, 0, $h.Length) }
        Remove-OldLogs
    }
    $b = $Utf8.GetBytes($line + "`r`n")
    $script:Stream.Write($b, 0, $b.Length)
    $script:Stream.Flush($true)
}

# ---- 표본 하나를 줄로 만든다 ----
$script:N = 0
$script:LastTs = $null
$script:Gateway = Get-Gateway
$script:Ping = New-Object System.Net.NetworkInformation.Ping
$script:StartNote = "start v$MonitorVersion pid=$PID interval=$IntervalSec"
if ($badPaths.Count) { $script:StartNote += " missing=$($badPaths.Count)" }
$script:QueryNote = $null

function ConvertTo-Row($sampleSet) {
    $m = @{}
    foreach ($cs in $sampleSet.CounterSamples) {
        if ($cs.Status -ne 0) { continue }
        $path = $cs.Path
        $k = (Get-SetName $path) + '|' + $path.Substring($path.LastIndexOf('\') + 1)
        $list = $m[$k]
        if ($null -eq $list) { $list = New-Object System.Collections.Generic.List[object]; $m[$k] = $list }
        $list.Add(@([string]$cs.InstanceName, [double]$cs.CookedValue))
    }
    function One([string]$k, [string]$inst) {
        $l = $m[$k]; if ($null -eq $l) { return $null }
        foreach ($e in $l) { if ($e[0] -eq $inst) { return $e[1] } }
        return $null
    }
    function MaxCore([string]$k) {
        $l = $m[$k]; if ($null -eq $l) { return $null }
        $mx = $null
        foreach ($e in $l) { if ($e[0] -ne '_total' -and ($null -eq $mx -or $e[1] -gt $mx)) { $mx = $e[1] } }
        return $mx
    }
    function Top([string]$k, [int]$count, [double]$scale, [double]$min) {
        $l = $m[$k]; if ($null -eq $l) { return '' }
        $agg = @{}
        foreach ($e in $l) {
            if ($e[0] -eq '_total' -or $e[0] -eq 'idle') { continue }
            $name = $e[0] -replace '#\d+$', ''
            $agg[$name] = [double]$agg[$name] + $e[1]
        }
        $top = $agg.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First $count |
            Where-Object { ($_.Value * $scale) -ge $min } |
            ForEach-Object { '{0}:{1}' -f $_.Key, (Format-Num ($_.Value * $scale)) }
        return ($top -join ';')
    }

    $row = @{}
    $now = $sampleSet.Timestamp
    $row.ts = $now.ToString('yyyy-MM-dd HH:mm:ss.fff', $Inv)
    $notes = New-Object System.Collections.Generic.List[string]
    if ($script:N -eq 0) { $notes.Add($script:StartNote) }
    # 카운터 쿼리를 다시 연 직후 표본이면 표시한다. 그 사이 간격은 기록기 사정이라 stall 과 구분한다.
    if ($script:QueryNote) { $notes.Add($script:QueryNote); $script:QueryNote = $null }
    if ($script:LastTs) {
        $gap = ($now - $script:LastTs).TotalSeconds
        if ($gap -gt ($IntervalSec * 3)) { $notes.Add('stall=' + (Format-Num $gap)) }
    }
    $script:LastTs = $now

    $row.uptime_s = Format-Num (One 'system|system up time' '') '0'
    $row.cpu_pct = Format-Num (One 'processor|% processor time' '_total')
    $row.cpu_max_core = Format-Num (MaxCore 'processor|% processor time')
    $row.dpc_pct = Format-Num (One 'processor|% dpc time' '_total') '0.##'
    $row.dpc_max_core = Format-Num (MaxCore 'processor|% dpc time') '0.##'
    $row.intr_pct = Format-Num (One 'processor|% interrupt time' '_total') '0.##'
    $row.intr_max_core = Format-Num (MaxCore 'processor|% interrupt time') '0.##'
    $row.dpcs_s = Format-Num (One 'processor|dpcs queued/sec' '_total') '0'
    $row.intrs_s = Format-Num (One 'processor|interrupts/sec' '_total') '0'
    $row.c1_pct = Format-Num (One 'processor|% c1 time' '_total')
    $row.c2_pct = Format-Num (One 'processor|% c2 time' '_total')
    $row.c3_pct = Format-Num (One 'processor|% c3 time' '_total')
    $row.perf_pct = Format-Num (One 'processor information|% processor performance' '_total') '0'
    $row.mhz = Format-Num (One 'processor information|processor frequency' '_total') '0'
    $row.pq_len = Format-Num (One 'system|processor queue length' '') '0'
    $row.ctxsw_s = Format-Num (One 'system|context switches/sec' '') '0'
    $row.mem_avail_mb = Format-Num (One 'memory|available mbytes' '') '0'
    $v = One 'memory|committed bytes' ''; if ($null -ne $v) { $row.commit_mb = Format-Num ($v / 1MB) '0' }
    $v = One 'memory|commit limit' ''; if ($null -ne $v) { $row.commit_limit_mb = Format-Num ($v / 1MB) '0' }
    $v = One 'memory|pool nonpaged bytes' ''; if ($null -ne $v) { $row.pool_np_mb = Format-Num ($v / 1MB) }
    $v = One 'memory|pool paged bytes' ''; if ($null -ne $v) { $row.pool_p_mb = Format-Num ($v / 1MB) }
    $row.pages_s = Format-Num (One 'memory|pages/sec' '') '0'
    $row.handles = Format-Num (One 'process|handle count' '_total') '0'
    $row.threads = Format-Num (One 'system|threads' '') '0'
    $row.procs = Format-Num (One 'system|processes' '') '0'
    $v = One 'physicaldisk|avg. disk sec/read' '_total'; if ($null -ne $v) { $row.disk_rd_ms = Format-Num ($v * 1000) '0.##' }
    $v = One 'physicaldisk|avg. disk sec/write' '_total'; if ($null -ne $v) { $row.disk_wr_ms = Format-Num ($v * 1000) '0.##' }
    $row.disk_q = Format-Num (One 'physicaldisk|current disk queue length' '_total') '0'
    $row.disk_idle_pct = Format-Num (One 'physicaldisk|% idle time' '_total')
    $v = One 'physicaldisk|disk bytes/sec' '_total'; if ($null -ne $v) { $row.disk_mbs = Format-Num ($v / 1MB) '0.##' }

    $wifi = 0.0; $eth = 0.0; $haveNet = $false
    $l = $m['network interface|bytes total/sec']
    if ($l) {
        foreach ($e in $l) {
            $haveNet = $true
            if ($e[0] -match 'wireless|wi-fi|wlan|802\.11') { $wifi += $e[1] } elseif ($e[0] -match 'ethernet') { $eth += $e[1] }
        }
    }
    if ($haveNet) { $row.net_wifi_kbs = Format-Num ($wifi / 1KB); $row.net_eth_kbs = Format-Num ($eth / 1KB) }

    $l = $m['thermal zone information|temperature']
    if ($l) { $row.tz_c = (($l | ForEach-Object { Format-Num ($_[1] - 273.15) '0' }) -join '/') }
    $l = $m['thermal zone information|% passive limit']
    if ($l) { $row.tz_passive_pct = Format-Num (($l | ForEach-Object { $_[1] } | Measure-Object -Minimum).Minimum) '0' }
    $l = $m['thermal zone information|throttle reasons']
    if ($l) { $row.tz_throttle = Format-Num (($l | ForEach-Object { $_[1] } | Measure-Object -Maximum).Maximum) '0' }

    # ping: 성공이면 ms, 응답 없음 -1, 경로 없음·예외 -2
    if (-not $script:Gateway -or ($script:N % 30 -eq 0)) { $script:Gateway = Get-Gateway }
    if ($script:Gateway) {
        try {
            $r = $script:Ping.Send($script:Gateway, 300)
            $row.ping_ms = if ($r.Status -eq 'Success') { [string]$r.RoundtripTime } else { '-1' }
        } catch { $row.ping_ms = '-2' }
    } else { $row.ping_ms = '-2' }

    $slow = ($script:N % $SlowEvery -eq 0)
    $cpuNow = One 'processor|% processor time' '_total'
    if ($slow -or ($null -ne $cpuNow -and $cpuNow -ge 50)) {
        $row.top_cpu = Top 'process|% processor time' 5 (1.0 / $NCpu) 1
    }
    if ($slow) {
        $row.top_mem = Top 'process|working set - private' 3 (1.0 / 1MB) 1
        $g = Get-GpuFields
        if ($g -is [string]) { $notes.Add($g) }
        elseif ($g.Count -ge 9) {
            $row.gpu_c = $g[0]; $row.gpu_util = $g[1]; $row.gpu_w = $g[2]; $row.gpu_mhz = $g[3]; $row.gpu_mem_mb = $g[4]; $row.gpu_pstate = $g[5]
            $row.gpu_pcie = "$($g[6])x$($g[7])"; $row.gpu_fan = $g[8]
        }
        $row.wifi = Get-WifiText
    }
    if ($script:N % ($SlowEvery * 3) -eq 0) { $row.sessions = Get-SessionText }

    if ($script:DisplayOk) {
        $st = [FreezeMonitorNative.ConsoleDisplay]::State
        $row.display = switch ($st) { 0 { 'off' } 1 { 'on' } 2 { 'dim' } default { '' } }
        $ch = [FreezeMonitorNative.ConsoleDisplay]::Changes
        if ($ch -ne $script:LastDisplayChanges) {
            # 바뀐 정확한 시각을 남긴다. 표본 사이에 여러 번 바뀌었으면 횟수도 붙인다.
            $at = [FreezeMonitorNative.ConsoleDisplay]::LastChangeUtc.ToLocalTime().ToString('HH:mm:ss.fff', $Inv)
            $text = "display=$($row.display)@$at"
            if ($ch - $script:LastDisplayChanges -gt 1) { $text += " x$($ch - $script:LastDisplayChanges)" }
            $notes.Add($text)
            $script:LastDisplayChanges = $ch
        }
    }

    $row.note = ($notes -join ' ')
    return $row
}

# ---- 본 반복 ----
# Get-Counter 는 와일드카드(프로세스·NIC)를 처음 한 번만 펼친다. 새 프로세스를 잡으려고 2분마다 다시 연다.
# (5분이던 때, 새벽에 잠깐 CPU 68% 로 멈칫한 순간의 원인 프로세스가 top_cpu 에 잡히지 않았다)
$RestartAfterSec = 120
$stopAll = $false
while (-not $stopAll) {
    $queryStart = Get-Date
    try {
        Get-Counter -Counter $CounterPaths -SampleInterval $IntervalSec -Continuous -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                $row = ConvertTo-Row $_
                Write-Line (ConvertTo-CsvLine $row)
            } catch {
                Write-MonitorError 'sample' ($_.Exception.Message + ' @ ' + $_.InvocationInfo.ScriptLineNumber)
            }
            $script:N++
            if ($MaxSamples -gt 0 -and $script:N -ge $MaxSamples) { throw 'FM_STOP' }
            if (((Get-Date) - $queryStart).TotalSeconds -ge $RestartAfterSec) { throw 'FM_RESTART' }
        }
        # Get-Counter 가 스스로 끝났다면 잠깐 쉬고 다시 연다
        $script:QueryNote = 'qend'
        Start-Sleep -Seconds 1
    } catch {
        $msg = [string]$_.Exception.Message
        if ($msg -eq 'FM_STOP') { $stopAll = $true }
        elseif ($msg -eq 'FM_RESTART') { $script:QueryNote = 'qrestart' }
        else { $script:QueryNote = 'qerror'; Write-MonitorError 'get-counter' $msg; Start-Sleep -Seconds 5 }
    }
}

if ($script:Stream) { $script:Stream.Dispose() }
$Mutex.ReleaseMutex()
