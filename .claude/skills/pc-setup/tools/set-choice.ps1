# PC 로컬 선택 파일(~/.config/pc-setup/choices.json)에 이 PC 의 선택 하나를 쓰는 스크립트.
# 사용: pwsh -NoProfile -File tools/set-choice.ps1 -Choice skip|keep|install|none -Id <항목 id>[,<항목 id>...] [-Path <선택 파일>]
#   skip: 이 PC 에서 뺀다(고정 항목 말고 모든 분류) · keep: 버전 다름을 그대로 둔다(앱만) · install: 설치하기로 골랐다(개발툴만)
#   none: 그 id 를 모든 목록에서 지운다(선언에 없는 id 도 지울 수 있다)
#   항목 id 는 check-all.ps1 출력의 items[].id 다. 한 id 는 목록 하나에만 든다(다른 목록에 있으면 옮긴다).
# 표준 출력에 한 줄(그대로 | 바꿈: … | 실패: …)을 쓰고, 실패면 종료 코드 1, 나머지는 0 이다.
# 선택 파일을 읽지 못하면(깨진 JSON 등) 덮어쓰지 않고 실패한다.
param(
    [string]$Choice,
    [string[]]$Id,
    [string]$Path
)

# 선언 읽기와 선택 파일 읽기는 check-all.ps1 의 함수를 쓴다(점 소싱은 확인을 실행하지 않는다).
. (Join-Path $PSScriptRoot 'check-all.ps1')

function Write-ChoicesFile {
    # 선택 파일을 BOM 없는 UTF-8 로 쓴다. 폴더가 없으면 만든다. 테스트는 Mock 하지 않고 임시 폴더를 쓴다.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][hashtable]$Lists)
    $doc = [ordered]@{}
    foreach ($k in $script:ChoiceKinds.Keys) { $doc[$k] = [string[]]@($Lists[$k]) }
    $json = $doc | ConvertTo-Json -Depth 3
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir -PathType Container)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    $tmp = "$Path.tmp"
    [System.IO.File]::WriteAllText($tmp, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Invoke-SetChoice {
    # 선택 파일에서 Ids 를 Choice 목록으로 옮긴다 → @{ Status; Detail }
    param(
        [Parameter(Mandatory)][string]$Choice,
        [Parameter(Mandatory)][string[]]$Ids,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$PcSetupDir
    )
    $kinds = @($script:ChoiceKinds.Keys) + @('none')
    if ($kinds -notcontains $Choice) {
        return @{ Status = '실패'; Detail = "모르는 선택: $Choice (가능: $($kinds -join ', '))" }
    }
    if ($Choice -ne 'none') {
        $decl = Read-Declarations -PcSetupDir $PcSetupDir
        if ($decl.Missing) { return @{ Status = '실패'; Detail = "선언 파일을 읽지 못함: $($decl.Missing)" } }
        $declared = [string[]](Get-DeclaredItemIds -Declarations $decl.Rows)
        foreach ($one in $Ids) {
            if ($declared -notcontains $one) { return @{ Status = '실패'; Detail = "선언에 없는 id: $one" } }
            $category = ($one -split '/', 2)[0]
            if ($script:ChoiceKinds[$Choice] -notcontains $category) {
                return @{ Status = '실패'; Detail = "$Choice 선택은 $($script:ChoiceKinds[$Choice] -join ', ') 분류에만 둔다: $one" }
            }
        }
    }

    $current = Read-Choices -Path $Path
    if ($current.Error) { return @{ Status = '실패'; Detail = "선택 파일을 읽지 못함 ($($current.Error)): $Path" } }

    $lists = @{}
    foreach ($k in $script:ChoiceKinds.Keys) {
        $keep = [System.Collections.Generic.List[string]]::new()
        foreach ($one in @($current[$k])) {
            # 고르는 목록에 이미 있으면 자리를 그대로 두고, 다른 목록에서는 지운다.
            if ($Ids -notcontains $one -or $k -eq $Choice) { if (-not $keep.Contains($one)) { $keep.Add($one) } }
        }
        if ($k -eq $Choice) {
            foreach ($one in $Ids) { if (-not $keep.Contains($one)) { $keep.Add($one) } }
        }
        $lists[$k] = [string[]]$keep.ToArray()
    }

    $same = (Test-Path -LiteralPath $Path -PathType Leaf)
    foreach ($k in $script:ChoiceKinds.Keys) {
        if ((@($current[$k]) -join [char]10) -cne (@($lists[$k]) -join [char]10)) { $same = $false }
    }
    if ($same) { return @{ Status = '그대로'; Detail = '' } }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf) -and $Choice -eq 'none') { return @{ Status = '그대로'; Detail = '' } }

    Write-ChoicesFile -Path $Path -Lists $lists
    $what = if ($Choice -eq 'none') { "지움: $($Ids -join ', ')" } else { "$($Choice): $($Ids -join ', ')" }
    return @{ Status = '바꿈'; Detail = "$what ($Path)" }
}

function Invoke-Main {
    # 매개변수 검사와 예외 처리를 맡는다 → [pscustomobject]@{ Line; ExitCode }
    param([string]$Choice, [string[]]$Id, [string]$Path, [string]$PcSetupDir)
    try {
        # pwsh -File 은 배열을 넘기지 못하므로 쉼표로 나눈 글도 받는다.
        $ids = @($Id | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if (-not $Choice) { return [pscustomobject]@{ Line = '실패: Choice 가 없다'; ExitCode = 1 } }
        if ($ids.Count -eq 0) { return [pscustomobject]@{ Line = '실패: Id 가 없다'; ExitCode = 1 } }
        if (-not $Path) { $Path = Get-DefaultChoicesPath }
        $result = Invoke-SetChoice -Choice $Choice -Ids $ids -Path $Path -PcSetupDir $PcSetupDir
    } catch {
        return [pscustomobject]@{ Line = "실패: $($_.Exception.Message)"; ExitCode = 1 }
    }
    $line = if ($result.Status -eq '그대로') { '그대로' } else { "$($result.Status): $($result.Detail)" }
    $code = if ($result.Status -eq '실패') { 1 } else { 0 }
    return [pscustomobject]@{ Line = $line; ExitCode = $code }
}

if ($MyInvocation.InvocationName -ne '.') {
    $savedOutputEncoding = [Console]::OutputEncoding
    $exitCode = 1
    try {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $outcome = Invoke-Main -Choice $Choice -Id $Id -Path $Path -PcSetupDir (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        [Console]::Out.WriteLine($outcome.Line)
        [Console]::Out.Flush()
        $exitCode = $outcome.ExitCode
    } finally {
        [Console]::OutputEncoding = $savedOutputEncoding
    }
    exit $exitCode
}
