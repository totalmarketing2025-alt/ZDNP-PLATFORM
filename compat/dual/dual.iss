[Setup]
AppId={{EF292A63-B8F4-489A-B0C0-35F8D85C5325}
AppName=ZDNP е-Поднесоци Web
AppVersion=0.3.3.11
AppPublisher=ZDNP
DefaultDirName={localappdata}\Programs\ZDNP-Web
DefaultGroupName=ZDNP е-Поднесоци Web
PrivilegesRequired=lowest
MinVersion=6.1sp1
OutputDir=out
OutputBaseFilename=ZDNP-ePodnesoci-0.3.3-r2-Win7-x86-x64
SetupIconFile=zdnp.ico
UninstallDisplayIcon={app}\zdnp.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
[Files]
Source: "client386.exe"; DestDir: "{app}"; DestName: "ZDNP.exe"; Check: not IsWin64; Flags: ignoreversion
Source: "clientamd64.exe"; DestDir: "{app}"; DestName: "ZDNP.exe"; Check: IsWin64; Flags: ignoreversion
Source: "zdnp.ico"; DestDir: "{app}"; Flags: ignoreversion
[Icons]
Name: "{autoprograms}\ZDNP е-Поднесоци Web"; Filename: "{app}\ZDNP.exe"; IconFilename: "{app}\zdnp.ico"
Name: "{autodesktop}\ZDNP е-Поднесоци Web"; Filename: "{app}\ZDNP.exe"; IconFilename: "{app}\zdnp.ico"
[Run]
Filename: "{app}\ZDNP.exe"; Description: "Отвори е-Поднесоци во прелистувачот"; Flags: postinstall nowait skipifsilent
