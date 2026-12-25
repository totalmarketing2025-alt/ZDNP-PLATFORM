param(
  [string]$InstallerPattern = "build/installer/ZDNP-ePodnesoci-Setup-x64.exe"
)

$ErrorActionPreference = "Stop"
$installer = Get-ChildItem -Path $InstallerPattern -File | Select-Object -First 1
if ($null -eq $installer) { throw "Windows installer was not produced: $InstallerPattern" }
if ($installer.Length -lt 1000000) { throw "Windows installer is unexpectedly small." }

$installPath = Join-Path $env:RUNNER_TEMP ("zdnp-e-podnesoci-smoke-" + [guid]::NewGuid().ToString("N"))
$installArgs = @("/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-", "/TASKS=desktopicon", "/DIR=$installPath")
$installProcess = Start-Process -FilePath $installer.FullName -ArgumentList $installArgs -Wait -PassThru
if ($installProcess.ExitCode -ne 0) { throw "Installer exited with code $($installProcess.ExitCode)." }

$appExe = Join-Path $installPath "zdnp_e_podnesoci.exe"
$uninstaller = Join-Path $installPath "unins000.exe"
if (-not (Test-Path $appExe)) { throw "Installed application executable is missing." }
if (-not (Test-Path $uninstaller)) { throw "Windows uninstaller was not registered in the app directory." }
$installedIcon = Join-Path $installPath "zdnp-app.ico"
$sourceIcon = "windows/runner/resources/app_icon.ico"
if (-not (Test-Path $installedIcon)) { throw "Installed branded icon is missing." }
if ((Get-FileHash $installedIcon).Hash -ne (Get-FileHash $sourceIcon).Hash) { throw "Installed branded icon differs from the generated icon." }
$desktop = [Environment]::GetFolderPath("CommonDesktopDirectory")
$shortcut = Join-Path $desktop "e-ПОДНЕСОЦИ · Идризово.lnk"
if (-not (Test-Path $shortcut)) { throw "Desktop shortcut was not created." }
$shortcutItem = Get-Item -LiteralPath $shortcut
if ($shortcutItem.Length -eq 0) { throw "Desktop shortcut is empty." }
# The hosted runner may create a valid shortcut while WScript returns
# empty properties in a non-interactive session. Keep COM diagnostics
# separate from the mandatory installed-file and embedded-icon checks.
function Resolve-ShortcutPath([string]$value) {
  if ([string]::IsNullOrWhiteSpace($value)) { return $null }
  $value = [Environment]::ExpandEnvironmentVariables($value.Trim().Trim('"'))
  if (-not [System.IO.Path]::IsPathRooted($value)) {
    $value = Join-Path $installPath $value
  }
  return $value
}
$rawTarget = ""
$rawIcon = ""
try {
  $link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
  $rawTarget = [string]$link.TargetPath
  $rawIcon = [string]$link.IconLocation
} catch {
  Write-Warning "Shortcut COM metadata unavailable: $_"
}
Write-Host "Desktop shortcut target: $rawTarget"
Write-Host "Desktop shortcut icon location: $rawIcon"
$exeHash = (Get-FileHash -LiteralPath $appExe).Hash
$expectedIconHash = (Get-FileHash -LiteralPath $installedIcon).Hash
$target = Resolve-ShortcutPath $rawTarget
$iconPath = Resolve-ShortcutPath ($rawIcon -replace ',\s*-?\d+\s*$', '')
if ($target) {
  if (-not (Test-Path -LiteralPath $target -PathType Leaf)) { throw "Desktop shortcut target is missing: $target" }
  if ((Get-FileHash -LiteralPath $target).Hash -ne $exeHash) { throw "Desktop shortcut targets a different executable: $target" }
}
if ($iconPath) {
  if (-not (Test-Path -LiteralPath $iconPath -PathType Leaf)) { throw "Desktop shortcut icon file is missing: $iconPath" }
  $iconHash = (Get-FileHash -LiteralPath $iconPath).Hash
  if ($iconHash -ne $expectedIconHash -and $iconHash -ne $exeHash) { throw "Desktop shortcut references a different icon: $iconPath" }
}
if (-not $target -or -not $iconPath) {
  Write-Warning "Runner could not expose all shortcut metadata. Shortcut exists; installed ICO hash and both embedded executable icons are verified separately. Desktop rendering requires an interactive Windows test."
} else {
  Write-Host "Desktop shortcut target and branded icon verified."
}

# Verify the actual installed desktop process before upgrading.
& "../windows-background-smoke.ps1" -Exe $appExe -Title "e-PODNESOCI - Idrizovo"

# Run setup over an existing installation without invoking its uninstaller.
$sentinel = Join-Path $installPath "upgrade-preserve-test.txt"
Set-Content -LiteralPath $sentinel -Value "preserve" -NoNewline
$upgrade = Start-Process -FilePath $installer.FullName -ArgumentList @("/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-", "/TASKS=desktopicon") -Wait -PassThru
if ($upgrade.ExitCode -ne 0) { throw "In-place setup failed ($($upgrade.ExitCode))." }
if (!(Test-Path $appExe) -or (Get-Content -LiteralPath $sentinel -Raw) -ne "preserve") { throw "In-place setup failed to preserve existing installation." }
if ((Get-ChildItem $installPath -Filter "unins*.exe").Count -ne 1) { throw "In-place setup registered a second uninstaller." }
$backupRoot = Join-Path $env:ProgramFiles "ZDNP Upgrade Backups/Online"
$verified = Get-ChildItem -LiteralPath $backupRoot -Directory | Sort-Object Name -Descending | Where-Object { Test-Path (Join-Path $_.FullName 'verified.txt') } | Select-Object -First 1
if (-not $verified) { throw "Verified pre-upgrade backup missing." }
$backupSentinel = Join-Path $verified.FullName 'application/upgrade-preserve-test.txt'
if ((Get-FileHash $backupSentinel).Hash -ne (Get-FileHash $sentinel).Hash) { throw "Upgrade backup byte verification failed." }
if ((Get-FileHash (Join-Path $verified.FullName 'application/zdnp_e_podnesoci.exe')).Hash -ne (Get-FileHash $appExe).Hash) { throw "Previous executable backup hash differs." }
Write-Host "Verified pre-upgrade snapshot retained prior installer files."
Remove-Item -LiteralPath $sentinel
Write-Host "In-place setup smoke check passed; existing installation directory and sentinel retained."
$uninstallProcess = Start-Process -FilePath $uninstaller -ArgumentList @("/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART") -Wait -PassThru
if ($uninstallProcess.ExitCode -ne 0) { throw "Uninstaller exited with code $($uninstallProcess.ExitCode)." }
if (Test-Path $appExe) { throw "Uninstall left the application executable behind." }

Write-Host "Windows installer smoke check passed: install and uninstall completed."
