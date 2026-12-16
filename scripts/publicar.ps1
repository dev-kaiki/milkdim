#requires -Version 7
<#
Publica uma versão nova: compila, envia e avisa os programas já instalados.

  pwsh scripts/publicar.ps1 -App vendedor -Notas "- Corrige o total do pedido"
  pwsh scripts/publicar.ps1 -App ambos -Versao 1.2.0 -Obrigatoria -Notas "..."

-SoCompilar gera os arquivos para instalar à mão (a primeira vez em cada
aparelho) e não envia nada. Como funciona: docs/atualizacao-automatica.md.
#>
param(
    [Parameter(Mandatory)][ValidateSet('controle', 'vendedor', 'ambos')][string]$App,
    # Sem ela, soma 1 no último número da versão do pubspec.yaml.
    [ValidatePattern('^\d+\.\d+\.\d+$')][string]$Versao,
    # O que mudou, como a pessoa vai ler. Uma linha por item.
    [string]$Notas = '',
    # A pessoa não consegue deixar para depois.
    [switch]$Obrigatoria,
    [switch]$SoCompilar,
    [string]$Saida = (Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'milkdim-builds'),
    [string]$Definicoes = (Join-Path (Split-Path $PSScriptRoot) 'dart_defines.json'),
    [string]$ArquivoChave = (Join-Path (Split-Path $PSScriptRoot) '.env.publicar')
)
$ErrorActionPreference = 'Stop'
$raiz = Split-Path $PSScriptRoot
$bucket = 'atualizacoes'
$limite = 50MB # por arquivo, no plano grátis do Supabase

# O Android só aceita uma atualização assinada com a mesma chave do app que já
# está no celular. Esta é a impressão digital (pública) dessa chave.
$assinatura = '8dfa41d1a36709d32f67f0c12baa230a7e2771f649be2d934216e2efeff431e5'

if (-not (Test-Path $Definicoes)) {
    throw "Falta $Definicoes (veja dart_defines.example.json)."
}

# Caminhos completos: a compilação roda em outra pasta.
$Definicoes = (Resolve-Path $Definicoes).Path
$Saida = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Saida)

# --- Supabase ---------------------------------------------------------------
if (-not $SoCompilar) {
    if (-not $Notas.Trim()) { throw 'Escreva em -Notas o que mudou: a pessoa lê isso antes de atualizar.' }
    if (-not (Test-Path $ArquivoChave)) {
        throw "Falta $ArquivoChave com a linha SUPABASE_SECRET_KEY=... (veja docs/atualizacao-automatica.md)."
    }
    $linha = Get-Content $ArquivoChave | Where-Object { $_ -match '^\s*SUPABASE_SECRET_KEY\s*=' } | Select-Object -First 1
    $chave = if ($linha) { ($linha -split '=', 2)[1].Trim().Trim('"', "'") } else { '' }
    if ($chave -notmatch '^sb_secret_\S+$') {
        throw "A chave em $ArquivoChave tem que ser uma secret key, que começa com sb_secret_."
    }
    $url = (Get-Content $Definicoes -Raw | ConvertFrom-Json).SUPABASE_URL.TrimEnd('/')
}

function Invoke-Supabase([string]$Metodo, [string]$Caminho, [hashtable]$Mais = @{}, [hashtable]$Cabecalhos = @{}) {
    # Só "apikey": secret key em Authorization é recusada. E o nome padrão do
    # PowerShell parece um navegador, que o Supabase também recusa.
    $c = @{ apikey = $chave } + $Cabecalhos
    Invoke-RestMethod -Method $Metodo -Uri "$url$Caminho" -Headers $c -UserAgent 'publicar/1.0' @Mais
}

# --- Versão -----------------------------------------------------------------
function Read-Versao([string]$Pasta) {
    $t = Get-Content (Join-Path $raiz "$Pasta/pubspec.yaml") -Raw
    if ($t -notmatch '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)') { throw "Versão não encontrada em $Pasta/pubspec.yaml." }
    @{ Proxima = "$($Matches[1]).$($Matches[2]).$([int]$Matches[3] + 1)"; Build = [int]$Matches[4] }
}

function Save-Versao([string]$Pasta, [string]$Nome, [int]$Build) {
    $f = Join-Path $raiz "$Pasta/pubspec.yaml"
    $t = [IO.File]::ReadAllText($f)
    [IO.File]::WriteAllText($f, ($t -replace '(?m)^version:[^\r\n]*', "version: $Nome+$Build"))
}

# --- Compilação -------------------------------------------------------------
function Build-Apk([string]$Pasta, [string]$Nome, [int]$Build, [string]$Alvo, [string]$Abi, [string]$Destino) {
    $a = @('build', 'apk', '--release', "--dart-define-from-file=$Definicoes",
        "--build-name=$Nome", "--build-number=$Build",
        "--dart-define=APP_BUILD=$Build", "--dart-define=APP_VERSAO=$Nome")
    if ($Alvo) { $a += "--target-platform=$Alvo", '-P', "milkdim.abi=$Abi" }
    Push-Location (Join-Path $raiz $Pasta)
    try {
        flutter @a | Out-Host
        if ($LASTEXITCODE) { throw "A compilação de $Pasta falhou." }
        Copy-Item 'build/app/outputs/flutter-apk/app-release.apk' $Destino -Force
    } finally { Pop-Location }

    $sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA\Android\Sdk" }
    $apksigner = Get-ChildItem "$sdk\build-tools\*\apksigner.bat" | Sort-Object FullName | Select-Object -Last 1
    if (-not $apksigner) { throw 'apksigner não encontrado no SDK do Android.' }
    $certificado = & $apksigner.FullName verify --print-certs $Destino
    if ($LASTEXITCODE -or -not ($certificado -match "SHA-256 digest: $assinatura")) {
        throw "O APK foi assinado com outra chave: os celulares recusariam a atualização. Copie o debug.keystore original para $env:USERPROFILE\.android."
    }
}

function Build-App([string]$Nome, [string]$Versao, [int]$Build) {
    $pasta = if ($Nome -eq 'controle') { 'admin' } else { 'app' }
    $prefixo = if ($Nome -eq 'controle') { 'MilkDim_Controle' } else { 'MilkDim_Funcionario' }
    if ($Nome -eq 'controle') {
        & "$raiz/admin/windows/instalador/gerar.ps1" -Versao $Versao -Build $Build -Saida $Saida -Definicoes $Definicoes | Out-Null
        @{ Plataforma = 'windows'; Arquivo = Join-Path $Saida "Instalar_MilkDim_Controle_$Versao.exe" }
    }
    if ($SoCompilar) {
        # Um arquivo só, que serve em qualquer celular.
        $f = Join-Path $Saida "${prefixo}_$Versao.apk"
        Build-Apk $pasta $Versao $Build '' '' $f
        @{ Plataforma = 'android'; Arquivo = $f }
        return
    }
    foreach ($t in @(
            @{ P = 'android-arm64'; Alvo = 'android-arm64'; Abi = 'arm64-v8a' },
            @{ P = 'android-arm'; Alvo = 'android-arm'; Abi = 'armeabi-v7a' })) {
        $f = Join-Path $Saida "${prefixo}_${Versao}_$($t.P).apk"
        Build-Apk $pasta $Versao $Build $t.Alvo $t.Abi $f
        @{ Plataforma = $t.P; Arquivo = $f }
    }
}

# --- Envio ------------------------------------------------------------------
function Publish-App([string]$Nome, [string]$Versao, [int]$Build, $Arquivos) {
    foreach ($a in $Arquivos) {
        $i = Get-Item $a.Arquivo
        if ($i.Length -gt $limite) { throw "$($i.Name) passou de 50 MB e o Supabase não aceita." }
        $a.Tamanho = $i.Length
        $a.Sha = (Get-FileHash $i -Algorithm SHA256).Hash.ToLower()
        $a.Caminho = "$Nome/$Build/$($i.Name)"
    }
    foreach ($a in $Arquivos) {
        Write-Host "Enviando $($a.Caminho) ($([math]::Round($a.Tamanho / 1MB, 1)) MB)..."
        Invoke-Supabase POST "/storage/v1/object/$bucket/$($a.Caminho)" `
            @{ InFile = $a.Arquivo; ContentType = 'application/octet-stream'; TimeoutSec = 1800 } `
            @{ 'x-upsert' = 'true' } | Out-Null
    }
    # Só agora os programas passam a ver a versão: todos os arquivos já estão lá,
    # e as linhas entram juntas ou nenhuma entra.
    $linhas = @($Arquivos | ForEach-Object {
            [ordered]@{
                app = $Nome; plataforma = $_.Plataforma; build = $Build; versao = $Versao
                notas = $Notas.Trim(); obrigatoria = [bool]$Obrigatoria
                arquivo = $_.Caminho; tamanho = $_.Tamanho; sha256 = $_.Sha
            } })
    Invoke-Supabase POST '/rest/v1/app_versoes' @{
        Body        = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $linhas -Depth 3))
        ContentType = 'application/json; charset=utf-8'
    } @{ Prefer = 'return=minimal' } | Out-Null
}

# Guarda os arquivos das duas últimas versões. O histórico fica na tabela.
function Remove-Antigos([string]$Nome) {
    $v = @(Invoke-Supabase GET "/rest/v1/app_versoes?app=eq.$Nome&select=build,arquivo&order=build.desc" | ForEach-Object { $_ })
    $manter = @($v.build | Select-Object -Unique | Select-Object -First 2)
    $apagar = @($v | Where-Object { $_.build -notin $manter } | ForEach-Object arquivo)
    if (-not $apagar) { return }
    Invoke-Supabase DELETE "/storage/v1/object/$bucket" @{
        Body        = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json @{ prefixes = $apagar }))
        ContentType = 'application/json'
    } | Out-Null
}

# --- Principal --------------------------------------------------------------
New-Item -ItemType Directory -Force $Saida | Out-Null
$feito = foreach ($nome in $(if ($App -eq 'ambos') { 'controle', 'vendedor' } else { $App })) {
    $pasta = if ($nome -eq 'controle') { 'admin' } else { 'app' }
    $v = Read-Versao $pasta
    $versaoNova = if ($Versao) { $Versao } else { $v.Proxima }
    $build = $v.Build + 1
    if (-not $SoCompilar) {
        # Antes de compilar: já confere a chave e a internet.
        $ultimo = Invoke-Supabase GET "/rest/v1/app_versoes?app=eq.$nome&select=build&order=build.desc&limit=1"
        if ($ultimo -and $ultimo[0].build -ge $build) { $build = $ultimo[0].build + 1 }
    }
    Write-Host "== $nome $versaoNova (número $build)"
    $arquivos = @(Build-App $nome $versaoNova $build)
    if (-not $SoCompilar) { Publish-App $nome $versaoNova $build $arquivos }
    Save-Versao $pasta $versaoNova $build
    if (-not $SoCompilar) {
        try { Remove-Antigos $nome } catch { Write-Warning "A versão foi publicada, mas os arquivos antigos não foram apagados: $($_.Exception.Message)" }
    }
    foreach ($a in $arquivos) {
        [pscustomobject]@{
            App = $nome; Versao = $versaoNova; Plataforma = $a.Plataforma
            MB = [math]::Round((Get-Item $a.Arquivo).Length / 1MB, 1); Arquivo = $a.Arquivo
        }
    }
}
$feito | Format-Table -AutoSize -Wrap
Write-Host $(if ($SoCompilar) { 'Pronto para instalar à mão. Nada foi enviado.' } else { 'Publicado.' })
Write-Host 'Falta guardar o número novo no Git (pubspec.yaml).'
