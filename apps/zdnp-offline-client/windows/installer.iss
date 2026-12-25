#define AppExe "ZdnpOfflineClient.exe"
#define ZDNPOffline
[Setup]
AppId={{18C1C5B0-F161-4F2E-98A9-4BA735C4C8AB}
AppName=ZDNP Offline
AppVersion=0.3.3
AppPublisher=I-WORKS North Macedonia
DefaultDirName={localappdata}\Programs\ZDNP Offline
DefaultGroupName=ZDNP Offline
PrivilegesRequired=lowest
OutputDir=build\installer
OutputBaseFilename=ZDNP-Offline-Setup
Compression=lzma2
SolidCompression=yes
UninstallDisplayIcon={app}\ZdnpOfflineClient.exe
AppMutex=Local\ZDNPOfflineUI
CloseApplications=yes
RestartApplications=no
[Files]
Source: "bin\Release\ZdnpOfflineClient.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "bin\Release\ZdnpOfflineClient.exe.config"; DestDir: "{app}"; Flags: ignoreversion
[Icons]
Name: "{group}\ZDNP Offline"; Filename: "{app}\ZdnpOfflineClient.exe"
[Run]
Filename: "{app}\ZdnpOfflineClient.exe"; Parameters: "--install-task"; Flags: runhidden waituntilterminated
Filename: "{app}\ZdnpOfflineClient.exe"; Description: "Open ZDNP Offline"; Flags: nowait postinstall skipifsilent
[UninstallRun]
Filename: "{app}\ZdnpOfflineClient.exe"; Parameters: "--remove-task"; Flags: runhidden waituntilterminated; RunOnceId: "RemoveZDNPBackupTask"
[Code]
#include "..\..\windows-upgrade-backup.iss"
function InitializeSetup(): Boolean;
var
  Release: Cardinal;
begin
  Result := RegQueryDWordValue(HKLM, 'SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full', 'Release', Release) and (Release >= 528040);
  if not Result then
    MsgBox('ZDNP Offline requires Microsoft .NET Framework 4.8 or newer.', mbError, MB_OK);
end;
