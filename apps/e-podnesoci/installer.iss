#ifndef AppVersion
#define AppVersion "0.3.3+10"
#endif

#define AppName "e-ПОДНЕСОЦИ · Идризово"
#define AppExe "zdnp_e_podnesoci.exe"

[Setup]
AppId={{9A576311-5C0E-4A4D-9652-4149B51FCB77}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=ZDNP · I-WORKS North Macedonia
AppPublisherURL=https://zdnp.org
DefaultDirName={autopf}\ZDNP e-PODNESOCI
DefaultGroupName=e-PODNESOCI · Идризово
PrivilegesRequired=admin
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
OutputDir=build\installer
OutputBaseFilename=ZDNP-ePodnesoci-Setup-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
SetupIconFile=windows\runner\resources\app_icon.ico
WizardSmallImageFile=assets\zdnp-idrizovo-emblem.png
WizardSmallImageBackColor=clWhite
UninstallDisplayName={#AppName}
UninstallDisplayIcon={app}\{#AppExe}
SetupLogging=yes
AppMutex=Local\ZDNPOnlineClient
CloseApplications=yes
RestartApplications=no
DisableProgramGroupPage=yes

[Tasks]
Name: "desktopicon"; Description: "Креирај кратенка на работната површина"; GroupDescription: "Дополнителни задачи:"

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "windows\runner\resources\app_icon.ico"; DestDir: "{app}"; DestName: "zdnp-app.ico"; Flags: ignoreversion
Source: "installer\vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
Name: "{autoprograms}\e-ПОДНЕСОЦИ · Идризово"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"; IconFilename: "{app}\zdnp-app.ico"
Name: "{autodesktop}\e-ПОДНЕСОЦИ · Идризово"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"; IconFilename: "{app}\zdnp-app.ico"; Tasks: desktopicon

[Run]
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Се подготвува Microsoft Visual C++ Runtime..."; Check: not IsVCRuntimeInstalled; Flags: waituntilterminated
Filename: "{app}\{#AppExe}"; Description: "Стартувај ја апликацијата"; Flags: postinstall nowait skipifsilent

[Messages]
WelcomeLabel1=Добредојде во инсталерот за {#AppName}
WelcomeLabel2=Инсталерот ќе ја постави апликацијата и потребните Windows компоненти на овој компјутер.
FinishedHeadingLabel=Инсталацијата е завршена
FinishedLabel=Апликацијата е инсталирана и подготвена за користење.

[Code]
#include "..\windows-upgrade-backup.iss"
function IsVCRuntimeInstalled: Boolean;
var
  Installed: Cardinal;
begin
  Result := False;
  if RegQueryDWordValue(HKLM64, 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Installed', Installed) then
    Result := Installed = 1;
end;
