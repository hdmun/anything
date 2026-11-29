#Requires -Version 5.1
<#
.SYNOPSIS
    비정상 종료(멈춤 뒤 강제 리셋)마다 기록기의 마지막 기록을 모아 보여 준다. 관리자 권한이 필요 없다.

.DESCRIPTION
    1. 시스템 로그에서 Kernel-Power 41(비정상 종료 뒤 다시 부팅)을 찾는다.
    2. 그 부팅 직전 기록기의 마지막 줄을 찾는다. 이 시각이 멈춘 시각이다 (오차는 표본 간격 정도).
    3. 마지막 몇 줄과, 멈추기 전 WindowMin 분 동안의 최댓값·최솟값을 그 앞 1시간과 나란히 보여 준다.
    4. 기록 기간 안의 stall(기록기가 몇 초 이상 못 돈 구간)을 모두 보여 준다. 잠깐 멈췄다 풀린 흔적이다.

    Windows PowerShell 5.1 에서 한글이 깨지지 않도록 이 파일은 UTF-8 BOM 포함으로 저장한다.

.EXAMPLE
    .\Get-FreezeReport.ps1

.EXAMPLE
    .\Get-FreezeReport.ps1 -Days 30 -Tail 20 | Out-File "$env:USERPROFILE\Desktop\freeze-report.txt"
    파일로 남긴다.
#>
[CmdletBinding()]
param(
    [string]$LogDir = (Join-Path $env:LOCALAPPDATA 'FreezeMonitor\logs'),
    [ValidateRange(1, 365)][int]$Days = 14,
    [ValidateRange(1, 500)][int]$Tail = 12,
    [ValidateRange(1, 240)][int]$WindowMin = 10
)

$ErrorActionPreference = 'Stop'
$Inv = [Globalization.CultureInfo]::InvariantCulture
$TsFormat = 'yyyy-MM-dd HH:mm:ss.fff'

function Format-Key([datetime]$t) { $t.ToString($TsFormat, $Inv) }
function ConvertFrom-Key([string]$s) { [datetime]::ParseExact($s, $TsFormat, $Inv) }

$files = @(Get-ChildItem -Path $LogDir -Filter 'freeze-*.csv' -ErrorAction SilentlyContinue | Sort-Object Name)
if (-not $files.Count) {
    Write-Output "기록 파일이 없다: $LogDir"
    Write-Output '기록기가 설치되어 있는지 Install-FreezeMonitor.ps1 -Status 로 확인한다.'
    exit 1
}
# freeze-20261121.csv, 기록기를 고친 뒤 같은 날 새로 연 freeze-20261121_2.csv 모두 날짜 8자리만 본다
function Get-FileDate($f) { [datetime]::ParseExact($f.BaseName.Substring(7, 8), 'yyyyMMdd', $Inv) }

$cache = @{}
function Get-Rows($f) {
    if (-not $cache.ContainsKey($f.FullName)) { $cache[$f.FullName] = @(Import-Csv -Path $f.FullName -Encoding UTF8) }
    return $cache[$f.FullName]
}

# 시각 문자열(yyyy-MM-dd HH:mm:ss.fff)은 글자 순서가 곧 시간 순서라 문자열로 비교한다
function Get-RowsBetween([datetime]$from, [datetime]$to) {
    $a = Format-Key $from; $b = Format-Key $to
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($f in $files) {
        $d = Get-FileDate $f
        if ($d -lt $from.Date -or $d -gt $to.Date) { continue }
        foreach ($r in (Get-Rows $f)) { if ($r.ts -ge $a -and $r.ts -le $b) { $out.Add($r) } }
    }
    return , $out.ToArray()
}

function ConvertTo-Numbers($rows, [string]$col) {
    $vals = New-Object System.Collections.Generic.List[double]
    foreach ($r in $rows) {
        $s = $r.$col
        if ([string]::IsNullOrEmpty($s)) { continue }
        foreach ($part in ($s -split '/')) {
            $v = 0.0
            if ([double]::TryParse($part, [Globalization.NumberStyles]::Float, $Inv, [ref]$v)) { $vals.Add($v) }
        }
    }
    return , $vals.ToArray()
}

$MaxCols = 'cpu_pct', 'cpu_max_core', 'dpc_pct', 'dpc_max_core', 'intr_pct', 'intr_max_core', 'dpcs_s', 'intrs_s',
    'c2_pct', 'c3_pct', 'pq_len', 'commit_mb', 'pool_np_mb', 'pool_p_mb', 'pages_s', 'handles', 'threads',
    'disk_rd_ms', 'disk_wr_ms', 'disk_q', 'disk_mbs', 'net_wifi_kbs', 'net_eth_kbs', 'ping_ms', 'tz_c', 'tz_throttle',
    'gpu_c', 'gpu_util', 'gpu_w'
$MinCols = 'mem_avail_mb', 'disk_idle_pct', 'perf_pct', 'mhz', 'tz_passive_pct'

function Get-Compare($window, $base, $last) {
    foreach ($c in @($MaxCols + $MinCols)) {
        $isMin = $MinCols -contains $c
        $w = ConvertTo-Numbers $window $c
        $b = ConvertTo-Numbers $base $c
        if (-not $w.Count -and -not $b.Count) { continue }
        $agg = { param($a) if (-not $a.Count) { '' } elseif ($isMin) { ($a | Measure-Object -Minimum).Minimum } else { ($a | Measure-Object -Maximum).Maximum } }
        [pscustomobject]@{
            '항목'        = $c
            '기준'        = if ($isMin) { '최소' } else { '최대' }
            '멈춤 전 구간' = & $agg $w
            '그 앞 1시간'  = & $agg $b
            '마지막 값'    = $last.$c
        }
    }
}

function Get-TopProcesses($rows) {
    $agg = @{}
    foreach ($r in $rows) {
        if ([string]::IsNullOrEmpty($r.top_cpu)) { continue }
        foreach ($e in ($r.top_cpu -split ';')) {
            $i = $e.LastIndexOf(':'); if ($i -lt 1) { continue }
            $name = $e.Substring(0, $i); $v = 0.0
            [void][double]::TryParse($e.Substring($i + 1), [Globalization.NumberStyles]::Float, $Inv, [ref]$v)
            if (-not $agg.ContainsKey($name)) { $agg[$name] = [pscustomobject]@{ '프로세스' = $name; '등장' = 0; '최대 CPU%' = 0.0 } }
            $agg[$name].'등장'++
            if ($v -gt $agg[$name].'최대 CPU%') { $agg[$name].'최대 CPU%' = $v }
        }
    }
    $agg.Values | Sort-Object '등장', '최대 CPU%' -Descending | Select-Object -First 8
}

# 마지막 줄들은 표 대신 한 줄 문자열로 쓴다.
# PS 5.1 의 Format-Table 은 출력을 넘겨받으면 -Width 를 무시하고 호스트 폭에 맞춰 열을 버린다.
function Format-TailLine($r) {
    $s = '{0} 화면{14} cpu{1} dpc최대{2} int최대{3} 메모리{4}MB 풀{5}MB 디스크r{6}/w{7}ms q{8} wifi{9}KB/s ping{10} 온도{11} gpu{12}C/{13}%/pcie{15}/팬{16}%' -f
        $r.ts.Substring(11, 8), $r.cpu_pct, $r.dpc_max_core, $r.intr_max_core, $r.mem_avail_mb, $r.pool_np_mb,
        $r.disk_rd_ms, $r.disk_wr_ms, $r.disk_q, $r.net_wifi_kbs, $r.ping_ms, $r.tz_c, $r.gpu_c, $r.gpu_util, $r.display,
        $r.gpu_pcie, $r.gpu_fan
    if ($r.top_cpu) { $s += " | $($r.top_cpu)" }
    if ($r.note) { $s += " | $($r.note)" }
    return $s
}

# ---- 기록 범위 ----
$first = (Get-Rows $files[0]) | Select-Object -First 1
$lastFile = $files[-1]
$lastLine = Get-Content -Path $lastFile.FullName -Tail 1
Write-Output '===== 기록 범위 ====='
Write-Output ("파일 {0}개, 처음 {1}, 마지막 {2}" -f $files.Count, $first.ts, ($lastLine -split ',')[0])
$starts = @(Select-String -Path ($files | ForEach-Object FullName) -Pattern ',start v' -SimpleMatch)
Write-Output ("기록기 시작(부팅·로그온) {0}번: {1}" -f $starts.Count, (($starts | Select-Object -Last 8 | ForEach-Object { ($_.Line -split ',')[0].Substring(5, 11) }) -join ', '))

# ---- 비정상 종료마다 ----
$since = (Get-Date).AddDays(-$Days)
# Kernel-Power 41 이 없고 6008(예기치 않은 종료)만 남는 경우도 있어서 둘을 합친다. 같은 부팅이면 41 을 쓴다.
$k41 = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $since } -ErrorAction SilentlyContinue)
$e6008 = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'EventLog'; Id = 6008; StartTime = $since } -ErrorAction SilentlyContinue)
$crashes = @(
    foreach ($e in $k41) {
        $x = [xml]$e.ToXml(); $d = @{}
        foreach ($f in $x.Event.EventData.Data) { $d[$f.Name] = $f.'#text' }
        [pscustomobject]@{ BootAt = $e.TimeCreated; Bug = ('BugcheckCode 0x{0:X}' -f [int64]$d['BugcheckCode']) }
    }
    foreach ($e in $e6008) {
        $t = $e.TimeCreated
        # 같은 부팅이면 41 과 6008 은 몇 초 차이다. 리셋 직후 또 멈추면 부팅 사이가 2분도 안 되니 넓게 잡지 않는다.
        if (-not ($k41 | Where-Object { [math]::Abs(($_.TimeCreated - $t).TotalSeconds) -lt 30 })) {
            [pscustomobject]@{ BootAt = $t; Bug = 'Kernel-Power 41 없음, 6008 만' }
        }
    }
) | Sort-Object BootAt
$boots = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-General'; Id = 12; StartTime = $since.AddDays(-30) } -ErrorAction SilentlyContinue |
        Sort-Object TimeCreated | ForEach-Object TimeCreated)

Write-Output ''
Write-Output ("===== 최근 {0}일 비정상 종료: {1}번 =====" -f $Days, $crashes.Count)
$n = 0
foreach ($c in $crashes) {
    $n++
    $bootAt = $c.BootAt
    $prevBoot = $boots | Where-Object { $_ -lt $bootAt.AddSeconds(-60) } | Select-Object -Last 1

    Write-Output ''
    Write-Output ("--- #{0} 다시 부팅 {1:yyyy-MM-dd HH:mm:ss} ({2}, 그 전 부팅 {3:MM-dd HH:mm}) ---" -f $n, $bootAt, $c.Bug, $prevBoot)

    # 부팅 시각보다 앞선 마지막 줄 = 멈춘 시각
    $key = Format-Key $bootAt.AddSeconds(-20)
    $lastRow = $null
    foreach ($f in ($files | Sort-Object Name -Descending)) {
        if ((Get-FileDate $f) -gt $bootAt.Date) { continue }
        if ($prevBoot -and (Get-FileDate $f) -lt $prevBoot.Date) { break }
        $cand = @((Get-Rows $f) | Where-Object { $_.ts -lt $key })
        if ($cand.Count) { $lastRow = $cand[-1]; break }
    }
    if (-not $lastRow -or ($prevBoot -and $lastRow.ts -lt (Format-Key $prevBoot))) {
        Write-Output '이 부팅 구간의 기록이 없다 (기록기 설치 전이거나 로그온 전에 멈췄다).'
        continue
    }
    $lastAt = ConvertFrom-Key $lastRow.ts
    Write-Output ("마지막 기록 {0} → 다시 부팅까지 {1:0.#}분 동안 아무것도 기록되지 않았다." -f $lastRow.ts, ($bootAt - $lastAt).TotalMinutes)

    $window = Get-RowsBetween $lastAt.AddMinutes(-$WindowMin) $lastAt
    $base = Get-RowsBetween $lastAt.AddMinutes(-$WindowMin - 60) $lastAt.AddMinutes(-$WindowMin)

    Write-Output ''
    Write-Output "[마지막 $Tail 줄]"
    foreach ($r in ($window | Select-Object -Last $Tail)) { Write-Output (Format-TailLine $r) }

    Write-Output ''
    Write-Output "[멈추기 전 $WindowMin 분 vs 그 앞 1시간]"
    Write-Output (Get-Compare $window $base $lastRow | Format-Table -AutoSize | Out-String -Width 200).TrimEnd()

    # 변수에 먼저 담는다. 함수 반환 배열을 바로 파이프에 넣으면 한 덩어리로 넘어가 개수가 1이 된다.
    $pings = ConvertTo-Numbers $window 'ping_ms'
    $fails = @($pings | Where-Object { $_ -lt 0 }).Count
    Write-Output ("게이트웨이 ping 실패: 멈춤 전 구간 {0}번 / {1}표본" -f $fails, $window.Count)

    $notes = @($window | Where-Object { $_.note } | ForEach-Object { "{0} {1}" -f $_.ts.Substring(11, 8), $_.note })
    if ($notes.Count) { Write-Output '메모:'; $notes | Select-Object -Last 10 | ForEach-Object { "  $_" } }

    $wifi = @($window | Where-Object { $_.wifi } | Select-Object -Last 1)
    if ($wifi.Count) { Write-Output ("마지막 Wi-Fi 상태: {0}" -f $wifi[0].wifi) }
    $sess = @($window | Where-Object { $_.sessions } | Select-Object -Last 1)
    if ($sess.Count) { Write-Output ("마지막 세션 상태: {0}" -f $sess[0].sessions) }
    # 화면이 이미 꺼져 있었는지, 켜지거나 꺼지는 순간 멈췄는지 본다
    if ($lastRow.PSObject.Properties.Name -contains 'display' -and $lastRow.display) {
        Write-Output ("멈출 때 모니터: {0}" -f $lastRow.display)
        $dayRows = Get-RowsBetween $lastAt.AddHours(-24) $lastAt
        $flip = @($dayRows | Where-Object { $_.note -match 'display=' } | Select-Object -Last 1)
        if ($flip.Count) {
            $m = [regex]::Match($flip[0].note, 'display=(\w*)@([\d:.]+)')
            $flipAt = ConvertFrom-Key ($flip[0].ts.Substring(0, 11) + $m.Groups[2].Value)
            Write-Output ("마지막 화면 전환: {0} → {1} ({2:0}초 전)" -f $m.Groups[2].Value, $m.Groups[1].Value, ($lastAt - $flipAt).TotalSeconds)
        }
    }

    Write-Output ''
    Write-Output "[멈추기 전 $WindowMin 분 CPU 상위 프로세스]"
    Write-Output (Get-TopProcesses $window | Format-Table -AutoSize | Out-String).TrimEnd()
}

# ---- 잠깐 멈췄다 풀린 흔적 ----
Write-Output ''
Write-Output '===== stall (기록기가 표본 간격의 3배 넘게 못 돈 구간) ====='
$stalls = @(Select-String -Path ($files | ForEach-Object FullName) -Pattern 'stall=' -SimpleMatch |
        Where-Object { $_.Line -notmatch 'qrestart|qerror|qend' })
if (-not $stalls.Count) { Write-Output '없음' }
foreach ($s in ($stalls | Select-Object -Last 30)) {
    $f = $s.Line -split ','
    $gap = [regex]::Match($s.Line, 'stall=([\d.]+)').Groups[1].Value
    Write-Output ("{0}  {1}초 멈춤  (cpu {2}%, dpc최대 {3}%, 디스크 읽기 {4}ms 쓰기 {5}ms)" -f $f[0], $gap, $f[3], $f[6], $f[27], $f[28])
}
