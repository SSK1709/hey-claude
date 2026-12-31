; Per-user installer: no administrator rights needed.
#ifndef Version
#define Version "1.0.0"
#endif
[Setup]
AppId={{6E0B6B5C-2C5E-4C3B-9E55-8D1B0F6C7A21}
AppName=Hey Claude
AppVersion={#Version}
AppPublisher=SSK1709
AppPublisherURL=https://github.com/SSK1709/hey-claude
DefaultDirName={localappdata}\Programs\Hey Claude
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19041
OutputDir=out
OutputBaseFilename=HeyClaude-Windows-Setup
SetupIconFile=icon.ico
UninstallDisplayIcon={app}\HeyClaude.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
[Files]
Source: "out\app\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{userprograms}\Hey Claude"; Filename: "{app}\HeyClaude.exe"
[Run]
Filename: "{app}\HeyClaude.exe"; Description: "Start Hey Claude"; Flags: nowait postinstall skipifsilent
[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/IM HeyClaude.exe /F"; Flags: runhidden; RunOnceId: "stop"
[UninstallDelete]
Type: filesandordirs; Name: "{localappdata}\HeyClaude\moonshine-base-en-1"
[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "HeyClaude"; ValueType: none; Flags: deletevalue uninsdeletevalue
