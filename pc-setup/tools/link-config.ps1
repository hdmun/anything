# 설정 파일을 저장소 정본에 연결하는 단독 스크립트.
# 사용: pwsh -NoProfile -File link-config.ps1 -Source <정본 파일> -Target <원래 자리> -Mode Link|GitInclude|JsonMerge [-Check]
#   Link       : Target 에 Source 를 가리키는 심볼릭 링크가 있게 한다. 내용이 다른 기존 파일은 <Target>.bak-<yyyyMMdd-HHmmss> 로 백업한다.
#   GitInclude : Target(로컬 gitconfig) 맨 위 [include] 에 Source 를 불러오는 path 줄이 있게 한다.
#   JsonMerge  : Target 이 일반 파일(로컬 파일)이고 Source(JSON) 의 값을 모두 담게 한다. 앱이 Target 을 다시 써도 정본은 그대로다.
#                배열 항목은 guid·id·name 가운데 먼저 있는 키로 맞춰 보고, 순서·서식·주석·정본에 없는 값은 따지지 않는다.
#                없는 값만 합친다(그 전 파일은 <Target>.bak-<yyyyMMdd-HHmmss> 로 백업). Target 이 링크면 링크를 지우고 링크 내용에 정본 값을 합친 로컬 파일로 바꾼다.
# 표준 출력에 한 줄(그대로 | 다름: … | 바꿈: … | 실패: …)을 쓰고, 실패면 종료 코드 1, 나머지는 0 이다.
param(
    [string]$Source,
    [string]$Target,
    [string]$Mode,
    [switch]$Check
)

function Get-BackupStamp {
    (Get-Date).ToString('yyyyMMdd-HHmmss')
}

function New-SymbolicLink {
    param(
        [string]$Path,
        [string]$Target
    )
    New-Item -ItemType SymbolicLink -Path $Path -Target $Target -Force -ErrorAction Stop | Out-Null
}

function Test-DeveloperMode {
    # HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock 의 AllowDevelopmentWithoutDevLicense 가 1 이면 $true
    try {
        $regPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
        if (-not (Test-Path -LiteralPath $regPath)) {
            return $false
        }
        $val = (Get-ItemProperty -LiteralPath $regPath -Name 'AllowDevelopmentWithoutDevLicense' -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense
        return ($val -eq 1)
    } catch {
        return $false
    }
}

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

function New-LinkWithFallback {
    param(
        [string]$Path,
        [string]$Target
    )
    try {
        New-SymbolicLink -Path $Path -Target $Target
        return @{ Status = '바꿈'; Detail = '링크 만듦' }
    } catch {
        if (-not (Test-DeveloperMode)) {
            return @{ Status = '실패'; Detail = 'Developer Mode 꺼짐' }
        }
        return @{ Status = '실패'; Detail = "링크를 만들지 못했다: $($_.Exception.Message)" }
    }
}

function Test-SameFileBytes {
    param(
        [string]$PathA,
        [string]$PathB
    )
    $bytesA = [System.IO.File]::ReadAllBytes($PathA)
    $bytesB = [System.IO.File]::ReadAllBytes($PathB)
    if ($bytesA.Length -ne $bytesB.Length) {
        return $false
    }
    for ($i = 0; $i -lt $bytesA.Length; $i++) {
        if ($bytesA[$i] -ne $bytesB[$i]) {
            return $false
        }
    }
    return $true
}

function Invoke-LinkFile {
    # Destination 에 Source 를 가리키는 symlink 가 있게 한다 → @{ Status; Detail }
    param(
        [Parameter(Mandatory)][string]$Destination,   # 펼친 원래 자리 전체 경로
        [Parameter(Mandatory)][string]$Source,        # 저장소 정본 전체 경로
        [bool]$Check
    )

    $destPath = Resolve-SetupFullPath -Path $Destination
    $sourceFull = Resolve-SetupFullPath -Path $Source
    $parentDir = Split-Path -Parent $destPath

    $destItem = Get-Item -LiteralPath $destPath -Force -ErrorAction SilentlyContinue

    if ($null -eq $destItem) {
        if ($Check) {
            return @{ Status = '다름'; Detail = '없음' }
        }
        if (-not [string]::IsNullOrEmpty($parentDir) -and -not (Test-Path -LiteralPath $parentDir -PathType Container)) {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
        return New-LinkWithFallback -Path $destPath -Target $sourceFull
    }

    if ($destItem.LinkType -eq 'SymbolicLink') {
        $rawTarget = @($destItem.Target)[0]
        $resolvedTarget = $null
        if (-not [string]::IsNullOrEmpty($rawTarget)) {
            if ([System.IO.Path]::IsPathRooted($rawTarget)) {
                $resolvedTarget = [System.IO.Path]::GetFullPath($rawTarget)
            } else {
                $resolvedTarget = [System.IO.Path]::GetFullPath((Join-Path $parentDir $rawTarget))
            }
        }

        if (($null -ne $resolvedTarget) -and ($resolvedTarget -ieq $sourceFull) -and (Test-Path -LiteralPath $resolvedTarget)) {
            return @{ Status = '그대로'; Detail = '' }
        }

        if ($Check) {
            return @{ Status = '다름'; Detail = '다른 곳을 가리키는 링크' }
        }
        Remove-Item -LiteralPath $destPath -Force
        return New-LinkWithFallback -Path $destPath -Target $sourceFull
    }

    if ($destItem.PSIsContainer) {
        return @{ Status = '실패'; Detail = '링크 자리에 폴더가 있다' }
    }

    if ($Check) {
        return @{ Status = '다름'; Detail = '일반 파일' }
    }

    if (Test-SameFileBytes -PathA $destPath -PathB $sourceFull) {
        Remove-Item -LiteralPath $destPath -Force
        return New-LinkWithFallback -Path $destPath -Target $sourceFull
    }

    $stamp = Get-BackupStamp
    $backupPath = "${destPath}.bak-${stamp}"
    Move-Item -LiteralPath $destPath -Destination $backupPath -Force
    $linkResult = New-LinkWithFallback -Path $destPath -Target $sourceFull
    if ($linkResult.Status -eq '실패') {
        return $linkResult
    }
    return @{ Status = '바꿈'; Detail = "링크 만듦 (백업: $backupPath)" }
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

function Read-JsonNode {
    # JSON 파일(주석·끝 쉼표 허용) → JsonNode. 빈 파일은 빈 객체다.
    param([Parameter(Mandatory)][string]$Path)
    $text = [System.IO.File]::ReadAllText($Path, [System.Text.UTF8Encoding]::new($false))
    if ([string]::IsNullOrWhiteSpace($text)) {
        return , ([System.Text.Json.Nodes.JsonObject]::new())
    }
    $docOptions = [System.Text.Json.JsonDocumentOptions]::new()
    $docOptions.CommentHandling = [System.Text.Json.JsonCommentHandling]::Skip
    $docOptions.AllowTrailingCommas = $true
    return , ([System.Text.Json.Nodes.JsonNode]::Parse($text, [System.Text.Json.Nodes.JsonNodeOptions]::new(), $docOptions))
}

function Get-InnermostMessage {
    param([System.Exception]$Exception)
    while ($null -ne $Exception.InnerException) { $Exception = $Exception.InnerException }
    return $Exception.Message
}

function ConvertTo-JsonText {
    # JsonNode → 들여쓰기 4칸, 한글을 그대로 둔 글
    param([Parameter(Mandatory)]$Node)
    $options = [System.Text.Json.JsonSerializerOptions]::new()
    $options.WriteIndented = $true
    $options.IndentSize = 4
    $options.Encoder = [System.Text.Encodings.Web.JavaScriptEncoder]::UnsafeRelaxedJsonEscaping
    return $Node.ToJsonString($options) + [Environment]::NewLine
}

function Write-JsonText {
    # 글 → BOM 없는 UTF-8 파일
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Text)
    [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}

function Get-JsonItemKey {
    # 배열 항목을 알아보는 키('guid=…' 등). 없으면 $null.
    param($Node)
    if ($Node -isnot [System.Text.Json.Nodes.JsonObject]) {
        return $null
    }
    foreach ($name in @('guid', 'id', 'name')) {
        $value = $null
        if ($Node.TryGetPropertyValue($name, [ref]$value) -and $value -is [System.Text.Json.Nodes.JsonValue]) {
            return "$name=$($value.ToJsonString())"
        }
    }
    return $null
}

function Find-JsonArrayMatch {
    # Local 배열에서 Want 항목에 맞는 자리 → 번호(없으면 -1). 키가 있으면 같은 키, 없으면 Want 를 담은 항목.
    # 같은 키가 여럿이면(한 동작에 키 바인딩 여럿 등) Want 를 이미 담은 항목을 먼저 고른다.
    param([System.Text.Json.Nodes.JsonArray]$Local, $Want)
    $key = Get-JsonItemKey $Want
    $firstSameKey = -1
    for ($i = 0; $i -lt $Local.Count; $i++) {
        if ($null -ne $key -and (Get-JsonItemKey $Local[$i]) -ne $key) {
            continue
        }
        if (Test-JsonContains -Local $Local[$i] -Want $Want) {
            return $i
        }
        if ($null -ne $key -and $firstSameKey -lt 0) {
            $firstSameKey = $i
        }
    }
    return $firstSameKey
}

function Get-JsonMissing {
    # Want 의 값 가운데 Local 에 없는(다른) 것의 경로를 하나씩 낸다. 받는 쪽은 @() 로 감싼다.
    param($Local, $Want, [string]$Path = '')
    if ($Want -is [System.Text.Json.Nodes.JsonObject]) {
        if ($Local -isnot [System.Text.Json.Nodes.JsonObject]) {
            return $(if ($Path) { $Path } else { '(전체)' })
        }
        $missing = @(foreach ($kv in $Want) {
                $childPath = if ($Path) { "$Path.$($kv.Key)" } else { $kv.Key }
                $value = $null
                if (-not $Local.TryGetPropertyValue($kv.Key, [ref]$value)) {
                    $childPath
                } else {
                    Get-JsonMissing -Local $value -Want $kv.Value -Path $childPath
                }
            })
        return $missing
    }
    if ($Want -is [System.Text.Json.Nodes.JsonArray]) {
        if ($Local -isnot [System.Text.Json.Nodes.JsonArray]) {
            return $Path
        }
        $missing = @(for ($i = 0; $i -lt $Want.Count; $i++) {
                $item = $Want[$i]
                $key = Get-JsonItemKey $item
                $childPath = if ($null -ne $key) { "$Path[$($key.Replace('"', ''))]" } else { "$Path[$i]" }
                $index = Find-JsonArrayMatch -Local $Local -Want $item
                if ($index -lt 0) {
                    $childPath
                } elseif ($null -ne $key) {
                    Get-JsonMissing -Local $Local[$index] -Want $item -Path $childPath
                }
            })
        return $missing
    }
    if ([System.Text.Json.Nodes.JsonNode]::DeepEquals($Local, $Want)) {
        return
    }
    return $Path
}

function Test-JsonContains {
    param($Local, $Want)
    return (@(Get-JsonMissing -Local $Local -Want $Want).Count -eq 0)
}

function Copy-JsonNode {
    param($Node)
    if ($null -eq $Node) { return $null }
    return , $Node.DeepClone()
}

function Merge-JsonNode {
    # Local 에 Want 의 값을 합친 노드. Local 을 고쳐 돌려주거나, 바꿔 넣을 새 노드를 돌려준다.
    param($Local, $Want)
    if ($Want -is [System.Text.Json.Nodes.JsonObject] -and $Local -is [System.Text.Json.Nodes.JsonObject]) {
        foreach ($kv in $Want) {
            $current = $null
            if ($Local.TryGetPropertyValue($kv.Key, [ref]$current)) {
                $merged = Merge-JsonNode -Local $current -Want $kv.Value
                if (-not [object]::ReferenceEquals($merged, $current)) {
                    $Local[$kv.Key] = $merged
                }
            } else {
                $Local[$kv.Key] = Copy-JsonNode $kv.Value
            }
        }
        return , $Local
    }
    if ($Want -is [System.Text.Json.Nodes.JsonArray] -and $Local -is [System.Text.Json.Nodes.JsonArray]) {
        foreach ($item in $Want) {
            $index = Find-JsonArrayMatch -Local $Local -Want $item
            if ($index -lt 0) {
                $Local.Add((Copy-JsonNode $item))
            } elseif ($null -ne (Get-JsonItemKey $item)) {
                $current = $Local[$index]
                $merged = Merge-JsonNode -Local $current -Want $item
                if (-not [object]::ReferenceEquals($merged, $current)) {
                    $Local[$index] = $merged
                }
            }
        }
        return , $Local
    }
    return , (Copy-JsonNode $Want)
}

function Format-MissingDetail {
    param([string[]]$Missing)
    $shown = @($Missing | Select-Object -First 3)
    $text = $shown -join ', '
    if ($Missing.Count -gt $shown.Count) {
        $text += " 외 $($Missing.Count - $shown.Count)개"
    }
    return "정본 값 없음: $text"
}

function Invoke-JsonMergeFile {
    # Destination 이 Source 의 값을 모두 담은 로컬 파일이게 한다 → @{ Status; Detail }
    param(
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$Source,
        [bool]$Check
    )

    $destPath = Resolve-SetupFullPath -Path $Destination
    $sourceFull = Resolve-SetupFullPath -Path $Source
    $parentDir = Split-Path -Parent $destPath

    try {
        $want = Read-JsonNode -Path $sourceFull
    } catch {
        return @{ Status = '실패'; Detail = "정본을 JSON 으로 읽지 못했다: $(Get-InnermostMessage $_.Exception)" }
    }

    $destItem = Get-Item -LiteralPath $destPath -Force -ErrorAction SilentlyContinue

    if ($null -eq $destItem) {
        if ($Check) {
            return @{ Status = '다름'; Detail = '없음' }
        }
        if (-not [string]::IsNullOrEmpty($parentDir) -and -not (Test-Path -LiteralPath $parentDir -PathType Container)) {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
        [System.IO.File]::Copy($sourceFull, $destPath)
        return @{ Status = '바꿈'; Detail = '로컬 파일 만듦' }
    }

    if ($destItem.PSIsContainer) {
        return @{ Status = '실패'; Detail = '설정 파일 자리에 폴더가 있다' }
    }

    if ($destItem.LinkType -in @('SymbolicLink', 'HardLink')) {
        # 링크를 따라 쓰면 정본(저장소 파일)이 바뀐다. 링크를 먼저 지우고 새 일반 파일을 쓴다.
        if ($Check) {
            return @{ Status = '다름'; Detail = '링크(로컬 파일이 아님)' }
        }
        $seed = $null
        if (Test-Path -LiteralPath $destPath -PathType Leaf) {
            try {
                $seed = Read-JsonNode -Path $destPath
            } catch {
                $seed = $null
            }
        }
        $merged = if ($null -eq $seed) { Copy-JsonNode $want } else { Merge-JsonNode -Local $seed -Want $want }
        # 쓸 글을 먼저 만든다. 만들다 실패하면 링크는 그대로 남는다.
        $text = ConvertTo-JsonText -Node $merged
        Remove-Item -LiteralPath $destPath -Force
        Write-JsonText -Path $destPath -Text $text
        return @{ Status = '바꿈'; Detail = '링크를 로컬 파일로 바꿈' }
    }

    try {
        $local = Read-JsonNode -Path $destPath
    } catch {
        return @{ Status = '실패'; Detail = "로컬 파일을 JSON 으로 읽지 못했다: $(Get-InnermostMessage $_.Exception)" }
    }

    $missing = @(Get-JsonMissing -Local $local -Want $want)
    if ($missing.Count -eq 0) {
        return @{ Status = '그대로'; Detail = '' }
    }
    if ($Check) {
        return @{ Status = '다름'; Detail = (Format-MissingDetail $missing) }
    }

    $merged = Merge-JsonNode -Local $local -Want $want
    $stamp = Get-BackupStamp
    $backupPath = "${destPath}.bak-${stamp}"
    $text = ConvertTo-JsonText -Node $merged
    Copy-Item -LiteralPath $destPath -Destination $backupPath -Force
    Write-JsonText -Path $destPath -Text $text
    return @{ Status = '바꿈'; Detail = "정본 값 합침 (백업: $backupPath)" }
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
        if ($Mode -notin @('Link', 'GitInclude', 'JsonMerge')) {
            return (& $fail 'Mode 는 Link, GitInclude, JsonMerge 가운데 하나다')
        }

        $sourceFull = Resolve-SetupFullPath -Path $Source
        if (-not (Test-Path -LiteralPath $sourceFull -PathType Leaf)) {
            return (& $fail "정본 파일이 없다: $Source")
        }
        $destination = Expand-SetupPath -Path $Target

        if ($Mode -eq 'Link') {
            $result = Invoke-LinkFile -Destination $destination -Source $sourceFull -Check $Check.IsPresent
        } elseif ($Mode -eq 'JsonMerge') {
            $result = Invoke-JsonMergeFile -Destination $destination -Source $sourceFull -Check $Check.IsPresent
        } else {
            $result = Invoke-GitIncludeFile -Destination $destination -Source $sourceFull -SourceKey (Get-SourceKey $sourceFull) -Check $Check.IsPresent
        }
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
