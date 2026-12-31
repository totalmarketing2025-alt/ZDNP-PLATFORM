$ErrorActionPreference = 'Stop'
# One 32-bit desktop runtime works on both Win7 x86 and x64 (WoW64).
$zip = 'electron-v22.3.27-win32-ia32.zip'
npm install --ignore-scripts --no-audit --no-fund --no-save electron@22.3.27 @electron/fuses@1.8.0
if ($LASTEXITCODE) {throw 'runtime manifest'}
$expected = (Get-Content node_modules/electron/checksums.json -Raw | ConvertFrom-Json).$zip
if (!$expected) {throw "Missing checksum $zip"}
curl.exe -fsSL --retry 3 "https://github.com/electron/electron/releases/download/v22.3.27/$zip" -o $zip
if ($LASTEXITCODE -or (Get-FileHash $zip).Hash -ne $expected) {throw 'Desktop runtime checksum mismatch'}
7z x -y "-odesktop" $zip | Out-Null
if ($LASTEXITCODE) {throw 'runtime extraction'}
Rename-Item desktop/electron.exe ZDNP-Window.exe
Remove-Item desktop/resources/default_app.asar -ErrorAction SilentlyContinue
Copy-Item window desktop/resources/app -Recurse
node -e "const {flipFuses,FuseVersion,FuseV1Options:F}=require('@electron/fuses');flipFuses('desktop/ZDNP-Window.exe',{version:FuseVersion.V1,[F.RunAsNode]:false,[F.EnableNodeOptionsEnvironmentVariable]:false,[F.EnableNodeCliInspectArguments]:false}).catch(e=>{console.error(e);process.exit(1)})"
if ($LASTEXITCODE) {throw 'runtime configuration'}
