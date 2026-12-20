; Compile via Package.ps1. It stages an allowlisted payload and sets GuardPayload
; and GuardVersion. Inno Setup 6.7+ supports the dynamic light/dark wizard.
#ifndef GuardPayload
  #error Build with Windows/Tools/Package.ps1
#endif
#ifndef GuardVersion
  #error Missing GuardVersion
#endif
#define GuardExe "SkydiveWeChatGuard.exe"

[Setup]
AppId=SkydiveWeChatGuard.Desktop
AppName={cm:GuardName}
AppVersion={#GuardVersion}
AppPublisher=Skydive Guard for WeChat contributors
AppSupportURL=https://github.com/lixon5110/ApplicationIsolationManager
VersionInfoDescription=Skydive Guard for WeChat Installer
VersionInfoProductName=Skydive Guard for WeChat
VersionInfoVersion={#GuardVersion}.0
DefaultDirName={localappdata}\Programs\SkydiveWeChatGuard
MinVersion=10.0.19041
PrivilegesRequired=lowest
AppMutex=Local\SkydiveWeChatGuard.Desktop
SetupMutex=Local\SkydiveWeChatGuard.Installer
CloseApplications=no
RestartApplications=no
UninstallDisplayIcon={app}\{#GuardExe}
DisableProgramGroupPage=yes
WizardStyle=modern dynamic
SetupIconFile=..\Assets\Guard.ico
Compression=lzma2
SolidCompression=yes
OutputBaseFilename=SkydiveWeChatGuard-Windows-Setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "zhCN"; MessagesFile: "ChineseSimplified.isl"

[CustomMessages]
english.GuardName=Skydive Guard for WeChat
zhCN.GuardName=Skydive 微信守护

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "{#GuardPayload}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{userprograms}\{cm:GuardName}"; Filename: "{app}\{#GuardExe}"; WorkingDir: "{app}"
Name: "{userdesktop}\{cm:GuardName}"; Filename: "{app}\{#GuardExe}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#GuardExe}"; Description: "{cm:LaunchProgram,{cm:GuardName}}"; Flags: postinstall nowait unchecked skipifsilent runasoriginaluser

[Code]
procedure RemoveOwnLoginShortcut;
var
  ShortcutPath, Target, Arguments: String;
  Shell, Folder, Item, Shortcut: Variant;
  Found: TFindRec;
begin
  { Login is opt-in inside the app. Never remove a portable copy's shortcut. }
  ShortcutPath := ExpandConstant('{userstartup}\Skydive Guard for WeChat.lnk');
  if not FindFirst(ShortcutPath, Found) then Exit;
  try
    if (Found.Attributes and (FILE_ATTRIBUTE_REPARSE_POINT or FILE_ATTRIBUTE_DIRECTORY)) <> 0 then Exit;
  finally
    FindClose(Found);
  end;
  try
    Shell := CreateOleObject('Shell.Application');
    Folder := Shell.NameSpace(ExtractFileDir(ShortcutPath));
    Item := Folder.ParseName(ExtractFileName(ShortcutPath));
    Shortcut := Item.GetLink;
    Target := Shortcut.Path;
    Arguments := Shortcut.Arguments;
    if (CompareText(Target, ExpandConstant('{app}\{#GuardExe}')) = 0) and
       (Arguments = '--background') then
    begin
      if not DeleteFile(ShortcutPath) then Log('Could not remove the login shortcut.');
    end;
  except
    Log('Could not verify ownership. The login shortcut was left unchanged.');
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then RemoveOwnLoginShortcut;
end;
