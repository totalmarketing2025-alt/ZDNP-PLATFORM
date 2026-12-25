// Shared Inno Setup upgrade snapshot. Keep snapshots outside the install tree;
// never copy authenticated session tokens or touch arbitrary disks.
var
  UpgradeSnapshot: String;
  UpgradeAppCopied, UpgradeStarted, UpgradeSucceeded: Boolean;

function CopyVerifiedTree(SourceDir, DestDir: String): Boolean;
var
  Entry: TFindRec;
  SourceFile, DestFile, SourceHash: String;
begin
  Result := False;
  if not DirExists(SourceDir) then begin Result := True; exit; end;
  if not ForceDirectories(DestDir) then exit;
  if FindFirst(AddBackslash(SourceDir) + '*', Entry) then
  try
    repeat
      if (Entry.Name <> '.') and (Entry.Name <> '..') then
      begin
        SourceFile := AddBackslash(SourceDir) + Entry.Name;
        DestFile := AddBackslash(DestDir) + Entry.Name;
        // Never traverse links or junctions; fail closed on unexpected paths.
        if (Entry.Attributes and $400) <> 0 then exit;
        if (Entry.Attributes and FILE_ATTRIBUTE_DIRECTORY) <> 0 then
        begin
          if not CopyVerifiedTree(SourceFile, DestFile) then exit;
        end else begin
          SourceHash := GetSHA256OfFile(SourceFile);
          if (SourceHash = '') or (not CopyFile(SourceFile, DestFile, False)) then exit;
          if (GetSHA256OfFile(DestFile) <> SourceHash) or
             (GetSHA256OfFile(SourceFile) <> SourceHash) then exit;
        end;
      end;
    until not FindNext(Entry);
  finally
    FindClose(Entry);
  end;
  Result := True;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Base, AppPath, DataPath, Stamp, Target: String;
  Index: Integer;
begin
  Result := '';
  AppPath := ExpandConstant('{app}');
#ifdef ZDNPOffline
  Base := ExpandConstant('{localappdata}\ZDNP\UpgradeBackups\Offline');
  DataPath := ExpandConstant('{localappdata}\ZDNP\Offline');
#else
  Base := ExpandConstant('{autopf}\ZDNP Upgrade Backups\Online');
  DataPath := '';
#endif
  if not FileExists(AddBackslash(AppPath) + '{#AppExe}') and
     ((DataPath = '') or not DirExists(DataPath)) then exit;
  // A successful prior attempt in the same wizard need not be repeated.
  if (UpgradeSnapshot <> '') and FileExists(AddBackslash(UpgradeSnapshot) + 'verified.txt') then exit;
  Stamp := GetDateTimeString('yyyy-mm-dd_hh-nn-ss', '-', ':');
  Target := AddBackslash(Base) + Stamp;
  Index := 0;
  while DirExists(Target) do begin
    Index := Index + 1;
    Target := AddBackslash(Base) + Stamp + '-' + IntToStr(Index);
  end;
  try
    if not ForceDirectories(Target) then RaiseException('Cannot create upgrade backup directory');
    if FileExists(AddBackslash(AppPath) + '{#AppExe}') then
    begin
      if not CopyVerifiedTree(AppPath, AddBackslash(Target) + 'application') then RaiseException('Application backup verification failed');
      UpgradeAppCopied := True;
    end;
    if (DataPath <> '') and DirExists(DataPath) then
      if not CopyVerifiedTree(DataPath, AddBackslash(Target) + 'offline-data') then RaiseException('Offline data backup verification failed');
    if not SaveStringToFile(AddBackslash(Target) + 'verified.txt', 'SHA-256 verified before setup: ' + Stamp, False) then
      RaiseException('Cannot write verification marker');
    UpgradeSnapshot := Target;
    Log('ZDNP pre-upgrade backup verified: ' + UpgradeSnapshot);
  except
    UpgradeAppCopied := False;
    // Delete only the incomplete directory this installer created; original data stays untouched.
    if DirExists(Target) then DelTree(Target, True, True, True);
    Result := 'Резервната копија пред надградба не успеа. Провери слободен простор, дозволи и затвори ја апликацијата. Инсталацијата е прекината.';
    Log('ZDNP pre-upgrade backup failed: ' + GetExceptionMessage);
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then UpgradeStarted := True;
  if CurStep = ssDone then UpgradeSucceeded := True;
end;

procedure DeinitializeSetup();
begin
  if UpgradeStarted and not UpgradeSucceeded and UpgradeAppCopied and (UpgradeSnapshot <> '') then
  begin
    // Inno performs its own rollback first. Restore verified previous files
    // as an additional safeguard; do not revert or overwrite offline records.
    try
      if not CopyVerifiedTree(AddBackslash(UpgradeSnapshot) + 'application', ExpandConstant('{app}')) then
        RaiseException('Application restore failed');
      Log('ZDNP previous application files restored after unsuccessful setup.');
    except
      Log('ZDNP automatic file restore failed: ' + GetExceptionMessage + '; manual backup at ' + UpgradeSnapshot);
      if not WizardSilent then MsgBox('Претходната копија е зачувана во: ' + UpgradeSnapshot, mbError, MB_OK);
    end;
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
  begin
#ifdef ZDNPOffline
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'ZDNPOffline');
    RegDeleteValue(HKCU, 'Software\ZDNP\Offline', 'StartupConfigured');
    RegDeleteValue(HKCU, 'Software\ZDNP\Offline', 'NotificationSession');
#else
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'ZDNPOnline');
    RegDeleteValue(HKCU, 'Software\ZDNP\Online', 'StartupConfigured');
#endif
  end;
end;
