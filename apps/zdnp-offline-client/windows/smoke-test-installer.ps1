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
    $sentinel = Join-Path $target 'upgrade-preserve-test.txt'
    Set-Content -LiteralPath $sentinel -Value 'preserve' -NoNewline
    $dataRoot = Join-Path $env:LOCALAPPDATA 'ZDNP/Offline'
    New-Item -ItemType Directory -Path $dataRoot -Force | Out-Null
    $dataSentinel = Join-Path $dataRoot ('upgrade-test-' + [guid]::NewGuid().ToString('N') + '.txt')
    Set-Content -LiteralPath $dataSentinel -Value 'local-data' -NoNewline
    try {
        $upgrade = Start-Process -FilePath $setup -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART' -Wait -PassThru
        if ($upgrade.ExitCode -ne 0) { throw "Offline in-place setup failed ($($upgrade.ExitCode))." }
        if (!(Test-Path $installedExe) -or (Get-Content -LiteralPath $sentinel -Raw) -ne 'preserve' -or (Get-Content -LiteralPath $dataSentinel -Raw) -ne 'local-data') { throw 'Installer did not preserve existing installation or local data.' }
        if ((Get-ChildItem $target -Filter 'unins*.exe').Count -ne 1) { throw 'Duplicate uninstall registration.' }
        Write-Host 'Offline in-place setup retained installation and local data.'
    } finally {
        Remove-Item -LiteralPath $sentinel,$dataSentinel -ErrorAction SilentlyContinue
    }
} finally {
    $uninstall = Get-ChildItem $target -Filter 'unins*.exe' | Select-Object -First 1
    if ($uninstall) { Start-Process -FilePath $uninstall.FullName -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART' -Wait }
}
