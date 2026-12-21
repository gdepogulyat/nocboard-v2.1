[Setup]
AppName=NocBoard Server
AppVersion=2.0
DefaultDirName={commonpf32}\NocBoard Server
DefaultGroupName=NocBoard Server
OutputDir=..\dist
OutputBaseFilename=NocBoard-Server-Setup
SetupIconFile=..\icon.ico
UninstallDisplayIcon={app}\icon.ico
Compression=lzma2
SolidCompression=yes
PrivilegesRequired=admin
WizardStyle=modern
LanguageDetectionMethod=none
UsePreviousLanguage=no

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

[CustomMessages]
en.ConfigTitle=NocBoard Server Setup
en.ConfigDesc=Choose the web panel port and administrator password
en.PortLabel=Web panel port (default 9100):
en.PassLabel=Administrator password (default admin):
en.DesktopShortcut=Create desktop shortcut
en.Finished=NocBoard Server is installed and running as a service.
ru.ConfigTitle=Настройка NocBoard Server
ru.ConfigDesc=Укажите порт веб-панели и пароль администратора
ru.PortLabel=Порт веб-панели (по умолчанию 9100):
ru.PassLabel=Пароль администратора (по умолчанию admin):
ru.DesktopShortcut=Создать ярлык на рабочем столе
ru.Finished=NocBoard Server установлен и запущен как служба.

[Files]
Source: "..\dist\nocboard-server.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\icon.ico"; DestDir: "{app}"; Flags: ignoreversion

[Tasks]
Name: "desktopicon"; Description: "{cm:DesktopShortcut}"; GroupDescription: "{cm:AdditionalIcons}"

[Icons]
Name: "{group}\NocBoard Server"; Filename: "rundll32.exe"; Parameters: "url.dll,FileProtocolHandler http://localhost:{code:GetPort}"; IconFilename: "{app}\icon.ico"
Name: "{group}\{cm:UninstallProgram,NocBoard Server}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\NocBoard Server"; Filename: "rundll32.exe"; Parameters: "url.dll,FileProtocolHandler http://localhost:{code:GetPort}"; IconFilename: "{app}\icon.ico"; Tasks: desktopicon

[Run]
Filename: "{app}\nocboard-server.exe"; Parameters: "install --port {code:GetPort} --pass ""{code:GetPass}"" --lang {code:GetLang}"; Flags: runhidden waituntilterminated
Filename: "{app}\nocboard-server.exe"; Parameters: "start"; Flags: runhidden waituntilterminated

[UninstallRun]
Filename: "{app}\nocboard-server.exe"; Parameters: "stop"; Flags: runhidden waituntilterminated; RunOnceId: "StopSrv"
Filename: "{app}\nocboard-server.exe"; Parameters: "uninstall"; Flags: runhidden waituntilterminated; RunOnceId: "UninstSrv"

[Code]
var
  CfgPage: TInputQueryWizardPage;

function GetPort(Param: String): String; begin Result := Trim(CfgPage.Values[0]); end;
function GetPass(Param: String): String; begin Result := CfgPage.Values[1]; end;
function GetLang(Param: String): String;
begin
  if ActiveLanguage = 'ru' then Result := 'ru' else Result := 'en';
end;

procedure InitializeWizard;
begin
  CfgPage := CreateInputQueryPage(wpSelectDir,
    CustomMessage('ConfigTitle'),
    CustomMessage('ConfigDesc'),
    '');
  CfgPage.Add(CustomMessage('PortLabel'), False);
  CfgPage.Add(CustomMessage('PassLabel'), True);
  CfgPage.Values[0] := '9100';
  CfgPage.Values[1] := 'admin';
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpFinished then
    WizardForm.FinishedLabel.Caption := CustomMessage('Finished');
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  ResultCode: Integer;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    Exec('cmd.exe', '/c ping 127.0.0.1 -n 3 > nul', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
    DelTree(ExpandConstant('{app}'), True, True, False);
  end;
end;