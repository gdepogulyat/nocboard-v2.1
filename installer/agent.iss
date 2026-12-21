[Setup]
AppName=NocBoard Agent
AppVersion=2.0
DefaultDirName={commonpf32}\NocBoard Agent
DefaultGroupName=NocBoard Agent
OutputDir=..\dist
OutputBaseFilename=NocBoard-Agent-Setup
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
en.ConfigTitle=NocBoard Agent Setup
en.ConfigDesc=Specify the monitoring server address and agent port
en.ConfigSub=In a local network you can use the server IP or hostname. For internet access use the external IP or domain.
en.ServerLabel=IP address or hostname of NocBoard Server:
en.PortLabel=Agent port (default 9105):
en.Finished=NocBoard Agent is installed and running as a service.
en.SensorHint=The installer already added this folder to Windows Defender exclusions, opened the firewall port and installed the temperature / SMART sensors. To reinstall sensors manually, run setup_lhm.ps1 from the installation folder as Administrator.
ru.ConfigTitle=Настройка NocBoard Agent
ru.ConfigDesc=Укажите адрес сервера мониторинга и порт агента
ru.ConfigSub=В локальной сети можно указать IP или имя хоста сервера. Для работы через интернет — внешний IP или домен.
ru.ServerLabel=IP-адрес или имя хоста NocBoard Server:
ru.PortLabel=Порт агента (по умолчанию 9105):
ru.Finished=NocBoard Agent установлен и запущен как служба.
ru.SensorHint=Инсталлятор уже добавил папку в исключения Defender, открыл порт в брандмауэре и установил датчики температуры / SMART. Для ручной переустановки датчиков запустите setup_lhm.ps1 из папки установки от имени администратора.

[Files]
Source: "..\dist\nocboard-agent.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\setup_lhm.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\icon.ico"; DestDir: "{app}"; Flags: ignoreversion

[Run]
Filename: "powershell.exe"; Parameters: "-NoProfile -Command ""Add-MpPreference -ExclusionPath '{app}' -ErrorAction SilentlyContinue"""; Flags: runhidden
Filename: "powershell.exe"; Parameters: "-NoProfile -Command ""New-NetFirewallRule -DisplayName 'NocBoard Agent' -Direction Inbound -Protocol TCP -LocalPort {code:GetPort} -Action Allow -ErrorAction SilentlyContinue"""; Flags: runhidden
Filename: "{app}\nocboard-agent.exe"; Parameters: "install --server ""{code:GetSrvIP}"" --port {code:GetPort}"; Flags: runhidden waituntilterminated
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""{app}\setup_lhm.ps1"""; Flags: runhidden waituntilterminated

[UninstallRun]
Filename: "{app}\nocboard-agent.exe"; Parameters: "stop"; Flags: runhidden waituntilterminated; RunOnceId: "StopAgent"
Filename: "{app}\nocboard-agent.exe"; Parameters: "uninstall"; Flags: runhidden waituntilterminated; RunOnceId: "UninstAgent"

[Code]
var
  CfgPage: TInputQueryWizardPage;
  HintLabel: TNewStaticText;

function GetSrvIP(Param: String): String; begin Result := Trim(CfgPage.Values[0]); end;
function GetPort(Param: String): String; begin Result := Trim(CfgPage.Values[1]); end;

procedure InitializeWizard;
begin
  CfgPage := CreateInputQueryPage(wpSelectDir,
    CustomMessage('ConfigTitle'),
    CustomMessage('ConfigDesc'),
    CustomMessage('ConfigSub'));
  CfgPage.Add(CustomMessage('ServerLabel'), False);
  CfgPage.Add(CustomMessage('PortLabel'), False);
  CfgPage.Values[0] := '';
  CfgPage.Values[1] := '9105';
end;

procedure CurPageChanged(CurPageID: Integer);
var
  Y: Integer;
  L: Integer;
  W: Integer;
begin
  if CurPageID = wpFinished then
  begin
    WizardForm.FinishedLabel.Caption := CustomMessage('Finished');
    L := WizardForm.FinishedLabel.Left;
    W := WizardForm.FinishedLabel.Width;
    Y := WizardForm.FinishedLabel.Top + WizardForm.FinishedLabel.Height + ScaleY(70);
    if HintLabel = nil then
    begin
      HintLabel := TNewStaticText.Create(WizardForm);
      HintLabel.Parent := WizardForm.FinishedPage;
      HintLabel.Left := L;
      HintLabel.Top := Y;
      HintLabel.Width := W;
      HintLabel.WordWrap := True;
      HintLabel.Caption := CustomMessage('SensorHint');
    end;
  end;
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