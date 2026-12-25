# Process lifecycle test on the compiled Windows executable. The real OS toast
# UI may not be visible on a headless CI runner.
param([Parameter(Mandatory=$true)][string]$Exe,[Parameter(Mandatory=$true)][string]$Title)
$ErrorActionPreference = 'Stop'
if (-not ('ZDNPWindowTest' -as [type])) {
  Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class ZDNPWindowTest {
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string cls,string title);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd,uint msg,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
}
'@
}
$process = Start-Process -FilePath $Exe -ArgumentList '--ci-smoke-background' -PassThru
try {
  $hwnd = [IntPtr]::Zero
  for ($i=0; $i -lt 80 -and $hwnd -eq [IntPtr]::Zero; $i++) {
    Start-Sleep -Milliseconds 250
    $process.Refresh()
    if ($process.HasExited) { throw "Application exited early: $($process.ExitCode)" }
    $hwnd = [ZDNPWindowTest]::FindWindow($null,$Title)
  }
  if ($hwnd -eq [IntPtr]::Zero) { throw "Windows application window not found." }
  Start-Sleep -Seconds 2
  $duplicate = Start-Process -FilePath $Exe -ArgumentList '--ci-smoke-background' -PassThru
  if (-not $duplicate.WaitForExit(10000)) { Stop-Process -Id $duplicate.Id -Force; throw 'Second instance did not exit.' }
  if ($duplicate.ExitCode -ne 0) { throw "Single-instance start failed." }
  $process.Refresh()
  if ($process.HasExited) { throw "Original process exited when opening a second instance." }
  # Win32 tray shell may not exist under a service runner. For WinForms
  # closing-to-tray does not depend on the native shell, but the Online
  # runner intentionally falls back to normal close if tray creation fails.
  $hasShell = [ZDNPWindowTest]::FindWindow('Shell_TrayWnd',$null) -ne [IntPtr]::Zero
  if ($hasShell) {
    [void][ZDNPWindowTest]::PostMessage($hwnd,0x0010,[IntPtr]::Zero,[IntPtr]::Zero)
    Start-Sleep -Seconds 2
    $process.Refresh()
    if ($process.HasExited -or [ZDNPWindowTest]::IsWindowVisible($hwnd)) { throw "Close-to-tray did not keep a hidden running process." }
    [void][ZDNPWindowTest]::PostMessage($hwnd,0x8000+49,[IntPtr]::Zero,[IntPtr]::Zero)
    Start-Sleep -Seconds 1
    if (-not [ZDNPWindowTest]::IsWindowVisible($hwnd)) { throw "Tray restore failed." }
    Write-Host 'Close-to-tray and restore verified.'
  } else { Write-Host 'No interactive Explorer tray; visual tray/balloon test deferred.' }
  [void][ZDNPWindowTest]::PostMessage($hwnd,0x8000+50,[IntPtr]::Zero,[IntPtr]::Zero)
  if (-not $process.WaitForExit(15000)) { throw "Full exit did not terminate background process." }
  Write-Host 'Windows background lifecycle and single-instance verified.'
} finally {
  $process.Refresh()
  if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
}
