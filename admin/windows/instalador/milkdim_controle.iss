; Instalador do MilkDim Controle (Windows). Gerado por gerar.ps1, que passa
; Versao, Origem (a pasta Release), VcRt e Saida.
#define AppNome "MilkDim Controle"

[Setup]
; Não mudar: é o que faz a versão nova instalar por cima da antiga.
AppId={{AACA0FD8-EAA0-4898-B2EF-A85CD61F2254}
AppName={#AppNome}
AppVersion={#Versao}
AppPublisher=MilkDim
DefaultDirName={localappdata}\Programs\MilkDim Controle
DefaultGroupName={#AppNome}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir={#Saida}
OutputBaseFilename=Instalar_MilkDim_Controle_{#Versao}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\milkdim_admin.exe
UninstallDisplayName={#AppNome}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Languages]
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "atalho"; Description: "Criar atalho na Área de Trabalho"; GroupDescription: "Atalhos:"

[Files]
Source: "{#Origem}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Runtime do Visual C++ junto do app, para PCs que não têm o pacote instalado.
Source: "{#VcRt}\*.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#AppNome}"; Filename: "{app}\milkdim_admin.exe"
Name: "{userdesktop}\{#AppNome}"; Filename: "{app}\milkdim_admin.exe"; Tasks: atalho

[Run]
Filename: "{app}\milkdim_admin.exe"; Description: "Abrir o {#AppNome}"; Flags: nowait postinstall skipifsilent
; Na atualização automática o programa se fecha e chama este instalador com
; /SILENT /REABRIR=1: no fim, abre de novo.
Filename: "{app}\milkdim_admin.exe"; Flags: nowait skipifnotsilent; Check: Reabrir

[Code]
function Reabrir: Boolean;
begin
  Result := ExpandConstant('{param:REABRIR|0}') = '1';
end;
