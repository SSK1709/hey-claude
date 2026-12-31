; Per-user installer: no administrator rights needed.
#ifndef Version
#define Version "1.0.0"
#endif
[Setup]
AppId={{6E0B6B5C-2C5E-4C3B-9E55-8D1B0F6C7A21}
AppName=Effie
AppVersion={#Version}
AppPublisher=SSK1709
AppPublisherURL=https://github.com/SSK1709/effie
DefaultDirName={localappdata}\Programs\Effie
DisableProgramGroupPage=yes
DisableDirPage=yes
UsePreviousAppDir=no
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19041
OutputDir=out
OutputBaseFilename=Effie-Windows-Setup
SetupIconFile=icon.ico
UninstallDisplayIcon={app}\Effie.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
[InstallDelete]
; Left over from versions named Hey Claude
Type: files; Name: "{app}\HeyClaude.*"
Type: files; Name: "{userprograms}\Hey Claude.lnk"
[Files]
Source: "out\app\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{userprograms}\Effie"; Filename: "{app}\Effie.exe"
[Run]
Filename: "{app}\Effie.exe"; Description: "Start Effie"; Flags: nowait postinstall skipifsilent
[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/IM Effie.exe /F"; Flags: runhidden; RunOnceId: "stop"
[UninstallDelete]
Type: filesandordirs; Name: "{localappdata}\Effie\moonshine-base-en-1"
[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "HeyClaude"; ValueType: none; Flags: deletevalue
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "Effie"; ValueType: none; Flags: deletevalue uninsdeletevalue
