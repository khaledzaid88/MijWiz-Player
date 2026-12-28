; MijWiz for Windows — installer (Inno Setup 6).
; Installs for the current user only (no admin), so the in-app updater can run
; it silently over the old version; MijWiz opens again when it's done.
#define MyVersion GetEnv("MIJWIZ_VERSION")
#if MyVersion == ""
  #define MyVersion "0.0"
#endif

[Setup]
AppId={{8F3C2A51-6E0B-4C1F-9C3A-4D2E7B6A9F10}
AppName=MijWiz
AppVersion={#MyVersion}
AppVerName=MijWiz {#MyVersion}
AppPublisher=MijWiz
DefaultDirName={localappdata}\Programs\MijWiz
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\build\installer
OutputBaseFilename=MijWiz-{#MyVersion}-Windows-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\MijWiz.exe
UninstallDisplayName=MijWiz
Compression=lzma2/max
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
WizardStyle=modern

[Languages]
#if FileExists(AddBackslash(CompilerPath) + "Languages\Arabic.isl")
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"
#endif
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\MijWiz"; Filename: "{app}\MijWiz.exe"
Name: "{autodesktop}\MijWiz"; Filename: "{app}\MijWiz.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\MijWiz.exe"; Description: "{cm:LaunchProgram,MijWiz}"; Flags: nowait postinstall
