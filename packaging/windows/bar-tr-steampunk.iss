; BAR-TR-Steampunk Inno Setup 6 kurulum betiği
; Lisans: GPL-2.0-or-later

#define MyAppName "BAR-TR-Steampunk"
#define MyAppPkgSlug "bar-tr-steampunk"
#define MyAppVersion "0.1.0-mvp"
#define MyAppPublisher "BAR-TR-Steampunk Community Fork"
#define MyAppURL "https://gitmuhammedalbayrak.github.io/Beyond-All-Reason/"
#define MyAppExeName "host_match.ps1"

[Setup]
AppId={{8E5F4A21-7C3B-4D19-9A62-5E1B0C7D2F01}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL=https://github.com/gitmuhammedalbayrak/Beyond-All-Reason/releases/latest
DefaultDirName={localappdata}\BAR-TR-Steampunk
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
LicenseFile=..\..\LICENSE.md
OutputDir=..\..\dist
OutputBaseFilename={#MyAppPkgSlug}-{#MyAppVersion}-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\..\dist\{#MyAppPkgSlug}-{#MyAppVersion}.sdz"; DestDir: "{app}\games"; Flags: ignoreversion
Source: "..\..\dist\multiplayer\host_match.ps1"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "..\..\dist\play_solo.ps1"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "..\..\dist\multiplayer\*"; DestDir: "{app}\multiplayer"; Flags: ignoreversion recursesubdirs createallsubdirs skipifsourcedoesntexist
Source: "install-windows.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\dist\springsettings.cfg"; DestDir: "{app}"; Flags: ignoreversion onlyifdoesntexist skipifsourcedoesntexist
Source: "..\..\THIRD_PARTY_NOTICES.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\CHANGELOG.md"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "..\..\LICENSE.md"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#MyAppName} (Tek Oyunculu)"; Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\play_solo.ps1"""; WorkingDir: "{app}"
Name: "{group}\{#MyAppName} (LAN / IP Multiplayer)"; Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\{#MyAppExeName}"""; WorkingDir: "{app}"
Name: "{group}\Veri Dizinini Aç"; Filename: "{app}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\play_solo.ps1"""; WorkingDir: "{app}"; Tasks: desktopicon

[UninstallDelete]
Type: filesandordirs; Name: "{app}\games"
Type: filesandordirs; Name: "{app}\logs"
Type: files; Name: "{app}\springsettings.cfg"

[Code]
procedure EnsureTurkishLocaleConfig();
var
  CfgPath: String;
  Lines: TArrayOfString;
  I: Integer;
  FoundLang: Boolean;
  FoundEngUnits: Boolean;
  Trimmed: String;
  KeyName: String;
begin
  CfgPath := ExpandConstant('{app}\springsettings.cfg');
  FoundLang := False;
  FoundEngUnits := False;
  if FileExists(CfgPath) and LoadStringsFromFile(CfgPath, Lines) then
  begin
    for I := 0 to GetArrayLength(Lines) - 1 do
    begin
      Trimmed := Lowercase(Trim(Lines[I]));
      if Pos('=', Trimmed) > 0 then
      begin
        KeyName := Trim(Copy(Trimmed, 1, Pos('=', Trimmed) - 1));
        if KeyName = 'language' then
        begin
          Lines[I] := 'language = tr';
          FoundLang := True;
        end
        else if KeyName = 'language_english_unit_names' then
        begin
          Lines[I] := 'language_english_unit_names = 0';
          FoundEngUnits := True;
        end;
      end;
    end;
  end;
  if not FoundLang then
  begin
    SetArrayLength(Lines, GetArrayLength(Lines) + 1);
    Lines[GetArrayLength(Lines) - 1] := 'language = tr';
  end;
  if not FoundEngUnits then
  begin
    SetArrayLength(Lines, GetArrayLength(Lines) + 1);
    Lines[GetArrayLength(Lines) - 1] := 'language_english_unit_names = 0';
  end;
  SaveStringsToFile(CfgPath, Lines, False);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
  begin
    EnsureTurkishLocaleConfig();
  end;
end;
