$ErrorActionPreference = "Stop"

$mainCpp = Join-Path (Get-Location) "windows/runner/main.cpp"
if (-not (Test-Path $mainCpp)) { throw "Flutter Windows runner main.cpp was not generated." }
$content = Get-Content -Raw -Encoding UTF8 $mainCpp
$titlePattern = 'window\.Create\(L"[^"]+"'
if ([regex]::Matches($content, $titlePattern).Count -ne 1) {
  throw "Could not identify exactly one generated Flutter window title."
}
$content = [regex]::Replace($content, $titlePattern, 'window.Create(L"e-PODNESOCI - Idrizovo")', 1)
$sizePattern = 'Win32Window::Size size\(1280,\s*720\);'
if ([regex]::Matches($content, $sizePattern).Count -ne 1) {
  throw "Could not identify the default Flutter window size."
}
$content = [regex]::Replace($content, $sizePattern, 'Win32Window::Size size(1360, 860);', 1)
Set-Content -Path $mainCpp -Value $content -Encoding UTF8
$icon = Join-Path (Get-Location) "windows/runner/resources/app_icon.ico"
if (-not (Test-Path $icon)) { throw "ZDNP Windows application icon was not generated: $icon" }
Write-Host "Windows runner configured: branded title, 1360x860 start size, ZDNP icon."
