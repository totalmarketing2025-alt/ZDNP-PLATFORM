# Run from compat/dual after upgrading the silent r2 installation to r3.
$ErrorActionPreference = 'Stop'
$root = 'C:\ZDNP Test'
$windowExe = Join-Path $root 'desktop\ZDNP-Window.exe'
$desktopDir = [Environment]::GetFolderPath('DesktopDirectory')
$link = Join-Path $desktopDir 'ZDNP е-Поднесоци.lnk'
$oldLink = Join-Path $desktopDir 'ZDNP е-Поднесоци Web.lnk'
if (!(Test-Path -LiteralPath $link) -or (Test-Path -LiteralPath $oldLink)) {
    Get-ChildItem -LiteralPath $desktopDir -Filter 'ZDNP*' | Format-List FullName | Out-Host
    throw "Upgrade must create '$link' and remove '$oldLink'"
}
$shell = New-Object -ComObject WScript.Shell
# Old WScript on an English runner cannot read non-ANSI .lnk paths.
# Read a byte-for-byte copy and still launch the original Unicode shortcut.
$probe = Join-Path $env:TEMP 'zdnp-check.lnk'
Copy-Item -LiteralPath $link -Destination $probe
$shortcut = $shell.CreateShortcut($probe)
Write-Host "Target: $($shortcut.TargetPath) Arguments: $($shortcut.Arguments)"
Remove-Item -LiteralPath $probe
if ($shortcut.TargetPath -ne "$root\ZDNP.exe" -or $shortcut.Arguments) {
    throw "Wrong desktop shortcut: '$($shortcut.TargetPath)' '$($shortcut.Arguments)'"
}
if (!(Test-Path -LiteralPath $windowExe)) { throw "Missing bundled runtime: $windowExe" }

function Get-ZdnpProcesses {
    Get-Process -Name 'ZDNP','Launch32','ZDNP-Window' -ErrorAction SilentlyContinue
}

function Test-ZdnpLaunch([string]$entry, [string]$launcher) {
    Write-Host "Launching '$entry' from '$PWD'"
    if (@(Get-ZdnpProcesses).Count) { throw "Unexpected running ZDNP processes before '$entry'" }
    try {
        Start-Process -FilePath $entry
        $timer = [Diagnostics.Stopwatch]::StartNew()
        do {
            Start-Sleep -Milliseconds 500
            $running = @(Get-ZdnpProcesses)
            $windows = @($running | Where-Object {
                $_.ProcessName -eq 'ZDNP-Window' -and $_.MainWindowHandle -ne 0 -and
                $_.MainWindowTitle -like '*Поднесоци*'
            })
            if ($windows.Count -gt 1) { throw "Multiple matching app windows for '$entry'" }
        } until ($windows.Count -eq 1 -or $timer.Elapsed.TotalSeconds -ge 60)
        if (!$windows.Count) { throw "No visible е-Поднесоци window within 60s for '$entry'" }
        $window = $windows[0]
        if ($window.Path -ne $windowExe) { throw "Unexpected runtime '$($window.Path)', expected '$windowExe'" }
        if (@($running | Where-Object Path -eq $launcher).Count -ne 1) {
            throw "Expected exactly one running '$launcher'"
        }
        Write-Host "Visible window '$($window.MainWindowTitle)' PID $($window.Id) via '$launcher'"
        Start-Sleep -Seconds 2
        if ($window.HasExited -or !$window.CloseMainWindow()) { throw "Window vanished or refused close for '$entry'" }
        $timer.Restart()
        while (@(Get-ZdnpProcesses).Count) {
            if ($timer.Elapsed.TotalSeconds -ge 30) { throw "Processes still running 30s after closing '$entry'" }
            Start-Sleep -Milliseconds 300
        }
        Write-Host "PASS standalone window opened and closed with its launcher: $entry"
    } catch {
        Get-ZdnpProcesses | Format-List Id,ProcessName,Path,MainWindowHandle,MainWindowTitle | Out-Host
        Get-ZdnpProcesses | Where-Object { $_.Path -in @($launcher,$windowExe) } |
            Stop-Process -Force -ErrorAction SilentlyContinue
        throw
    }
}

Test-ZdnpLaunch $link "$root\ZDNP.exe"
if ($env:ZDNP_RECHECK_X64 -eq 'yes') {return}
$client32 = Join-Path $root 'Launch32.exe'
Copy-Item -LiteralPath '.\client386.exe' -Destination $client32
try { Test-ZdnpLaunch $client32 $client32 }
finally { Remove-Item -LiteralPath $client32 -Force -ErrorAction SilentlyContinue }
