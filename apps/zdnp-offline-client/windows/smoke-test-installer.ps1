$ErrorActionPreference = 'Stop'
$exe = Join-Path (Get-Location) 'bin/Release/ZdnpOfflineClient.exe'
$test = Start-Process -FilePath $exe -ArgumentList '--self-test' -Wait -PassThru
if ($test.ExitCode -ne 0) { throw "Offline backup self-test failed ($($test.ExitCode))." }
$iscc = Get-ChildItem 'C:/Program Files (x86)/Inno Setup */ISCC.exe' | Sort-Object FullName | Select-Object -Last 1
if (!$iscc) { throw 'Inno Setup not found.' }
& $iscc.FullName 'installer.iss'
if ($LASTEXITCODE -ne 0) { throw "Offline installer compilation failed ($LASTEXITCODE)." }
$setup = Join-Path (Get-Location) 'build/installer/ZDNP-Offline-Setup.exe'
if (!(Test-Path $setup)) { throw 'Offline installer not found.' }
$target = Join-Path $env:RUNNER_TEMP 'ZDNP Offline Install Test'
$install = Start-Process -FilePath $setup -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',('/DIR="' + $target + '"') -Wait -PassThru
if ($install.ExitCode -ne 0) { throw "Offline silent installation failed ($($install.ExitCode))." }
try {
    $installedExe = Join-Path $target 'ZdnpOfflineClient.exe'
    if (!(Test-Path $installedExe)) { throw 'Installed executable missing.' }
    $test = Start-Process -FilePath $installedExe -ArgumentList '--self-test' -Wait -PassThru
    if ($test.ExitCode -ne 0) { throw 'Installed offline backup self-test failed.' }
    & "../../windows-background-smoke.ps1" -Exe $installedExe -Title "ZDNP · е‑Поднесоци офлајн"
    $sentinel = Join-Path $target 'upgrade-preserve-test.txt'
    Set-Content -LiteralPath $sentinel -Value 'preserve' -NoNewline
    $dataRoot = Join-Path $env:LOCALAPPDATA 'ZDNP/Offline'
    New-Item -ItemType Directory -Path $dataRoot -Force | Out-Null
    $dataSentinel = Join-Path $dataRoot ('upgrade-test-' + [guid]::NewGuid().ToString('N') + '.txt')
    Set-Content -LiteralPath $dataSentinel -Value 'local-data' -NoNewline
    try {
        # Simulate an unreadable existing file: setup must refuse the upgrade,
        # rather than replacing binaries or silently skipping the backup.
        $locked = [IO.File]::Open($dataSentinel,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
        $before = (Get-FileHash $installedExe).Hash
        try {
            $blocked = Start-Process -FilePath $setup -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART' -PassThru
            if (!$blocked.WaitForExit(45000)) { Stop-Process -Id $blocked.Id -Force; throw 'Backup failure did not exit setup.' }
            if ($blocked.ExitCode -eq 0) { throw 'Setup incorrectly proceeded with unreadable backup source.' }
        } finally { $locked.Dispose() }
        if ((Get-FileHash $installedExe).Hash -ne $before) { throw 'Failed backup modified installed executable.' }
        Write-Host 'Failed pre-upgrade backup blocked installation without changing previous executable.'
        $upgrade = Start-Process -FilePath $setup -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART' -Wait -PassThru
        if ($upgrade.ExitCode -ne 0) { throw "Offline in-place setup failed ($($upgrade.ExitCode))." }
        if (!(Test-Path $installedExe) -or (Get-Content -LiteralPath $sentinel -Raw) -ne 'preserve' -or (Get-Content -LiteralPath $dataSentinel -Raw) -ne 'local-data') { throw 'Installer did not preserve existing installation or local data.' }
        if ((Get-ChildItem $target -Filter 'unins*.exe').Count -ne 1) { throw 'Duplicate uninstall registration.' }
        $root = Join-Path $env:LOCALAPPDATA 'ZDNP/UpgradeBackups/Offline'
        $snapshot = Get-ChildItem -LiteralPath $root -Directory | Sort-Object Name -Descending | Where-Object { Test-Path (Join-Path $_.FullName 'verified.txt') } | Select-Object -First 1
        if (-not $snapshot) { throw 'Verified offline upgrade snapshot missing.' }
        $copy = Join-Path $snapshot.FullName ('offline-data/' + [IO.Path]::GetFileName($dataSentinel))
        if ((Get-FileHash $copy).Hash -ne (Get-FileHash $dataSentinel).Hash) { throw 'Offline data snapshot differs.' }
        if ((Get-FileHash (Join-Path $snapshot.FullName 'application/upgrade-preserve-test.txt')).Hash -ne (Get-FileHash $sentinel).Hash) { throw 'Offline previous app snapshot differs.' }
        Write-Host 'Offline pre-upgrade snapshot verified; existing installation and data retained.'
    } finally {
        Remove-Item -LiteralPath $sentinel,$dataSentinel -ErrorAction SilentlyContinue
    }
} finally {
    $uninstall = Get-ChildItem $target -Filter 'unins*.exe' | Select-Object -First 1
    if ($uninstall) { Start-Process -FilePath $uninstall.FullName -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART' -Wait }
}
