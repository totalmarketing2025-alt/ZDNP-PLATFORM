$ErrorActionPreference = "Stop"

$mainCpp = Join-Path (Get-Location) "windows/runner/main.cpp"
if (-not (Test-Path $mainCpp)) { throw "Flutter Windows runner main.cpp was not generated." }
$content = Get-Content -Raw -Encoding UTF8 $mainCpp
$titlePattern = 'window\.Create\(L"[^"]+"'
if ([regex]::Matches($content, $titlePattern).Count -ne 1) {
  throw "Could not identify exactly one generated Flutter window title."
}
$content = [regex]::Replace($content, $titlePattern, 'window.Create(L"e-PODNESOCI - Idrizovo"', 1)
$sizePattern = 'Win32Window::Size size\(1280,\s*720\);'
if ([regex]::Matches($content, $sizePattern).Count -ne 1) {
  throw "Could not identify the default Flutter window size."
}
$content = [regex]::Replace($content, $sizePattern, 'Win32Window::Size size(1360, 860);', 1)
Set-Content -Path $mainCpp -Value $content -Encoding UTF8
$icon = Join-Path (Get-Location) "windows/runner/resources/app_icon.ico"
if (-not (Test-Path $icon)) { throw "ZDNP Windows application icon was not generated: $icon" }
Write-Host "Windows runner configured: branded title, 1360x860 start size, ZDNP icon."

# Generated runner is deliberately patched after flutter create, before the build.
$native = Join-Path (Get-Location) "windows-native/windows_background.h"
Copy-Item $native "windows/runner/windows_background.h" -Force
$flutterWindow = "windows/runner/flutter_window.cpp"
$cpp = Get-Content -Raw -Encoding UTF8 $flutterWindow
$cpp = '#include "windows_background.h"' + "`n" + $cpp
$anchor = 'RegisterPlugins\(flutter_controller_->engine\(\)\);'
if ([regex]::Matches($cpp,$anchor).Count -ne 1) { throw "Flutter plugin attach point changed." }
$cpp = [regex]::Replace($cpp,$anchor,'RegisterPlugins(flutter_controller_->engine());' + "`n" + '  zdnp_background::Attach(GetHandle(), flutter_controller_->engine()->messenger());')
$show = 'this->Show\(\);'
if ([regex]::Matches($cpp,$show).Count -ne 1) { throw "Flutter first frame callback changed." }
$cpp = [regex]::Replace($cpp,$show,'if (!zdnp_background::StartHidden()) this->Show();')
Set-Content -Path $flutterWindow -Value $cpp -Encoding UTF8
$content = Get-Content -Raw -Encoding UTF8 $mainCpp
$entry = 'FlutterWindow window\(project\);'
if ([regex]::Matches($content,$entry).Count -ne 1) { throw "Flutter runner entry changed." }
$content = [regex]::Replace($content,$entry,@'
HANDLE zdnp_instance_mutex = CreateMutexW(nullptr, FALSE, L"Local\\ZDNPOnlineClient");
  if (!zdnp_instance_mutex) return EXIT_FAILURE;
  if (GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = FindWindowW(nullptr, L"e-PODNESOCI - Idrizovo");
    if (existing) PostMessageW(existing, WM_APP + 49, 0, 0);
    CloseHandle(zdnp_instance_mutex);
    return EXIT_SUCCESS;
  }
  FlutterWindow window(project);
'@)
Set-Content -Path $mainCpp -Value $content -Encoding UTF8
$cmake = "windows/runner/CMakeLists.txt"
Add-Content -Path $cmake -Value 'target_link_libraries(${BINARY_NAME} PRIVATE shell32 advapi32)'
Write-Host "Windows tray, background start, single-instance and native notification channel configured."
