; Installateur de Fremote pour Windows (Inno Setup). Construit par GitHub : .github/workflows/fremote-windows.yml
#ifndef AppVersion
  #define AppVersion "dev"
#endif

[Setup]
AppId={{B3D7F0C2-41A8-4E65-8F1B-7A2C9D5E6034}
AppName=Fremote
AppVersion={#AppVersion}
AppPublisher=Faxel Kwadio
AppPublisherURL=https://github.com/Faxelh/fremote
DefaultDirName={localappdata}\Programs\Fremote
DefaultGroupName=Fremote
DisableProgramGroupPage=yes
; Installation pour l'utilisateur : aucune demande d'administrateur, mises à jour silencieuses.
PrivilegesRequired=lowest
OutputDir=Output
OutputBaseFilename=Fremote-Setup
SetupIconFile=app_icon.ico
UninstallDisplayIcon={app}\fremote.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
; Demande à Windows de relire les icônes (sinon l'ancienne reste affichée après une mise à jour).
ChangesAssociations=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Fremote"; Filename: "{app}\fremote.exe"
Name: "{autodesktop}\Fremote"; Filename: "{app}\fremote.exe"; Tasks: desktopicon

[Run]
Filename: "{sys}\ie4uinit.exe"; Parameters: "-show"; Flags: runhidden nowait skipifdoesntexist
Filename: "{app}\fremote.exe"; Description: "{cm:LaunchProgram,Fremote}"; Flags: nowait postinstall skipifsilent
; Après une mise à jour silencieuse, Fremote se relance tout seul.
Filename: "{app}\fremote.exe"; Flags: nowait; Check: WizardSilent
