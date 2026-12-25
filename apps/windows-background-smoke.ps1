# The child tests its real close/restore handlers on its own UI thread, avoiding
# unreliable cross-desktop FindWindow calls on hosted Windows runners.
param([Parameter(Mandatory=$true)][string]$Exe,[Parameter(Mandatory=$true)][string]$Title)
$ErrorActionPreference = 'Stop'
$result = Join-Path $env:RUNNER_TEMP ('zdnp-background-' + [guid]::NewGuid().ToString('N') + '.txt')
$env:ZDNP_SMOKE_RESULT = $result
$process = Start-Process -FilePath $Exe -ArgumentList '--ci-smoke-background' -PassThru
try {
  for ($i=0; $i -lt 80 -and !(Test-Path $result); $i++) {
    Start-Sleep -Milliseconds 250
    $process.Refresh()
    if ($process.HasExited) { throw "Application exited before its background self-test: $($process.ExitCode)" }
  }
  if (!(Test-Path $result)) { throw "No result from the installed application's background self-test ($Title)." }
  $message = Get-Content -LiteralPath $result -Raw
  if ($message -notmatch '^PASS ') { throw "Background self-test failed: $message" }
  Write-Host $message
  $duplicate = Start-Process -FilePath $Exe -ArgumentList '--ci-smoke-background' -PassThru
  if (-not $duplicate.WaitForExit(10000)) { Stop-Process -Id $duplicate.Id -Force; throw 'Second instance did not exit.' }
  if ($duplicate.ExitCode -ne 0) { throw "Single-instance start failed." }
  $process.Refresh()
  if ($process.HasExited) { throw "Original process exited when opening a second instance." }
  if (-not $process.WaitForExit(25000)) { throw "Full exit did not terminate background process." }
  Write-Host 'Windows background lifecycle and single-instance verified.'
} finally {
  $process.Refresh()
  if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
  Remove-Item Env:ZDNP_SMOKE_RESULT -ErrorAction SilentlyContinue
  Remove-Item $result -ErrorAction SilentlyContinue
}
