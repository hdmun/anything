# freeze-monitor

PC 가 블루스크린 없이 멈춰서 리셋해야 할 때, **멈추기 직전 상태**를 남기고 모아 보는 도구다. 관리자 권한 없이 돈다.

- 기록기(`FreezeMonitor.ps1`)가 2초마다 CSV 한 줄을 쓴다. 줄마다 디스크까지 내려써서(write-through) 강제 리셋 뒤에도 마지막 줄이 남는다.
- 보고서(`Get-FreezeReport.ps1`)가 비정상 종료(Kernel-Power 41)마다 마지막 기록, 멈추기 전 10분과 그 앞 1시간의 비교, CPU 상위 프로세스를 보여 준다.
- 덤프 설정(`Enable-HangDump.ps1`, 선택, 관리자)을 켜면 멈춘 순간 키보드로 블루스크린을 일으켜 커널 덤프를 남길 수 있다.

## 설치 (약 1분)

일반 PowerShell 창에서:

```powershell
cd C:\workspace\anything\freeze-monitor
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-FreezeMonitor.ps1
```

- `FreezeMonitor.ps1`을 `%LOCALAPPDATA%\FreezeMonitor`로 복사한다. 저장소에서 브랜치를 바꿔도 기록기가 사라지지 않게 하려는 것이다.
- `HKCU\...\Run`에 `FreezeMonitor` 값을 만들어 로그온할 때마다 숨은 창으로 띄운다.
- 저장소에서 직접 띄운 기록기가 돌고 있으면 멈추고 설치본으로 다시 띄운다.
- 마지막에 `실행 중: PID ...`와 `마지막 기록: ... (몇 초 전)`이 나오면 성공이다.

상태만 보려면 `-Status`를 붙인다.

## 멈췄을 때 순서

리셋하기 전에 1분만 쓴다. 이 결과가 원인을 가르는 가장 큰 단서다.

1. **화면**을 기억한다: 마지막 화면 그대로인지, 검은 화면인지, 소리가 반복되는지, 팬이 도는지.
2. 키보드 **NumLock**을 몇 번 누른다. LED가 바뀌면 Windows 커널과 USB 입력이 아직 살아 있다는 뜻이다(USB 키보드의 LED는 Windows가 켜고 끈다). 안 바뀌어도 하드웨어 정지로 단정하지 않는다. USB 스택만 걸려도 똑같이 보인다.
3. 다른 기기에서 이 PC로 **ping**을 보낸다. 응답이 오면 네트워크 스택이 살아 있다.
4. 덤프 설정을 켜 두었다면 **오른쪽 Ctrl을 누른 채 Scroll Lock을 두 번** 누른다. 블루스크린이 뜨면 100%까지 기다린다.
5. 1분 넘게 아무 반응이 없으면 리셋한다.
6. 다시 로그온한 뒤 보고서를 본다:

   ```powershell
   cd C:\workspace\anything\freeze-monitor
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Get-FreezeReport.ps1 | Out-File "$env:USERPROFILE\Desktop\freeze-report.txt"
   ```

## 보고서

`Get-FreezeReport.ps1`이 보여 주는 것:

| 부분 | 뜻 |
|---|---|
| 마지막 기록 → 다시 부팅까지 N분 | 마지막 줄의 시각이 멈춘 시각이다(오차는 2초 정도) |
| 마지막 N 줄 | 멈추기 직전 CPU·DPC·메모리·디스크·Wi-Fi·ping·온도·GPU·상위 프로세스 |
| 멈추기 전 10분 vs 그 앞 1시간 | 값이 튀었는지(최대, 메모리는 최소) 비교한다 |
| 게이트웨이 ping 실패 | 멈추기 전 네트워크가 먼저 끊겼는지 본다 |
| 멈출 때 모니터, 마지막 화면 전환 | 화면이 이미 꺼져 있었는지, 켜지거나 꺼지는 순간 멈췄는지 본다 |
| stall | 기록기가 6초 넘게 못 돈 구간이다. 잠깐 멈췄다 풀린 흔적이다 |

옵션: `-Days 30`(볼 기간), `-Tail 20`(마지막 줄 수), `-WindowMin 30`(비교 구간), `-LogDir <폴더>`.

## (선택) 멈춘 순간 덤프 남기기

관리자 창(`Win + X` → **터미널(관리자)**)에서 켜고 **다시 부팅**한다:

```powershell
cd C:\workspace\anything\freeze-monitor
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Enable-HangDump.ps1
```

- 키보드 강제 블루스크린(`kbdhid`·`i8042prt`의 `CrashOnCtrlScroll=1`)을 켠다.
- 덤프 종류를 작은 덤프(3)에서 커널 메모리 덤프(2)로 바꾼다. 페이지 파일이 2GB 고정이라 커널 덤프가 들어가지 않으므로 전용 덤프 파일(`C:\FreezeMonitorDump.sys`, 8GB)을 둔다.
- 바꾸기 전 값은 `%ProgramData%\FreezeMonitor\hangdump-backup.json`에 남는다. 되돌리려면 `-Revert`를 붙여 실행한다. 지금 값만 보려면 `-Show`를 붙인다(관리자 권한 필요 없음).
- 덤프가 생기면 다음 부팅 때 `C:\Windows\MEMORY.DMP`가 된다. WinDbg에서 `!analyze -v`, `!locks`, `!running -ti`로 걸린 드라이버를 찾는다.
- **켜고 다시 부팅한 뒤 멀쩡할 때 한 번 일부러 눌러 본다.** 블루스크린 뒤 `C:\Windows\MEMORY.DMP`가 생기면 준비가 끝난 것이다. 이 확인을 건너뛰면, 실제로 멈췄을 때 덤프가 안 남아도 설정 문제인지 정지 때문인지 알 수 없다. 누르기 전에 열린 문서는 저장한다.
- 키보드에 Scroll Lock이 없으면 Microsoft 문서 "Forcing a system crash from the keyboard"의 `Dump1Keys`·`Dump2Key`로 다른 키 조합을 정한다.
- 보드에 PS/2 포트가 있으면 PS/2 키보드를 꽂아 두는 편이 더 잘 가른다. PS/2 입력은 USB 스택을 거치지 않는다. 스크립트가 `i8042prt`도 같이 켠다.

결과 읽기:

| Ctrl + Scroll Lock 두 번 | 뜻 |
|---|---|
| 블루스크린이 뜨고 덤프가 생긴다 | 커널은 살아 있었다. 드라이버 교착 쪽이다. 덤프에 원인 드라이버가 보인다 |
| 아무 반응이 없다 | **판단을 미룬다.** 하드웨어(메모리·전원·보드)가 섰을 수도 있다. 하지만 USB 키보드는 USB 스택을 거치므로, USB 쪽 드라이버(예: USB Wi-Fi)가 CPU를 높은 우선순위에서 붙잡아도 똑같이 보인다. PS/2 키보드에서도 반응이 없으면 하드웨어 쪽에 더 무게가 실린다 |

## 재현 시험: 모니터 껐다 켜기

"화면이 꺼지거나 켜지는 순간 멈춘다"는 가설을 몇 분 안에 시험한다. **PC가 멈출 수 있으니 작업을 저장한 뒤 PC 앞에서 실행한다.** RDP 안에서는 실제 모니터가 꺼지지 않아 실행하지 않고 끝낸다.

```powershell
cd C:\workspace\anything\freeze-monitor
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Test-DisplayCycle.ps1
```

- **처음에는 `-Cycles 2`로** 모니터가 실제로 꺼졌다가 다시 켜지는지만 확인한다. 아직 실제로 모니터를 꺼 본 적이 없는 스크립트다(`-DryRun`으로만 시험했다).
- 기본값은 모니터를 끄고(15초) 마우스를 1픽셀 움직여 켜기(10초)를 20번 되풀이한다. 약 9분 걸린다.
- PC 앞(콘솔)인지는 실시간 값(`SM_REMOTESESSION`, `qwinsta`)으로 판단한다. `$env:SESSIONNAME`은 RDP로 로그온했다 콘솔로 돌아오면 옛 값이 남아서 쓰지 않는다.
- 재현됐다고 하려면 카드를 단 채로 적어도 두 번 멈춰야 한다.
- 더 세게 하려면 `-Cycles 60 -OffSec 30`을 쓴다. 모니터가 깊은 대기 상태에 들어갈 만큼 오래 꺼 둔다.
- 단계마다 `%LOCALAPPDATA%\FreezeMonitor\logs\display-cycle-YYYYMMDD.txt`에 바로 내려쓴다. 멈추면 마지막 줄이 몇 번째, 끄던 중인지 켜던 중인지를 알려 준다.
- 기록기가 돌고 있어야 멈추기 직전 상태가 같이 남는다. 돌고 있지 않으면 시작할 때 알려 준다.
- 모니터를 건드리지 않고 기록만 써 보려면 `-DryRun -Cycles 2 -OffSec 3 -OnSec 3`을 쓴다.

멈추면 그래픽카드를 빼고 내장 그래픽으로 같은 시험을 한다.

## 기록 열

`%LOCALAPPDATA%\FreezeMonitor\logs\freeze-YYYYMMDD.csv`. 14일이 지난 파일은 기록기가 지운다. 하루 약 15MB다.

| 열 | 뜻 |
|---|---|
| `ts`, `uptime_s` | 표본 시각, 부팅 뒤 지난 초 |
| `note` | `start`(기록기 시작), `stall=초`(기록기가 못 돈 시간), `qrestart`·`qerror`·`qend`(카운터 쿼리를 다시 엶. 이때 생긴 간격은 stall 이 아니다), `gpu-timeout`(nvidia-smi 가 5초 안에 답하지 않음), `gpu-err=문구`(nvidia-smi 오류. "GPU is lost"면 카드가 버스에서 떨어진 것이다), `display=off@시각`(모니터 전환) |
| `cpu_pct`, `cpu_max_core` | 전체 CPU %, 가장 바쁜 논리 코어 % |
| `dpc_pct`, `dpc_max_core`, `intr_pct`, `intr_max_core`, `dpcs_s`, `intrs_s` | DPC·인터럽트에 쓴 시간. 드라이버가 CPU를 붙잡으면 한 코어에서 튄다 |
| `c1_pct`, `c2_pct`, `c3_pct`, `perf_pct`, `mhz` | 유휴 C-state 비율, 정격 대비 성능 %, 클럭 |
| `pq_len`, `ctxsw_s` | 대기 스레드 수, 초당 문맥 전환 |
| `mem_avail_mb`, `commit_mb`, `commit_limit_mb`, `pool_np_mb`, `pool_p_mb`, `pages_s` | 남은 메모리, 커밋, 커널 풀(드라이버 누수면 늘어난다), 페이징 |
| `handles`, `threads`, `procs` | 전체 핸들·스레드·프로세스 수 |
| `disk_rd_ms`, `disk_wr_ms`, `disk_q`, `disk_idle_pct`, `disk_mbs` | 디스크 평균 지연, 큐 길이, 유휴 %, 처리량 |
| `net_wifi_kbs`, `net_eth_kbs`, `ping_ms` | Wi-Fi·유선 처리량, 게이트웨이 ping(ms, `-1` 응답 없음, `-2` 경로 없음) |
| `tz_c`, `tz_passive_pct`, `tz_throttle` | ACPI 열 영역 온도(CPU 코어 온도는 아니다), 열 제한 %, 스로틀 이유 |
| `gpu_c`, `gpu_util`, `gpu_w`, `gpu_mhz`, `gpu_mem_mb`, `gpu_pstate` | nvidia-smi 값. 10초마다 |
| `gpu_pcie`, `gpu_fan` | GPU PCIe 세대x폭(정상이면 `3x16`, 떨어지면 접촉 불량 신호), 팬 % |
| `wifi` | `상태/신호/수신 속도`. 10초마다 |
| `sessions` | 콘솔·RDP 세션 상태. 30초마다 |
| `top_cpu`, `top_mem` | CPU 상위 5(전체 대비 %), 메모리 상위 3(MB). 10초마다, CPU 50% 넘으면 매번 |
| `display` | 실제 모니터(콘솔 화면) 상태 `on`·`off`·`dim`. 바뀌면 `note`에 `display=off@시:분:초.밀리초`가 남는다. RDP로 접속하면 콘솔이 잠기고 모니터가 곧 꺼지므로 `off`가 흔하다 |

기록기를 고쳐 열 구성이 바뀌면, 같은 날 파일이 있어도 `freeze-YYYYMMDD_2.csv`처럼 새 파일에 쓴다. 보고서는 둘 다 읽는다.

## 제거

```powershell
cd C:\workspace\anything\freeze-monitor
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-FreezeMonitor.ps1 -Uninstall
```

자동 실행을 지우고 기록기를 멈춘다. 기록 파일은 남긴다. 덤프 설정을 켰다면 관리자 창에서 `Enable-HangDump.ps1 -Revert`도 실행한다.

## 바꿀 때

- `.ps1`은 UTF-8 **BOM 포함**으로 저장한다. Windows PowerShell 5.1은 BOM 없는 파일의 한글을 깨뜨린다.
- `FreezeMonitor.ps1`을 고치면 `Install-FreezeMonitor.ps1`을 다시 실행해야 설치본에 반영된다.
- 시험할 때는 설치본과 겹치지 않게 이름과 폴더를 바꾼다: `.\FreezeMonitor.ps1 -MaxSamples 5 -LogDir $env:TEMP\fm-test -InstanceName FreezeMonitorTest`

## 파일

| 파일 | 역할 |
|---|---|
| `FreezeMonitor.ps1` | 기록기. 2초마다 CSV 한 줄 |
| `Install-FreezeMonitor.ps1` | 설치·제거·상태(`-Uninstall`, `-Status`) |
| `Get-FreezeReport.ps1` | 비정상 종료마다 직전 기록을 모아 보여 준다 |
| `Enable-HangDump.ps1` | 키보드 강제 블루스크린과 커널 덤프를 켠다(관리자). `-Revert`, `-Show` |
| `Test-DisplayCycle.ps1` | 모니터 껐다 켜기를 되풀이해 멈춤을 재현해 본다(PC 앞에서) |