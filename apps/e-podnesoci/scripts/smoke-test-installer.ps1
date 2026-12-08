param(
  [string]$InstallerPattern = "build/installer/ZDNP-ePodnesoci-Setup-*-x64.exe"
)

$ErrorActionPreference = "Stop"
$installer = Get-ChildItem -Path $InstallerPattern -File | Select-Object -First 1
if ($null -eq $installer) { throw "Windows installer was not produced: $InstallerPattern" }
if ($installer.Length -lt 1000000) { throw "Windows installer is unexpectedly small." }

$installPath = Join-Path $env:RUNNER_TEMP ("zdnp-e-podnesoci-smoke-" + [guid]::NewGuid().ToString("N"))
$installArgs = @("/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-", "/DIR=$installPath")
$installProcess = Start-Process -FilePath $installer.FullName -ArgumentList $installArgs -Wait -PassThru
if ($installProcess.ExitCode -ne 0) { throw "Installer exited with code $($installProcess.ExitCode)." }

$appExe = Join-Path $installPath "zdnp_e_podnesoci.exe"
$uninstaller = Join-Path $installPath "unins000.exe"
if (-not (Test-Path $appExe)) { throw "Installed application executable is missing." }
if (-not (Test-Path $uninstaller)) { throw "Windows uninstaller was not registered in the app directory." }

$uninstallProcess = Start-Process -FilePath $uninstaller -ArgumentList @("/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART") -Wait -PassThru
if ($uninstallProcess.ExitCode -ne 0) { throw "Uninstaller exited with code $($uninstallProcess.ExitCode)." }
if (Test-Path $appExe) { throw "Uninstall left the application executable behind." }

Write-Host "Windows installer smoke check passed: install and uninstall completed."
