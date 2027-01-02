# .claude/skills/pc-setup/bootstrap.ps1 - Windows PowerShell 5.1 (pwsh 7 compatible)
# Prepares winget, Git, pwsh, one agent CLI and the repository, then prints
# the two commands a person types to start the setup. It never elevates itself;
# only the Git for Windows installer asks UAC once when Git.Git is missing.
# Default (main branch, claude, no arguments):
#   irm https://raw.githubusercontent.com/hdmun/anything/main/.claude/skills/pc-setup/bootstrap.ps1 | iex
# With arguments (e.g. another agent or a pushed branch):
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/hdmun/anything/<branch>/.claude/skills/pc-setup/bootstrap.ps1))) -Branch <branch> -Agent agy
[CmdletBinding()]
param(
    [string]$Source = 'https://github.com/hdmun/anything.git',
    [string]$Branch = '',
    [ValidateSet('claude', 'agy', 'codex')][string]$Agent = 'claude'
)

# Windows Package Manager 1.4.11071 (v1.4.11071) introduced --no-upgrade (#2655)
$script:MinWingetVersion = [version]'1.4.11071'

function New-Text {
    param([int[]]$Codes)
    $sb = [System.Text.StringBuilder]::new($Codes.Count)
    foreach ($c in $Codes) {
        [void]$sb.Append([char]$c)
    }
    return $sb.ToString()
}

function Test-AdminWindow {
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [System.Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-AnythingRepo {
    $val = [System.Environment]::GetEnvironmentVariable('ANYTHING_REPO', [System.EnvironmentVariableTarget]::User)
    if ($null -eq $val) {
        return ''
    }
    return [string]$val
}

function Get-DefaultRepoPath {
    return (Join-Path $HOME 'anything')
}

function Test-CommandExists {
    param([string]$Name)
    $cmd = Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue
    return ($null -ne $cmd)
}

function Get-CommandSource {
    param([string]$Name)
    $cmd = Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue
    if ($null -eq $cmd) {
        return ''
    }
    return [string]$cmd.Source
}

function Get-StandalonePwshDir {
    return (Join-Path $env:LOCALAPPDATA 'Programs\PowerShell\7')
}

function Test-StandalonePwshInstalled {
    param([string]$TargetDir = (Get-StandalonePwshDir))
    return (Test-Path -LiteralPath (Join-Path $TargetDir 'pwsh.exe') -PathType Leaf)
}

function Get-PowerShellAppxPackages {
    return @(Get-AppxPackage -Name '*PowerShell*' -ErrorAction SilentlyContinue)
}

function Remove-PowerShellAppxPackages {
    $pkgs = @(Get-PowerShellAppxPackages)
    foreach ($pkg in $pkgs) {
        Remove-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop
    }
}

function Add-UserPathPrepend {
    param([string]$Entry)
    $normalizedTarget = [System.Environment]::ExpandEnvironmentVariables($Entry).TrimEnd('\')
    $raw = ''
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $false)
    if ($null -ne $key) {
        try {
            $val = $key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            if ($null -ne $val) { $raw = [string]$val }
        } finally {
            $key.Dispose()
        }
    }
    $entries = @($raw -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($entries.Count -gt 0 -and ([System.Environment]::ExpandEnvironmentVariables($entries[0]).TrimEnd('\') -ieq $normalizedTarget)) {
        return $false
    }
    $firstMatch = $null
    $remaining = New-Object System.Collections.Generic.List[string]
    foreach ($existing in $entries) {
        if ([System.Environment]::ExpandEnvironmentVariables($existing).TrimEnd('\') -ieq $normalizedTarget) {
            if ($null -eq $firstMatch) { $firstMatch = $existing }
        } else {
            $remaining.Add($existing)
        }
    }
    $head = if ($null -ne $firstMatch) { $firstMatch } else { $Entry }
    $newEntries = @($head) + @($remaining.ToArray())
    $wkey = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
    try {
        $wkey.SetValue('Path', ($newEntries -join ';'), [Microsoft.Win32.RegistryValueKind]::ExpandString)
    } finally {
        $wkey.Dispose()
    }
    if (-not ([System.Management.Automation.PSTypeName]'BootstrapSettingChange').Type) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class BootstrapSettingChange {
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern IntPtr SendMessageTimeout(
        IntPtr hWnd,
        uint Msg,
        UIntPtr wParam,
        string lParam,
        uint fuFlags,
        uint uTimeout,
        out UIntPtr lpdwResult
    );
}
"@
    }
    $res = [UIntPtr]::Zero
    [BootstrapSettingChange]::SendMessageTimeout([IntPtr]0xffff, 0x001A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$res) | Out-Null
    return $true
}

function Get-LatestPowerShellVersion {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $req = [System.Net.HttpWebRequest]::Create('https://github.com/PowerShell/PowerShell/releases/latest')
    $req.AllowAutoRedirect = $false
    $req.UserAgent = 'anything-pc-setup-bootstrap'
    $resp = $req.GetResponse()
    try {
        $loc = [string]$resp.Headers['Location']
    } finally {
        $resp.Close()
    }
    if ($loc -match '/tag/v(\d+\.\d+\.\d+(?:[-.][0-9A-Za-z]+)*)$') {
        return $Matches[1]
    }
    throw "Unable to resolve latest PowerShell release tag from: $loc"
}

# Standalone Win32 ZIP (avoids MSIX/Store AppX shared container crash).
function Install-StandalonePwsh {
    param([string]$TargetDir = (Get-StandalonePwshDir))
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $prevProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    $workDir = Join-Path $env:TEMP ("pc-setup-pwsh-" + [System.Guid]::NewGuid().ToString())
    try {
        $ver = Get-LatestPowerShellVersion
        $archRaw = if (-not [string]::IsNullOrEmpty($env:PROCESSOR_ARCHITEW6432)) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
        $arch = switch ($archRaw) {
            'AMD64' { 'x64' }
            'ARM64' { 'arm64' }
            'x86'   { 'x86' }
            default { 'x64' }
        }
        $zipName = "PowerShell-$ver-win-$arch.zip"
        $url = "https://github.com/PowerShell/PowerShell/releases/download/v$ver/$zipName"
        New-Item -Path $workDir -ItemType Directory -Force | Out-Null
        $zipPath = Join-Path $workDir $zipName
        $headers = @{ 'User-Agent' = 'anything-pc-setup-bootstrap' }
        Invoke-WebRequest -Uri $url -OutFile $zipPath -UseBasicParsing -Headers $headers -ErrorAction Stop
        if (-not (Test-Path -LiteralPath $TargetDir -PathType Container)) {
            New-Item -Path $TargetDir -ItemType Directory -Force | Out-Null
        }
        Expand-Archive -LiteralPath $zipPath -DestinationPath $TargetDir -Force
    } finally {
        $ProgressPreference = $prevProgress
        if (Test-Path -LiteralPath $workDir) {
            Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-Winget {
    param([string[]]$Arguments)
    & winget @Arguments | Out-Null
    return [int]$LASTEXITCODE
}

function Get-WingetVersion {
    $cmd = Get-Command 'winget' -ErrorAction SilentlyContinue
    if ($null -eq $cmd) {
        return $null
    }
    try {
        $raw = & $cmd.Source --version 2>$null
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($raw)) {
            return $null
        }
        $line = ($raw | Select-Object -First 1).ToString().Trim()
        if ($line -match '^v?(\d+\.\d+\.\d+(?:\.\d+)?)') {
            return [version]$Matches[1]
        }
        return $null
    } catch {
        return $null
    }
}

function Install-WingetFromGitHub {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $prevProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    $workDir = Join-Path $env:TEMP ("pc-setup-winget-" + [System.Guid]::NewGuid().ToString())
    try {
        New-Item -Path $workDir -ItemType Directory -Force | Out-Null
        $headers = @{ 'User-Agent' = 'anything-pc-setup-bootstrap' }
        $downloadBase = 'https://github.com/microsoft/winget-cli/releases/latest/download'
        $bundleName = 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle'
        $depsName = 'DesktopAppInstaller_Dependencies.zip'

        $depsZipPath = Join-Path $workDir $depsName
        $bundlePath = Join-Path $workDir $bundleName
        $depsDir = Join-Path $workDir 'deps'

        Invoke-WebRequest -Uri "$downloadBase/$depsName" -OutFile $depsZipPath -UseBasicParsing -Headers $headers -ErrorAction Stop
        Invoke-WebRequest -Uri "$downloadBase/$bundleName" -OutFile $bundlePath -UseBasicParsing -Headers $headers -ErrorAction Stop

        Expand-Archive -LiteralPath $depsZipPath -DestinationPath $depsDir -Force

        $archRaw = if (-not [string]::IsNullOrEmpty($env:PROCESSOR_ARCHITEW6432)) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
        $arch = switch ($archRaw) {
            'AMD64' { 'x64' }
            'ARM64' { 'arm64' }
            'x86'   { 'x86' }
            default { 'x64' }
        }
        $archDir = Join-Path $depsDir $arch
        if (Test-Path -LiteralPath $archDir -PathType Container) {
            $depPackages = Get-ChildItem -LiteralPath $archDir -Filter '*.appx' -File
            foreach ($dep in $depPackages) {
                Add-AppxPackage -Path $dep.FullName -ErrorAction Stop
            }
        }

        Add-AppxPackage -Path $bundlePath -ErrorAction Stop
    } finally {
        $ProgressPreference = $prevProgress
        if (Test-Path -LiteralPath $workDir) {
            Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Register-WingetFamily {
    Add-AppxPackage -RegisterByFamilyName -MainPackage 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' -ErrorAction Stop
}

# Git for Windows from winget (Git.Git). Its installer is inno with
# ElevationRequirement: elevatesSelf, so it asks UAC once and installs for all
# users (https://github.com/microsoft/winget-pkgs/tree/master/manifests/g/Git/Git).
function Test-GitWingetInstalled {
    & winget list --id Git.Git --exact --source winget --accept-source-agreements | Out-Null
    return ($LASTEXITCODE -eq 0)
}

function Get-AgentInstallUrl {
    param([string]$Agent)
    switch ($Agent) {
        'claude' { return 'https://claude.ai/install.ps1' }
        'agy'    { return 'https://antigravity.google/cli/install.ps1' }
        'codex'  { return 'https://chatgpt.com/codex/install.ps1' }
    }
    throw "Unknown agent: $Agent"
}

# Runs the official install.ps1 in a child Windows PowerShell so that an `exit`
# inside the installer cannot end this session, and its exit code is kept.
function Install-AgentCli {
    param([string]$Agent)
    $url = Get-AgentInstallUrl -Agent $Agent
    $command = "`$ProgressPreference = 'SilentlyContinue'; irm $url | iex"
    $ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    & $ps -NoProfile -ExecutionPolicy Bypass -Command $command | Out-Host
    return [int]$LASTEXITCODE
}

# Known install locations, used when the command is not on PATH yet.
# codex: defaultVisibleBinDir in https://chatgpt.com/codex/install.ps1
function Get-AgentKnownPath {
    param([string]$Agent)
    switch ($Agent) {
        'claude' { return (Join-Path $env:USERPROFILE '.local\bin\claude.exe') }
        'agy'    { return (Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe') }
        'codex'  { return (Join-Path $env:LOCALAPPDATA 'Programs\OpenAI\Codex\bin\codex.exe') }
    }
    return ''
}

# Returns the command name when it is on PATH, the full path of the known
# install location when the executable is there, and '' otherwise.
function Get-AgentExePath {
    param([string]$Agent)
    if (Test-CommandExists -Name $Agent) {
        return $Agent
    }
    $known = Get-AgentKnownPath -Agent $Agent
    if (-not [string]::IsNullOrEmpty($known) -and (Test-Path -LiteralPath $known -PathType Leaf)) {
        return $known
    }
    return ''
}

function Invoke-Git {
    param([string[]]$Arguments)
    & git @Arguments | Out-Null
    return [int]$LASTEXITCODE
}

function Update-SessionPath {
    $machinePath = [System.Environment]::GetEnvironmentVariable('Path', [System.EnvironmentVariableTarget]::Machine)
    $userPath = [System.Environment]::GetEnvironmentVariable('Path', [System.EnvironmentVariableTarget]::User)
    $parts = @()
    if (-not [string]::IsNullOrEmpty($machinePath)) { $parts += $machinePath }
    if (-not [string]::IsNullOrEmpty($userPath)) { $parts += $userPath }
    $env:Path = $parts -join ';'
}

function Invoke-Bootstrap {
    param(
        [string]$Source = 'https://github.com/hdmun/anything.git',
        [string]$Branch = '',
        [string]$Agent = 'claude'
    )

    $ProgressPreference = 'SilentlyContinue'
    $stageName     = New-Text @(0xBD80,0xD2B8,0xC2A4,0xD2B8,0xB7A9) # bootstrap
    $statusSame    = New-Text @(0xADF8,0xB300,0xB85C)               # same
    $statusChanged = New-Text @(0xBC14,0xAFC8)                      # changed
    $statusFail    = New-Text @(0xC2E4,0xD328)                      # fail
    $textInstall   = New-Text @(0x0020,0xC124,0xCE58)               # " install"
    $textExitCode  = New-Text @(0x0020,0xC885,0xB8CC,0x0020,0xCF54,0xB4DC,0x0020) # " exit code "
    $textAfter     = New-Text @(0xC124,0xCE58,0x0020,0xB4A4,0xC5D0,0xB3C4,0x0020) # "after install "
    $textMissing   = New-Text @(0x0020,0xC774,0x0020,0xC5C6,0xB2E4)  # " is missing"

    # 1. Admin window check
    if (Test-AdminWindow) {
        Write-Host (New-Text @(0xBD80,0xD2B8,0xC2A4,0xD2B8,0xB7A9,0xC740,0x0020,0xC77C,0xBC18,0x0020,0xAD8C,0xD55C,0x0020,0xCC3D,0xC5D0,0xC11C,0x0020,0xC2E4,0xD589,0xD55C,0xB2E4))
        return 2
    }

    $addResult = {
        param([string]$Id, [string]$Status, [string]$Detail = '')
        $lineText = if ($Status -eq $statusFail) { "${statusFail}: $Detail" } else { $Status }
        Write-Host "[$stageName] ${Id}: $lineText"
    }
    $exitCodeDetail = {
        param([string]$What, [int]$Code)
        return "$What$textInstall$textExitCode$Code"
    }
    $missingDetail = {
        param([string]$Name)
        return "$textAfter$Name$textMissing"
    }

    # 2. winget
    $minVersion = if ($null -ne $script:MinWingetVersion) { $script:MinWingetVersion } else { [version]'1.4.11071' }
    try {
        $wingetVer = Get-WingetVersion
    } catch {
        & $addResult 'winget' $statusFail $_.Exception.Message
        return 1
    }

    if ($null -ne $wingetVer -and $wingetVer -ge $minVersion) {
        & $addResult 'winget' $statusSame
    } else {
        $lastWingetError = ''
        try {
            Register-WingetFamily
            Update-SessionPath
            $wingetVer = Get-WingetVersion
        } catch {
            $lastWingetError = $_.Exception.Message
        }

        if ($null -eq $wingetVer -or $wingetVer -lt $minVersion) {
            try {
                Install-WingetFromGitHub
                Update-SessionPath
                $wingetVer = Get-WingetVersion
            } catch {
                $lastWingetError = $_.Exception.Message
            }
        }

        if ($null -ne $wingetVer -and $wingetVer -ge $minVersion) {
            & $addResult 'winget' $statusChanged
        } else {
            if ([string]::IsNullOrWhiteSpace($lastWingetError)) {
                $lastWingetError = "winget $minVersion+ unavailable"
            }
            & $addResult 'winget' $statusFail $lastWingetError
            return 1
        }
    }

    # 3. Git (winget Git.Git, machine scope; its installer asks UAC once)
    if (Test-GitWingetInstalled) {
        if (-not (Test-CommandExists -Name 'git')) {
            Update-SessionPath
        }
        if (-not (Test-CommandExists -Name 'git')) {
            & $addResult 'Git' $statusFail ('git' + (New-Text @(0x0020,0xBA85,0xB839,0xC774,0x0020,0x0050,0x0041,0x0054,0x0048,0x0020,0xC5D0,0x0020,0xC5C6,0xB2E4))) # " is not on PATH"
            return 1
        }
        & $addResult 'Git' $statusSame
    } else {
        try {
            $gitInstallCode = Invoke-Winget -Arguments @('install', '--id', 'Git.Git', '--source', 'winget', '--exact', '--scope', 'machine', '--silent', '--accept-package-agreements', '--accept-source-agreements')
        } catch {
            & $addResult 'Git' $statusFail $_.Exception.Message
            return 1
        }
        if ($gitInstallCode -ne 0) {
            & $addResult 'Git' $statusFail (& $exitCodeDetail 'Git' $gitInstallCode)
            return 1
        }
        Update-SessionPath
        if (-not (Test-GitWingetInstalled) -or -not (Test-CommandExists -Name 'git')) {
            & $addResult 'Git' $statusFail (& $missingDetail 'git')
            return 1
        }
        & $addResult 'Git' $statusChanged
    }

    # 4. pwsh (standalone Win32 ZIP in %LOCALAPPDATA%\Programs\PowerShell\7; no MSIX/Store package)
    $pwshDir = Get-StandalonePwshDir
    $pwshExe = Join-Path $pwshDir 'pwsh.exe'
    $pwshHasStandalone = Test-StandalonePwshInstalled -TargetDir $pwshDir
    $pwshAppx = @(Get-PowerShellAppxPackages)
    $pwshSource = Get-CommandSource -Name 'pwsh'
    if ($pwshHasStandalone -and $pwshAppx.Count -eq 0 -and ($pwshSource -ieq $pwshExe)) {
        & $addResult 'PowerShell 7' $statusSame
    } else {
        try {
            if (-not $pwshHasStandalone) {
                Install-StandalonePwsh -TargetDir $pwshDir
            }
            [void](Add-UserPathPrepend -Entry $pwshDir)
            if ($pwshAppx.Count -gt 0) {
                Remove-PowerShellAppxPackages
            }
        } catch {
            & $addResult 'PowerShell 7' $statusFail $_.Exception.Message
            return 1
        }
        Update-SessionPath
        $pwshSourceAfter = Get-CommandSource -Name 'pwsh'
        $pwshAppxAfter = @(Get-PowerShellAppxPackages)
        if (-not (Test-StandalonePwshInstalled -TargetDir $pwshDir) -or ($pwshSourceAfter -ine $pwshExe) -or ($pwshAppxAfter.Count -gt 0)) {
            & $addResult 'PowerShell 7' $statusFail (& $missingDetail 'pwsh')
            return 1
        }
        & $addResult 'PowerShell 7' $statusChanged
    }

    # 5. Agent CLI (PATH is left to the setup)
    $agentExe = Get-AgentExePath -Agent $Agent
    if (-not [string]::IsNullOrEmpty($agentExe)) {
        & $addResult $Agent $statusSame
    } else {
        try {
            $agentInstallCode = Install-AgentCli -Agent $Agent
        } catch {
            & $addResult $Agent $statusFail $_.Exception.Message
            return 1
        }
        if ($agentInstallCode -ne 0) {
            & $addResult $Agent $statusFail (& $exitCodeDetail $Agent $agentInstallCode)
            return 1
        }
        Update-SessionPath
        $agentExe = Get-AgentExePath -Agent $Agent
        if ([string]::IsNullOrEmpty($agentExe)) {
            & $addResult $Agent $statusFail (& $missingDetail $Agent)
            return 1
        }
        & $addResult $Agent $statusChanged
    }

    # 6. Clone
    $anythingRepo = Get-AnythingRepo
    $repoPath = if (-not [string]::IsNullOrWhiteSpace($anythingRepo)) { $anythingRepo } else { Get-DefaultRepoPath }
    $setupDocPath = Join-Path $repoPath '.claude\skills\pc-setup\SKILL.md'
    if (Test-Path -LiteralPath $repoPath) {
        if (Test-Path -LiteralPath $setupDocPath -PathType Leaf) {
            & $addResult 'clone' $statusSame
        } else {
            $missingSetupDetail = "$repoPath" + (New-Text @(0x0020,0xC5D0,0x0020,0xC14B,0xC5C5,0xC774,0x0020,0xC5C6,0xB2E4))
            & $addResult 'clone' $statusFail $missingSetupDetail
            return 1
        }
    } else {
        $gitArgs = if (-not [string]::IsNullOrWhiteSpace($Branch)) {
            @('clone', '-b', $Branch, $Source, $repoPath)
        } else {
            @('clone', $Source, $repoPath)
        }
        try {
            $gitCode = Invoke-Git -Arguments $gitArgs
        } catch {
            & $addResult 'clone' $statusFail $_.Exception.Message
            return 1
        }

        if ($gitCode -eq 0) {
            & $addResult 'clone' $statusChanged
        } else {
            & $addResult 'clone' $statusFail ('git clone' + $textExitCode + $gitCode)
            return 1
        }
    }

    # 7. The two commands a person types
    $cdLine = if ($repoPath.Contains(' ')) { "cd `"$repoPath`"" } else { "cd $repoPath" }
    $agentCall = if ($agentExe.Contains(' ')) { "& `"$agentExe`"" } else { $agentExe }
    $prompt = New-Text @(0x0070,0x0063,0x002D,0x0073,0x0065,0x0074,0x0075,0x0070,0x0020,0xC2A4,0xD0AC,0xB85C,0x0020,0xC14B,0xC5C5,0xD574) # set up with the pc-setup skill
    $agentFlags = switch ($Agent) {
        'agy'   { '--dangerously-skip-permissions -i' }
        'codex' { '--yolo' }
        default { '--dangerously-skip-permissions' }
    }
    Write-Host $cdLine
    Write-Host "$agentCall $agentFlags `"$prompt`""
    return 0
}

$code = Invoke-Bootstrap -Source $Source -Branch $Branch -Agent $Agent
if ($PSCommandPath) { exit $code } else { $global:LASTEXITCODE = $code }
