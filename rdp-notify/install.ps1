[CmdletBinding()]
param([switch]$Check)

function Test-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-RdpNotifyTask {
    Get-ScheduledTask -TaskName 'RdpNotify' -ErrorAction SilentlyContinue
}

function Get-ExpectedArguments {
    $psExe = (Get-Process -Id $PID).Path
    $xmlText = & $psExe -NoProfile -File "$PSScriptRoot\register.ps1" -PrintXml
    if ($LASTEXITCODE -ne 0) {
        throw "register.ps1 -PrintXml 종료 코드 $LASTEXITCODE"
    }
    if ($xmlText -is [array]) {
        $xmlText = $xmlText -join "`n"
    }
    $doc = [xml]$xmlText
    return [string]$doc.Task.Actions.Exec.Arguments
}

function Invoke-Register {
    # register.ps1 의 안내 문장은 버린다. install.ps1 은 결과 말로 시작하는 한 줄만 출력한다.
    $psExe = (Get-Process -Id $PID).Path
    & $psExe -NoProfile -File "$PSScriptRoot\register.ps1" *> $null
    return $LASTEXITCODE
}

function Get-TracePath {
    # 등록 흔적: 관리자 실행이 작업 상태를 맞춘 뒤 남기는, 일반 권한으로 읽을 수 있는 파일
    Join-Path $env:LOCALAPPDATA 'rdp-notify\state.json'
}

function Read-Trace {
    # 등록 흔적의 작업 인수. 파일이 없거나 읽지 못하면 $null.
    $path = Get-TracePath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return $null
    }
    try {
        $data = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
    } catch {
        return $null
    }
    if ($null -eq $data -or $data.arguments -isnot [string]) {
        return $null
    }
    return $data.arguments
}

function Write-Trace {
    # 작업 상태가 맞은 뒤에만 부른다. 실패해도 결과 말을 바꾸지 않는다.
    param([Parameter(Mandatory)][string]$Arguments)
    try {
        $path = Get-TracePath
        New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force -ErrorAction Stop | Out-Null
        $json = [ordered]@{ arguments = $Arguments } | ConvertTo-Json -Compress
        [System.IO.File]::WriteAllText($path, $json, [System.Text.UTF8Encoding]::new($false))
    } catch {
    }
}

function Remove-Trace {
    try {
        Remove-Item -LiteralPath (Get-TracePath) -Force -ErrorAction Stop
    } catch {
    }
}

function Get-TaskDiffReason {
    # 실제 작업과 기대 인수를 비교한 다른 점. 같으면 $null.
    param($Task, [string]$ExpectedArgs)
    if ($null -eq $Task) {
        return '작업 없음'
    }
    $actualArgs = $null
    if ($null -ne $Task.Actions) {
        $firstAction = @($Task.Actions)[0]
        if ($null -ne $firstAction) {
            $actualArgs = [string]$firstAction.Arguments
        }
    }
    if ($actualArgs -cne $ExpectedArgs) {
        return '작업 경로 다름'
    }
    if ("$($Task.State)" -eq 'Disabled') {
        return '작업 꺼짐'
    }
    return $null
}

function Test-EnvFile {
    Test-Path -LiteralPath (Join-Path $PSScriptRoot 'rdp-notify.env') -PathType Leaf
}

function Invoke-Main {
    param([switch]$Check)

    $isAdmin = Test-Admin
    if (-not $isAdmin -and -not $Check) {
        Write-Output '실패: 관리자 필요'
        return
    }

    if (-not $isAdmin) {
        # 일반 권한에서는 작업이 보이지 않는다. 관리자 실행이 남긴 등록 흔적으로 판정한다.
        $traceArgs = Read-Trace
        if ($null -eq $traceArgs) {
            Write-Output '확인 못 함: 관리자 필요'
            return
        }
    }

    $expectedArgs = Get-ExpectedArguments
    if ($isAdmin) {
        $diffReason = Get-TaskDiffReason -Task (Get-RdpNotifyTask) -ExpectedArgs $expectedArgs
    } elseif ($traceArgs -cne $expectedArgs) {
        $diffReason = '작업 경로 다름'
    } else {
        $diffReason = $null
    }

    $envPath = Join-Path $PSScriptRoot 'rdp-notify.env'
    $todoLine = "할 일: $envPath 만들기 (rdp-notify/README.md 설치 1~2번)"
    $hasEnv = Test-EnvFile

    # 작업 상태가 결과 말을 정하고, env 파일이 없으면 같은 줄 뒤에 ' · 할 일: …' 을 붙인다.
    $result = $null
    if ($null -ne $diffReason) {
        if ($Check) {
            $result = "다름 ($diffReason)"
        } else {
            $exitCode = Invoke-Register
            if ($exitCode -ne 0) {
                # 작업이 맞지 않으니 예전 등록 흔적을 지워 일반 권한 확인이 그대로로 읽지 않게 한다.
                Remove-Trace
                Write-Output "실패: register.ps1 종료 코드 $exitCode"
                return
            }
            $result = '바꿈 (작업 등록)'
        }
    }

    # 관리자 맞춤 실행이 작업 상태를 맞췄다(이미 맞았거나 방금 등록했다). -Check 는 읽기만 한다.
    if ($isAdmin -and -not $Check) {
        Write-Trace -Arguments $expectedArgs
    }

    if ($hasEnv) {
        if ($null -ne $result) { Write-Output $result } else { Write-Output '그대로' }
    } elseif ($null -ne $result) {
        Write-Output "$result · $todoLine"
    } else {
        Write-Output $todoLine
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    # bash 등에서 pwsh -File 로 부를 때 콘솔 코드 페이지와 상관없이 한국어 한 줄이 깨지지 않게,
    # 실행하는 동안만 출력 인코딩을 BOM 없는 UTF-8 로 두고 끝나면(실패 포함) 되돌린다.
    $savedOutputEncoding = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        Invoke-Main -Check:$Check
    } finally {
        [Console]::OutputEncoding = $savedOutputEncoding
    }
}
