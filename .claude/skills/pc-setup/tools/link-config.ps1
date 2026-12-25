# 설정 파일을 저장소 정본에 연결하는 단독 스크립트.
# 사용: pwsh -NoProfile -File link-config.ps1 -Source <정본 파일> -Target <원래 자리> -Mode GitInclude [-Check]
#   GitInclude : Target(로컬 gitconfig) 맨 위 [include] 에 Source 를 불러오는 path 줄이 있게 한다.
# 표준 출력에 한 줄(그대로 | 다름: … | 바꿈: … | 실패: …)을 쓰고, 실패면 종료 코드 1, 나머지는 0 이다.
param(
    [string]$Source,
    [string]$Target,
    [string]$Mode,
    [switch]$Check
)

function Resolve-SetupFullPath {
    param([Parameter(Mandatory)][string]$Path)
    $unresolved = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    return [System.IO.Path]::GetFullPath($unresolved)
}

function Expand-SetupPath {
    # '~' 로 시작하면 $HOME 으로, '$env:<이름>' 은 그 환경 변수 값으로 바꾼다. 경로 구분자는 '\' 로 맞춘다.
    param([Parameter(Mandatory)][string]$Path)

    if ($Path -eq '~') {
        $Path = $HOME
    } elseif ($Path.StartsWith('~/') -or $Path.StartsWith('~\')) {
        $Path = $HOME + $Path.Substring(1)
    }

    $pattern = '\$env:([A-Za-z_][A-Za-z0-9_]*)'
    foreach ($m in [regex]::Matches($Path, $pattern)) {
        $varName = $m.Groups[1].Value
        if ($null -eq [System.Environment]::GetEnvironmentVariable($varName)) {
            throw "환경 변수 '$varName' 이 없다"
        }
    }
    $Path = [regex]::Replace($Path, $pattern, {
        param($m)
        [System.Environment]::GetEnvironmentVariable($m.Groups[1].Value)
    })

    return $Path.Replace('/', '\')
}

function Get-SourceKey {
    # 경로가 다른 기존 [include] 줄을 알아보는 끝부분: Source 전체 경로의 끝 세 부분('/' 로 잇는다).
    param([Parameter(Mandatory)][string]$Source)
    $parts = @($Source -split '[/\\]' | Where-Object { $_ -ne '' })
    $take = [Math]::Min(3, $parts.Count)
    return ($parts[($parts.Count - $take)..($parts.Count - 1)] -join '/')
}

function Invoke-GitIncludeFile {
    # Destination(로컬 gitconfig) 맨 위 [include] 에 Source 를 불러오는 줄이 있게 한다 → @{ Status; Detail }
    param(
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$SourceKey,   # 경로가 다른 기존 줄을 알아보는 끝부분
        [bool]$Check
    )

    $destPath = Resolve-SetupFullPath -Path $Destination
    $sourceFull = Resolve-SetupFullPath -Path $Source
    $desiredForward = $sourceFull.Replace('\', '/')
    $normalizedSourceKey = $SourceKey.Replace('\', '/')
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)

    if (-not (Test-Path -LiteralPath $destPath -PathType Leaf)) {
        if ($Check) {
            return @{ Status = '다름'; Detail = '파일 없음' }
        }
        $content = "[include]`npath = `"$desiredForward`"`n"
        [System.IO.File]::WriteAllText($destPath, $content, $utf8NoBom)
        return @{ Status = '바꿈'; Detail = '새 파일에 [include] 넣음' }
    }

    $raw = [System.IO.File]::ReadAllText($destPath, $utf8NoBom)
    $idxRN = $raw.IndexOf("`r`n")
    $idxN = $raw.IndexOf("`n")
    $nl = if ($idxRN -ge 0 -and ($idxRN + 1) -eq $idxN) { "`r`n" } else { "`n" }

    $lines = $raw -split "`r?`n"
    $inInclude = $false
    $matchedKeyLineIndex = -1

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $trimmed = $lines[$i].Trim()
        if ($trimmed -eq '' -or $trimmed.StartsWith('#') -or $trimmed.StartsWith(';')) {
            continue
        }
        if ($trimmed -match '^\[\s*([^\]]+?)\s*\](?:\s*[#;].*)?$') {
            $inInclude = ($Matches[1].Trim() -ieq 'include')
            continue
        }
        if ($inInclude -and $trimmed -match '^(?i)path\s*=\s*(.*)$') {
            $val = $Matches[1].Trim()
            if ($val.Length -ge 2 -and $val.StartsWith('"') -and $val.EndsWith('"')) {
                $val = $val.Substring(1, $val.Length - 2).Trim()
            }
            $normVal = $val.Replace('\', '/')
            if ($normVal -ieq $desiredForward) {
                return @{ Status = '그대로'; Detail = '' }
            }
            if ($matchedKeyLineIndex -lt 0 -and $normVal.EndsWith($normalizedSourceKey, [System.StringComparison]::OrdinalIgnoreCase)) {
                $matchedKeyLineIndex = $i
            }
        }
    }

    if ($matchedKeyLineIndex -ge 0) {
        if ($Check) {
            return @{ Status = '다름'; Detail = '경로 다름' }
        }
        $origLine = $lines[$matchedKeyLineIndex]
        if ($origLine -match '^(\s*(?i)path\s*=\s*)(.*)$') {
            $lines[$matchedKeyLineIndex] = "$($Matches[1])`"$desiredForward`""
        } else {
            $lines[$matchedKeyLineIndex] = "`tpath = `"$desiredForward`""
        }
        $updated = $lines -join $nl
        [System.IO.File]::WriteAllText($destPath, $updated, $utf8NoBom)
        return @{ Status = '바꿈'; Detail = '[include] 경로 고침' }
    }

    if ($Check) {
        return @{ Status = '다름'; Detail = '불러오는 줄 없음' }
    }

    $prefix = "[include]${nl}`tpath = `"$desiredForward`"${nl}"
    $newContent = $prefix + $raw
    [System.IO.File]::WriteAllText($destPath, $newContent, $utf8NoBom)
    return @{ Status = '바꿈'; Detail = '맨 위에 [include] 넣음' }
}

function Format-ResultLine {
    param([hashtable]$Result)
    if ($Result.Status -eq '그대로') {
        return '그대로'
    }
    return "$($Result.Status): $($Result.Detail)"
}

function Invoke-Main {
    # 매개변수 검사·경로 펼침·예외 처리를 맡는다 → [pscustomobject]@{ Line; ExitCode }
    param(
        [string]$Source,
        [string]$Target,
        [string]$Mode,
        [switch]$Check
    )

    $fail = { param($reason) [pscustomobject]@{ Line = "실패: $reason"; ExitCode = 1 } }

    try {
        foreach ($pair in @(@('Source', $Source), @('Target', $Target), @('Mode', $Mode))) {
            if ([string]::IsNullOrWhiteSpace($pair[1])) {
                return (& $fail "$($pair[0]) 가 없다")
            }
        }
        if ($Mode -ne 'GitInclude') {
            return (& $fail 'Mode 는 GitInclude 만 쓴다')
        }

        $sourceFull = Resolve-SetupFullPath -Path $Source
        if (-not (Test-Path -LiteralPath $sourceFull -PathType Leaf)) {
            return (& $fail "정본 파일이 없다: $Source")
        }
        $destination = Expand-SetupPath -Path $Target

        $result = Invoke-GitIncludeFile -Destination $destination -Source $sourceFull -SourceKey (Get-SourceKey $sourceFull) -Check $Check.IsPresent
    } catch {
        return (& $fail $_.Exception.Message)
    }

    $code = if ($result.Status -eq '실패') { 1 } else { 0 }
    return [pscustomobject]@{ Line = (Format-ResultLine $result); ExitCode = $code }
}

if ($MyInvocation.InvocationName -ne '.') {
    # bash 등 콘솔 코드 페이지가 UTF-8 이 아닌 곳에서 불러도 한국어 한 줄이 깨지지 않게, 실행 동안만 출력 인코딩을 BOM 없는 UTF-8 로 둔다.
    $savedOutputEncoding = [Console]::OutputEncoding
    $exitCode = 1
    try {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $outcome = Invoke-Main -Source $Source -Target $Target -Mode $Mode -Check:$Check
        [Console]::Out.WriteLine($outcome.Line)
        [Console]::Out.Flush()
        $exitCode = $outcome.ExitCode
    } finally {
        [Console]::OutputEncoding = $savedOutputEncoding
    }
    exit $exitCode
}
