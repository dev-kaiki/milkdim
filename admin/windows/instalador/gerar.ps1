# Compila o Controle e gera o instalador (precisa do Flutter e do Inno Setup 6).
#   pwsh admin/windows/instalador/gerar.ps1 -Saida C:\pasta\dos\builds
param(
    [string]$Versao = (Get-Date -Format 'yyyy-MM-dd'),
    # Número da versão publicada. Sem ele, o programa não procura atualização.
    [int]$Build = 0,
    [Parameter(Mandatory)][string]$Saida,
    [string]$Definicoes
)
$ErrorActionPreference = 'Stop'
$admin = (Resolve-Path "$PSScriptRoot\..\..").Path
if (-not $Definicoes) { $Definicoes = Join-Path (Split-Path $admin) 'dart_defines.json' }
if (-not (Test-Path $Definicoes)) {
    throw "Falta $Definicoes (veja dart_defines.example.json)."
}
$iscc = "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 não encontrado.' }

Push-Location $admin
try {
    $extras = if ($Build) {
        "--build-name=$Versao", "--build-number=$Build",
        "--dart-define=APP_BUILD=$Build", "--dart-define=APP_VERSAO=$Versao"
    } else { @() }
    # Out-Host: a saída da compilação não pode virar resultado deste script.
    flutter build windows --release "--dart-define-from-file=$Definicoes" @extras | Out-Host
    if ($LASTEXITCODE) { throw 'A compilação falhou.' }
} finally { Pop-Location }

# O ISCC é 32 bits e enxerga SysWOW64 no lugar de System32: copia antes.
$vcrt = Join-Path $admin 'build\vcrt'
New-Item -ItemType Directory -Force $vcrt | Out-Null
foreach ($d in 'vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll') {
    Copy-Item "$env:SystemRoot\System32\$d" $vcrt -Force
}

& $iscc /Q "/DVersao=$Versao" "/DOrigem=$admin\build\windows\x64\runner\Release" `
    "/DVcRt=$vcrt" "/DSaida=$Saida" "$PSScriptRoot\milkdim_controle.iss"
if ($LASTEXITCODE) { throw 'O Inno Setup falhou.' }
Get-Item (Join-Path $Saida "Instalar_MilkDim_Controle_$Versao.exe")
