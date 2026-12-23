#ifndef AppVersion
  #define AppVersion "1.8.0"
#endif
#ifndef BuildDir
  #define BuildDir "..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\dist"
#endif

[Setup]
AppId={{4E21C8B9-8F37-47A2-A193-4D6217E81800}
AppName=HQ AI Studio
AppVersion={#AppVersion}
AppPublisher=Hoang Quoc
AppPublisherURL=https://update.hoangquoc.click
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\agent_command_desktop.exe
DefaultDirName={localappdata}\Programs\HQ AI Studio
DefaultGroupName=HQ AI Studio
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename=AgentCommand-Setup-Windows-x64
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
Type: files; Name: "{autodesktop}\Agent Command.lnk"
Type: files; Name: "{userdesktop}\Agent Command.lnk"
Type: filesandordirs; Name: "{userprograms}\Agent Command"
Type: filesandordirs; Name: "{commonprograms}\Agent Command"

[Icons]
Name: "{group}\HQ AI Studio"; Filename: "{app}\agent_command_desktop.exe"
Name: "{group}\Uninstall HQ AI Studio"; Filename: "{uninstallexe}"
Name: "{autodesktop}\HQ AI Studio"; Filename: "{app}\agent_command_desktop.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\agent_command_desktop.exe"; Description: "Mo HQ AI Studio ngay bay gio"; Flags: nowait postinstall skipifsilent
Filename: "{app}\agent_command_desktop.exe"; Flags: nowait skipifnotsilent

[Code]
function InitializeSetup(): Boolean;
var
  ResultCode: Integer;
begin
  Result := True;
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM agent_command_desktop.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(400);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  Result := '';
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM agent_command_desktop.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(400);
end;
