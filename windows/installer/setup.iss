; Installs for the one who runs it, so Windows asks for no administrator. A new
; version goes over the old one and touches none of its data, which is in
; %LOCALAPPDATA%\Zabonak\Zabonak.
#define Exe "Zabonak.exe"
#define Runtime "{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"

[Setup]
; Never change: this is how Windows knows it is the same program.
AppId={{8C0F1C53-4B0E-4C1B-9A57-2B7E0D9C6E41}
AppName=زبونك
AppVersion={#Version}
VersionInfoVersion={#Version}
AppPublisher=Zabonak
DefaultDirName={localappdata}\Programs\Zabonak
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
CloseApplications=force
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#Exe}
OutputDir=..\..\build\setup
OutputBaseFilename=Zabonak-Setup-{#Version}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "ar"; MessagesFile: "compiler:Languages\Arabic.isl"

[InstallDelete]
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs
Source: "..\..\build\webview2.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall; Check: NoRuntime

[Icons]
Name: "{autoprograms}\زبونك"; Filename: "{app}\{#Exe}"
Name: "{autodesktop}\زبونك"; Filename: "{app}\{#Exe}"

[Run]
Filename: "{tmp}\webview2.exe"; Parameters: "/silent /install"; StatusMsg: "بثبّت جزء ناقص من ويندوز..."; Check: NoRuntime
Filename: "{app}\{#Exe}"; Description: "افتح زبونك"; Flags: nowait postinstall skipifsilent

[Code]
function Found(Root: Integer; Key: String): Boolean;
var
  Version: String;
begin
  Result := RegQueryStringValue(Root, Key + '\Microsoft\EdgeUpdate\Clients\{#Runtime}', 'pv', Version)
    and (Version <> '') and (Version <> '0.0.0.0');
end;

function NoRuntime: Boolean;
begin
  Result := not (Found(HKLM32, 'SOFTWARE') or Found(HKCU, 'Software'));
end;
