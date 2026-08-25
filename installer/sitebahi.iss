; SITEBAHI — Windows installer
;
; SITEBAHI is distributed as a sideloaded application: it is not on the
; Microsoft Store, so this script is the whole delivery mechanism for Windows.
; It has to do the three things a store would otherwise do — put the files
; somewhere sane, make the app findable, and take itself off cleanly.
;
; What it deliberately does NOT do:
;   * It never touches %LOCALAPPDATA%\sitebahi. That is where the SQLite
;     database, the photos and the exports live. An upgrade must not lose a
;     user's site records, and an uninstall must not delete their ledger
;     without asking (see the [UninstallDelete]/[Code] section — the data is
;     kept and its location is shown).
;   * It does not require administrator rights. A site engineer on a company
;     laptop usually does not have them, so the default is a per-user install.
;
; Build it with:
;     iscc installer\sitebahi.iss
; after `flutter build windows --release`. scripts\build_windows.bat does both.

#define AppName        "SITEBAHI"
#define AppVersion     "1.0.0"
#define AppPublisher   "SITEBAHI"
#define AppExeName     "sitebahi.exe"
#define AppTagline     "Know Every Site. Control Every Rupee."

; Where flutter build windows puts the bundle. Overridable so CI can point at
; an artifact directory:  iscc /DBuildDir=... installer\sitebahi.iss
#ifndef BuildDir
  #define BuildDir "..\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "..\build\installer"
#endif

[Setup]
; A fixed GUID is what lets a later version recognise and replace this one.
; Never change it, or upgrades turn into second copies.
AppId={{7F2C9A41-5B8E-4D63-9E17-A4C0D8B25E39}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppComments={#AppTagline}
VersionInfoVersion={#AppVersion}
VersionInfoProductName={#AppName}
VersionInfoDescription={#AppName} — construction site and money tracking

DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=no
AllowNoIcons=yes
LicenseFile=
InfoBeforeFile=
OutputDir={#OutputDir}
OutputBaseFilename=SITEBAHI-{#AppVersion}-windows-x64-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName} {#AppVersion}

Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

; Per-user by default — no UAC prompt, no admin rights needed. A user who
; wants an all-users install can still elevate; Inno handles both from this.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline

; Refuse to install on anything older than Windows 10, which is the floor for
; the Flutter Windows embedder.
MinVersion=10.0

CloseApplications=yes
CloseApplicationsFilter=*.exe,*.dll
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Shortcuts:"
Name: "startmenuicon"; Description: "Create a &Start menu entry"; GroupDescription: "Shortcuts:"; Flags: checkedonce

[Files]
; The executable first, then everything else the bundle needs. `recursesubdirs`
; picks up data\flutter_assets and the plugin DLLs (sqlite3.dll and friends) —
; missing any one of them produces an app that starts and then dies with no
; message, so the whole Release folder is taken wholesale rather than listed.
Source: "{#BuildDir}\{#AppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Comment: "{#AppTagline}"; Tasks: startmenuicon
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"; Tasks: startmenuicon
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Comment: "{#AppTagline}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Open {#AppName} now"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Only the program folder. The data folder is left alone on purpose.
Type: filesandordirs; Name: "{app}"

[Messages]
WelcomeLabel2=This will install [name/ver] on your computer.%n%n{#AppTagline}%n%nYour site records are stored on this computer only. Nothing is uploaded.

[Code]
{ Where the app keeps its database, photos and exports. This must match
  getApplicationSupportDirectory() on Windows, which is
  %APPDATA%\<company>\<product>. Flutter derives that from the exe's version
  info, so for this build it is APPDATA\com.sitebahi\sitebahi. }
function DataDir(): String;
begin
  Result := ExpandConstant('{userappdata}') + '\com.sitebahi\sitebahi';
end;

{ On uninstall, tell the user their ledger is being kept and where it is. A
  construction ledger is not something to delete as a side effect of removing
  a program, so this asks rather than assumes. }
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Dir: String;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    Dir := DataDir();
    if DirExists(Dir) then
    begin
      if MsgBox('Your site records, photos and exports are still on this computer:' + #13#10 + #13#10
                + Dir + #13#10 + #13#10
                + 'Keep them, in case you reinstall {#AppName} later?' + #13#10
                + '(Choose No to delete everything permanently.)',
                mbConfirmation, MB_YESNO) = IDNO then
      begin
        if MsgBox('Delete all SITEBAHI data permanently?' + #13#10 + #13#10
                  + 'Every site, day, bill and photo will be gone. This cannot be undone.',
                  mbCriticalError, MB_YESNO) = IDYES then
          DelTree(Dir, True, True, True);
      end;
    end;
  end;
end;
