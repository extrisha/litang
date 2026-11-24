#ifndef MyAppVersion
  #define MyAppVersion "0.8.6"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif

[Setup]
AppId={{8E9A7A4C-5F31-4B87-9D5E-1A4E5D2B7C01}
AppName=理堂
AppVersion={#MyAppVersion}
AppPublisher=LiTang
AppPublisherURL=https://github.com/extrisha/Sawayaka516
DefaultDirName={code:GetDefaultDir}
DefaultGroupName=理堂
DisableProgramGroupPage=yes
PrivilegesRequired=admin
OutputDir={#OutputDir}
OutputBaseFilename=litang-windows-x64-setup
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\litang.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
CloseApplicationsFilter=*.exe,*.dll
RestartApplications=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
#if FileExists(CompilerPath + "Languages\ChineseSimplified.isl")
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"
#else
Name: "english"; MessagesFile: "compiler:Default.isl"
#endif

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\理堂"; Filename: "{app}\litang.exe"; AppUserModelID: "LiTang.CampusAssistant.Desktop"
Name: "{group}\{cm:UninstallProgram,理堂}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\理堂"; Filename: "{app}\litang.exe"; Tasks: desktopicon; AppUserModelID: "LiTang.CampusAssistant.Desktop"

[Run]
Filename: "{app}\litang.exe"; Description: "{cm:LaunchProgram,理堂}"; Flags: nowait postinstall runasoriginaluser

[UninstallDelete]
Type: files; Name: "{app}\.installed"

[Code]
function GetDefaultDir(Param: string): string;
var
  PrevDir: string;
  LocalDir: string;
begin
  if RegQueryStringValue(
       HKCU,
       'Software\Microsoft\Windows\CurrentVersion\Uninstall\{8E9A7A4C-5F31-4B87-9D5E-1A4E5D2B7C01}_is1',
       'InstallLocation',
       PrevDir) then
  begin
    PrevDir := RemoveBackslashUnlessRoot(PrevDir);
    if (PrevDir <> '') and FileExists(PrevDir + '\litang.exe') then
    begin
      Result := PrevDir;
      Exit;
    end;
  end;

  LocalDir := ExpandConstant('{localappdata}\Programs\LiTang');
  if FileExists(LocalDir + '\litang.exe') then
  begin
    Result := LocalDir;
    Exit;
  end;

  Result := ExpandConstant('{autopf}\LiTang');
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
  begin
    SaveStringToFile(ExpandConstant('{app}\.installed'), 'inno-setup' + #13#10, False);
  end;
end;
