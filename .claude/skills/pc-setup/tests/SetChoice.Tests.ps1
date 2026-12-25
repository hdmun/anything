BeforeAll {
    $script:pcSetupDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path $script:pcSetupDir 'tools' 'set-choice.ps1')

    function Invoke-Set {
        param([string]$Choice, [string[]]$Id)
        return Invoke-Main -Choice $Choice -Id $Id -Path $script:file -PcSetupDir $script:pcSetupDir
    }
}

Describe 'set-choice.ps1' {
    BeforeEach {
        $script:file = Join-Path $TestDrive ([guid]::NewGuid().ToString() + '\choices.json')
    }

    It '파일이 없으면 폴더와 파일을 만들어 선택을 쓰고, 같은 선택을 다시 쓰면 그대로다' {
        (Invoke-Set -Choice skip -Id 'windows-settings/개발자 모드').Line | Should -Match '^바꿈: skip: windows-settings/개발자 모드'
        $c = Read-Choices -Path $script:file
        $c.skip | Should -Be @('windows-settings/개발자 모드')
        @($c.keep).Count | Should -Be 0
        (Invoke-Set -Choice skip -Id 'windows-settings/개발자 모드').Line | Should -Be '그대로'
    }

    It '쉼표로 나눈 id 를 파일 순서대로 더한다' {
        (Invoke-Set -Choice install -Id 'dev-tools/Orca, dev-tools/Gitleaks').ExitCode | Should -Be 0
        (Read-Choices -Path $script:file).install | Should -Be @('dev-tools/Orca', 'dev-tools/Gitleaks')
    }

    It '다른 목록에 있던 id 는 옮긴다(한 id 는 목록 하나에만 든다)' {
        Invoke-Set -Choice install -Id 'dev-tools/Gitleaks' | Out-Null
        Invoke-Set -Choice skip -Id 'dev-tools/Gitleaks' | Out-Null
        $c = Read-Choices -Path $script:file
        $c.skip | Should -Be @('dev-tools/Gitleaks')
        @($c.install).Count | Should -Be 0
    }

    It 'none 은 모든 목록에서 지우고, 선언에 없는 id 도 지운다' {
        [System.IO.Directory]::CreateDirectory((Split-Path -Parent $script:file)) | Out-Null
        [System.IO.File]::WriteAllText($script:file, '{"skip":["apps/없는 앱","apps/Discord"],"keep":["apps/nvm"],"install":[]}')
        (Invoke-Set -Choice none -Id 'apps/없는 앱,apps/nvm').Line | Should -Match '^바꿈: 지움: apps/없는 앱, apps/nvm'
        $c = Read-Choices -Path $script:file
        $c.skip | Should -Be @('apps/Discord')
        @($c.keep).Count | Should -Be 0
    }

    It 'none 은 파일이 없으면 파일을 만들지 않고 그대로다' {
        (Invoke-Set -Choice none -Id 'apps/nvm').Line | Should -Be '그대로'
        Test-Path -LiteralPath $script:file | Should -BeFalse
    }

    It '<Choice> <Id> 는 실패하고 파일을 만들지 않는다' -ForEach @(
        @{ Choice = 'skip'; Id = 'apps/없는 앱'; Pattern = '선언에 없는 id' }
        @{ Choice = 'skip'; Id = 'fixed/ANYTHING_REPO'; Pattern = '분류에만 둔다' }
        @{ Choice = 'keep'; Id = 'dev-tools/Gitleaks'; Pattern = '분류에만 둔다' }
        @{ Choice = 'install'; Id = 'apps/nvm'; Pattern = '분류에만 둔다' }
        @{ Choice = 'bogus'; Id = 'apps/nvm'; Pattern = '모르는 선택' }
        @{ Choice = 'skip'; Id = ''; Pattern = 'Id 가 없다' }
    ) {
        param($Choice, $Id, $Pattern)
        $r = Invoke-Set -Choice $Choice -Id $Id
        $r.ExitCode | Should -Be 1
        $r.Line | Should -Match "^실패: .*$Pattern"
        Test-Path -LiteralPath $script:file | Should -BeFalse
    }

    It '선택 파일이 깨졌으면 덮어쓰지 않고 실패한다' {
        [System.IO.Directory]::CreateDirectory((Split-Path -Parent $script:file)) | Out-Null
        [System.IO.File]::WriteAllText($script:file, '{broken')
        $r = Invoke-Set -Choice skip -Id 'apps/Discord'
        $r.ExitCode | Should -Be 1
        $r.Line | Should -Match '^실패: 선택 파일을 읽지 못함'
        [System.IO.File]::ReadAllText($script:file) | Should -Be '{broken'
    }

    It '쓴 파일을 check-all.ps1 이 읽어 그 항목의 choice 로 붙인다' {
        Invoke-Set -Choice skip -Id 'apps/Discord' | Out-Null
        Invoke-Set -Choice keep -Id 'apps/nvm' | Out-Null
        $decl = (Read-Declarations -PcSetupDir $script:pcSetupDir).Rows
        $resolved = Resolve-Choices -Choices (Read-Choices -Path $script:file) -Declarations $decl
        $resolved.Map['apps/Discord'] | Should -Be 'skip'
        $resolved.Map['apps/nvm'] | Should -Be 'keep'
        @($resolved.Ignored).Count | Should -Be 0
    }
}
