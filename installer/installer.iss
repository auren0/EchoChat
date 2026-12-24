; EchoChat Windows Installer (Inno Setup 6)
; App ID: io.github.auren0.echochat
; Repository: https://github.com/auren0/echochat
;
; Bundled VC++ Runtime DLLs:
; Flutter Windows release builds dynamically link against the Microsoft Visual C++
; 2015-2022 Runtime (msvcp140.dll, vcruntime140.dll, vcruntime140_1.dll).
; Because clean Windows installations may not have the VC++ Redistributable installed,
; installer/build_installer.ps1 stages these three x64 DLLs next to echochat.exe in
; {#BuildDir} so both the installer and the portable zip run out of the box.

#ifndef MyAppVersion
  #define MyAppVersion "0.2.0"
#endif

#ifndef BuildDir
  #define BuildDir "..\build\windows\x64\runner\Release"
#endif

#define MyAppName "EchoChat"
#define MyAppPublisher "auren0"
#define MyAppURL "https://github.com/auren0/echochat"
#define MyAppExeName "echochat.exe"

[Setup]
; Fixed GUID uniquely identifying EchoChat (io.github.auren0.echochat). Do not change between releases.
AppId={{53AA417A-8B66-4F1C-B586-43C0D6638760}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
; Per-user install by default (no UAC prompt); user can switch to all-users/admin in the wizard.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
OutputDir=..\dist
OutputBaseFilename=EchoChat-Setup-{#MyAppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
DisableProgramGroupPage=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[CustomMessages]
english.RemoveUserData=Do you also want to delete your EchoChat settings, saved tabs, and local cache?%n%nChoose No to keep your data for future installations.
russian.RemoveUserData=Удалить также настройки EchoChat, сохранённые вкладки и локальный кэш?%n%nВыберите «Нет», чтобы сохранить данные для будущих установок.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; Includes echochat.exe, Flutter engine/plugins, data/, and bundled VC++ runtime DLLs
; (msvcp140.dll, vcruntime140.dll, vcruntime140_1.dll) staged next to echochat.exe.
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  UserDataDir: String;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    // Flutter path_provider_windows stores app support data under %APPDATA%\<CompanyName>\<ProductName>.
    UserDataDir := ExpandConstant('{userappdata}\io.github.auren0\EchoChat');
    if (not UninstallSilent) and DirExists(UserDataDir) then
    begin
      if MsgBox(ExpandConstant('{cm:RemoveUserData}'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      begin
        DelTree(UserDataDir, True, True, True);
        RemoveDir(ExpandConstant('{userappdata}\io.github.auren0'));
      end;
    end;
  end;
end;
