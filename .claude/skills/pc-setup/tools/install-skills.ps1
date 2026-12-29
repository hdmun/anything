# 선언의 npx 외부 스킬 한 줄을 이 PC 에 맞추는 스크립트.
# 사용: pwsh -NoProfile -File tools/install-skills.ps1 -Name <외부 스킬 표의 첫 칸> [-Check]
# 표준 출력에 한 줄(그대로 | 다름: … | 바꿈: … | 실패: …)을 쓰고, 실패면 종료 코드 1, 나머지는 0 이다.
# 무엇을 설치할지는 declarations.md 가 정하고, 확인 기준과 Claude 폴더 찾기는 check-all.ps1 의 함수를 그대로 쓴다.
#   1. 설치가 맞지 않으면 skills CLI 로 그 줄의 스킬을 모두 설치한다(맞으면 부르지 않는다).
#   2. 서브 Claude 폴더의 skills 에 ~/.agents/skills/<이름> 으로 가는 정션을 만든다. 이미 있는 항목은 바꾸지 않는다.
#   3. 처음부터 다시 확인한다.
# 선언에 없는 스킬은 지우지 않는다.
param(
    [string]$Name,
    [switch]$Check
)

# check-all.ps1 에도 param 과 Invoke-Main 이 있다. 먼저 불러오고, 이 파일의 Invoke-Main 을 뒤에 정의한다.
. (Join-Path $PSScriptRoot 'check-all.ps1')

$script:InstallTimeoutSec = 600

function Get-SkillsAgentArgs {
    # 에이전트 칸 → skills CLI 의 -a 값. Codex 가 있으면 ~/.agents/skills 에 설치되고 Antigravity CLI 는 그 폴더를 직접 읽어 따로 넘기지 않는다.
    # Codex 가 없으면 antigravity 로 넘겨 ~/.gemini/config/skills 에 설치한다. antigravity-cli 는 ~/.agents/skills 에 설치되어 Codex 도 읽게 되므로 쓰지 않는다.
    param([Parameter(Mandatory)][string[]]$Agents)
    $ids = foreach ($a in $Agents) {
        switch ($a) {
            'Claude Code' { 'claude-code' }
            'Codex' { 'codex' }
            'Antigravity CLI' { if ($Agents -notcontains 'Codex') { 'antigravity' } }
            default { throw "모르는 에이전트: $a" }
        }
    }
    return , [string[]]@($ids)
}

function Get-NameConflicts {
    # 이름이 같지만 다른 곳에서 온 전역 스킬 → '<이름> (<출처>)' 목록. 설치하면 덮어쓰므로 멈춰야 하는 것만 낸다.
    # 다른 npx 줄의 저장소에서 왔고 그 줄이 지금 원하지 않는 스킬(옛 선언이 남긴 것)은 덮어써도 되므로 뺀다.
    param([System.Collections.IDictionary]$Row, [string[]]$Names, [object[]]$Installed, [object[]]$Rows)
    $conflicts = foreach ($entry in @($Installed | Where-Object { $Names -contains $_.name -and $_.source -ne $Row['저장소'] })) {
        $owners = @($Rows | Where-Object { $entry.source -and $_['방법'] -eq 'npx' -and $_['저장소'] -eq $entry.source })
        $wanted = Test-Has $owners { (Test-AllSkills $_) -or (Get-DeclaredSkillNames $_) -contains $entry.name }
        if ($owners.Count -gt 0 -and -not $wanted) { continue }
        "$($entry.name) ($(if ($entry.source) { $entry.source } else { '출처 모름' }))"
    }
    return , [string[]]@($conflicts | Sort-Object)
}

function Install-RowSkills {
    # skills CLI 로 이 줄의 스킬을 모두 설치한다 → 실패한 까닭, 성공하면 빈 글
    param([System.Collections.IDictionary]$Row, [string[]]$Names, [object[]]$Installed, [object[]]$Rows)

    # 이름은 저장소가 정한 글이고 npx.cmd 를 거쳐 cmd 로 넘어간다. 명령으로 읽힐 글자가 있으면 부르지 않는다.
    $unsafe = @($Names | Where-Object { $_ -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$' })
    if ($unsafe.Count -gt 0) { return "쓸 수 없는 스킬 이름: $($unsafe -join ', ')" }

    if (-not (Test-AllSkills $Row)) {
        # skills CLI 는 없는 이름을 알리지 않고 건너뛴다.
        $repoFacts = Get-RepoSkillNames -Repo $Row['저장소']
        if (-not $repoFacts.Ok) { return $repoFacts.Reason }
        $unknown = @($Names | Where-Object { $repoFacts.Names -notcontains $_ })
        if ($unknown.Count -gt 0) { return "저장소에 없는 스킬(선언 수정 필요): $($unknown -join ', ')" }
    }
    $conflicts = Get-NameConflicts -Row $Row -Names $Names -Installed $Installed -Rows $Rows
    if ($conflicts.Count -gt 0) { return "이름이 같은 다른 스킬이 이미 있음: $($conflicts -join ', ')" }

    $agentArgs = Get-SkillsAgentArgs -Agents (Get-RowAgents $Row)
    $r = Invoke-SkillsCli -Arguments (@('add', $Row['저장소'], '-g', '-a') + $agentArgs + @('-s') + $Names + @('-y')) -TimeoutSec $script:InstallTimeoutSec
    if ($r.NotFound) { return 'npx 없음' }
    if ($r.TimedOut) { return "설치 시간 초과 ($($script:InstallTimeoutSec)초)" }
    if ($r.ExitCode -ne 0) { return "skills add 종료 코드 $($r.ExitCode)" }
    return ''
}

function Add-SkillLinks {
    # 서브 Claude 폴더에 없는 연결을 만든다 → 만든 수. 정션이라 관리자 권한도 개발자 모드도 필요 없다.
    param([object[]]$Unlinked, [string]$AgentsSkillsRoot)
    $count = 0
    foreach ($link in @($Unlinked)) {
        $source = Join-Path $AgentsSkillsRoot $link.Name
        if (-not (Test-Path -LiteralPath $source -PathType Container)) { continue }
        New-Item -ItemType Directory -Path $link.Path -Force | Out-Null
        New-Item -ItemType Junction -Path (Join-Path $link.Path $link.Name) -Target $source -ErrorAction Stop | Out-Null
        $count++
    }
    return $count
}

function Invoke-InstallSkills {
    # 선언 한 줄을 확인하고, -Check 가 아니면 맞춘 뒤 다시 확인한다 → @{ Status; Detail }
    param([Parameter(Mandatory)][string]$Name, [object[]]$Rows, [bool]$Check)

    $npxRows = @($Rows | Where-Object { $_['방법'] -eq 'npx' })
    $row = @($npxRows | Where-Object { $_['외부 스킬'] -eq $Name }) | Select-Object -First 1
    if (-not $row) {
        return @{ Status = '실패'; Detail = "선언에 없는 npx 외부 스킬: $Name (가능: $(@($npxRows | ForEach-Object { $_['외부 스킬'] }) -join ', '))" }
    }

    $facts = Get-ExternalSkillFacts -Rows @($row)
    $state = Get-NpxSkillState -Row $row -Facts $facts
    if ($state.Status -eq '확인 못 함') { return @{ Status = '실패'; Detail = "확인 못 함 ($($state.Detail))" } }
    if ($state.Status -eq '그대로' -or $Check) { return $state }

    $done = @()
    if ($state.Bad.Count -gt 0) {
        $reason = Install-RowSkills -Row $row -Names $state.Names -Installed $facts.Npx.Installed -Rows $Rows
        if ($reason) { return @{ Status = '실패'; Detail = $reason } }
        $done += "스킬 $($state.Names.Count)개 설치"
    }
    # 첫 설치에서 서브 폴더 연결은 이미 '없음' 으로 잡혀 있다.
    $linked = Add-SkillLinks -Unlinked $state.Unlinked -AgentsSkillsRoot $facts.AgentsSkillsRoot
    if ($linked -gt 0) { $done += "서브 Claude 폴더에 $($linked)개 연결" }

    $after = Get-NpxSkillState -Row $row -Facts (Get-ExternalSkillFacts -Rows @($row))
    if ($after.Status -ne '그대로') { return @{ Status = '실패'; Detail = $after.Detail } }
    return @{ Status = '바꿈'; Detail = ($done -join ', ') }
}

function Invoke-Main {
    # 매개변수 검사·선언 읽기·예외 처리를 맡는다 → [pscustomobject]@{ Line; ExitCode }
    param([string]$Name, [switch]$Check, [string]$PcSetupDir)
    try {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            $result = @{ Status = '실패'; Detail = 'Name 이 없다' }
        } else {
            $decl = Read-Declarations -PcSetupDir $PcSetupDir
            $result = if ($decl.Missing) {
                @{ Status = '실패'; Detail = "선언 파일을 읽지 못함: $($decl.Missing)" }
            } else {
                Invoke-InstallSkills -Name $Name -Rows $decl.Rows['external-skills'] -Check $Check.IsPresent
            }
        }
    } catch {
        $result = @{ Status = '실패'; Detail = $_.Exception.Message }
    }
    $line = if ($result.Status -eq '그대로') { '그대로' } else { "$($result.Status): $($result.Detail)" }
    return [pscustomobject]@{ Line = $line; ExitCode = $(if ($result.Status -eq '실패') { 1 } else { 0 }) }
}

if ($MyInvocation.InvocationName -ne '.') {
    # 콘솔 코드 페이지가 UTF-8 이 아닌 곳에서 불러도 한국어 한 줄이 깨지지 않게, 실행 동안만 출력 인코딩을 BOM 없는 UTF-8 로 둔다.
    $savedOutputEncoding = [Console]::OutputEncoding
    $exitCode = 1
    try {
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        # 방금 설치한 Node 를 찾도록 이 셸의 PATH 만 레지스트리 값으로 다시 만든다.
        $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
        $outcome = Invoke-Main -Name $Name -Check:$Check -PcSetupDir (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        [Console]::Out.WriteLine($outcome.Line)
        [Console]::Out.Flush()
        $exitCode = $outcome.ExitCode
    } finally {
        [Console]::OutputEncoding = $savedOutputEncoding
    }
    exit $exitCode
}
