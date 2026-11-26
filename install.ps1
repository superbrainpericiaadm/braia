# Braia de testes (Super Brain) - instalador de uma linha para Windows (x64 e ARM64).
#
#   Modo local  (PowerShell comum, SEM administrador; a Braia roda em primeiro plano nesta janela):
#     irm https://raw.githubusercontent.com/<organizacao>/<repositorio>/main/install.ps1 | iex
#
#   Modo vps    (PowerShell aberto COMO ADMINISTRADOR na maquina remota; a Braia vira Windows Service):
#     & ([scriptblock]::Create((irm https://raw.githubusercontent.com/<organizacao>/<repositorio>/main/install.ps1))) -Modo vps
#
# O que faz: detecta a arquitetura, baixa o braia.exe da release (HTTPS), confere o SHA-256, prova que
# o executavel roda nesta maquina, instala e inicia no modo pedido. Se algo falhar (download,
# integridade, artefato incompativel ou partida), a instalacao anterior continua valendo. Nenhuma
# credencial vai para a linha de comando ou para a tela.
#
# Parametros: -Modo local|vps  -Versao X.Y.Z  -Porta N  -NaoIniciar  -Enxuto  -Sha256 HEX
#             -ExigirAtestado  -SemPath  -Repositorio org/repo  -Desinstalar [-ApagarDados]  -Ajuda
# Ambiente:   BRAIA_MODO, BRAIA_VERSAO, BRAIA_PORTA, BRAIA_SEM_PATH=1, BRAIA_REPOSITORIO, GH_TOKEN ou BRAIA_GITHUB_TOKEN
#             (repositorio privado; so leitura), BRAIA_URL_BASE (espelho HTTPS), BRAIA_API_BASE.
# Saida ($LASTEXITCODE): 0 ok | 2 uso | 10 precisa de administrador | 11 requisito | 30 download
#             31 integridade | 32 artefato incompativel | 33 outra instalacao em andamento | demais: do braia.
[CmdletBinding()]
param(
  [string]$Modo,
  [string]$Versao,
  [int]$Porta = 0,
  [string]$Repositorio,
  [string]$Sha256,
  [switch]$NaoIniciar,
  [switch]$Enxuto,
  [switch]$ExigirAtestado,
  [switch]$SemPath,
  [switch]$Desinstalar,
  [switch]$ApagarDados,
  [switch]$Ajuda
)

# --- BEGIN GERADO por build/sincronizar-versao.py a partir do versao.json (nao editar a mao)
$BraiaVersaoPadrao = '0.3.1'
$BraiaRepositorioPadrao = 'superbrainpericiaadm/braia-testes'
$BraiaMarca = 'braia-testes'
$BraiaComando = 'braia'
# --- END GERADO

$BraiaOpcoes = @{
  Modo = $Modo; Versao = $Versao; Porta = $Porta; Repositorio = $Repositorio; Sha256 = $Sha256
  NaoIniciar = [bool]$NaoIniciar; Enxuto = [bool]$Enxuto; ExigirAtestado = [bool]$ExigirAtestado; SemPath = ([bool]$SemPath -or $env:BRAIA_SEM_PATH -eq '1')
  Desinstalar = [bool]$Desinstalar; ApagarDados = [bool]$ApagarDados; Ajuda = [bool]$Ajuda
  VersaoPadrao = $BraiaVersaoPadrao; RepositorioPadrao = $BraiaRepositorioPadrao; Marca = $BraiaMarca; Comando = $BraiaComando
}

# Tudo roda dentro deste bloco: nada fica definido na sessao de quem colou o comando, e nao ha
# `exit` (que fecharia a janela do PowerShell quando o instalador e colado com `irm | iex`).
& {
  param([hashtable]$Op)
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'
  $S = @{ Uso = 2; Privilegio = 10; Requisito = 11; Download = 30; Integridade = 31; Incompativel = 32; Ocupado = 33 }
  $E = @{ Etapa = 'antes'; TinhaAnterior = $false; VersaoAnterior = ''; Tmp = $null; Trava = $null; Origem = ''; Token = ''; Release = $null; MotivoExec = ''; Credenciais = @{} }
  $Marca = $Op.Marca; $Comando = $Op.Comando

  function Diz([string]$Texto = '') { Write-Host $Texto }
  function Aviso([string]$Texto) { Write-Host "aviso: $Texto" -ForegroundColor Yellow }
  function Falhar([int]$Codigo, [string]$Mensagem) { throw [pscustomobject]@{ BraiaCodigo = $Codigo; Mensagem = $Mensagem } }
  function Limpar {
    foreach ($p in @($E.Tmp, $E.Trava)) { if ($p -and (Test-Path -LiteralPath $p)) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue } }
    $E.Tmp = $null; $E.Trava = $null
  }
  function Rodar-Nativo([string]$Programa, [string[]]$Argumentos) {
    # No Windows PowerShell 5.1, a saida de erro de um programa vira erro fatal quando redirecionada
    # com $ErrorActionPreference = 'Stop'. Aqui ela e so texto.
    $anterior = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
      $linhas = @(& $Programa @Argumentos 2>&1 | ForEach-Object { "$_" })
      return @{ Codigo = $LASTEXITCODE; Saida = ($linhas -join "`n") }
    } finally { $ErrorActionPreference = $anterior }
  }
  function Ler-Json-Do-Braia([string]$Programa, [string[]]$Argumentos) {      # $null quando nao responde JSON
    try {
      $r = Rodar-Nativo $Programa $Argumentos
      $linha = @($r.Saida -split "`n" | Where-Object { $_.TrimStart().StartsWith('{') }) | Select-Object -Last 1
      if ($linha) { return ($linha | ConvertFrom-Json) }
    } catch { $E.MotivoExec = $_.Exception.Message }
    return $null
  }
  function Mostrar-Ajuda {
    Diz 'Braia de testes (Super Brain) - instalador para Windows'
    Diz ''
    Diz '  Modo local (PowerShell comum; a Braia roda em primeiro plano nesta janela):'
    Diz '    irm <endereco do install.ps1> | iex'
    Diz '  Modo vps (PowerShell como Administrador; a Braia vira Windows Service):'
    Diz '    & ([scriptblock]::Create((irm <endereco do install.ps1>))) -Modo vps'
    Diz ''
    Diz '  -Modo local|vps   -Versao X.Y.Z   -Porta N   -NaoIniciar   -Enxuto   -Sha256 HEX'
    Diz '  -ExigirAtestado   -SemPath   -Repositorio org/repo   -Desinstalar [-ApagarDados]'
    Diz '  Ambiente: BRAIA_MODO, BRAIA_VERSAO, BRAIA_PORTA, BRAIA_SEM_PATH=1, BRAIA_REPOSITORIO, GH_TOKEN ou BRAIA_GITHUB_TOKEN,'
    Diz '            BRAIA_URL_BASE (espelho HTTPS), BRAIA_API_BASE.'
    Diz '  Saida: 0 ok | 2 uso | 10 precisa de administrador | 11 requisito | 30 download | 31 integridade'
    Diz '         32 artefato incompativel | 33 outra instalacao em andamento | demais: codigo do braia.'
  }

  # ---------------------------------------------------------------------------- download (so HTTPS)
  function Baixar-Https([string]$Url, [string]$Destino, [hashtable]$Cabecalhos = @{}) {
    if ($Url -notmatch '^https://') { throw "endereco recusado (so HTTPS): $Url" }
    $ultimo = $null
    foreach ($tentativa in 1..3) {
      try {
        $r = Invoke-WebRequest -Uri $Url -OutFile $Destino -UseBasicParsing -Headers $Cabecalhos -MaximumRedirection 5 -TimeoutSec 1800 -PassThru
        $final = $null
        if ($r -and $r.BaseResponse) {
          if ($r.BaseResponse.PSObject.Properties['ResponseUri']) { $final = $r.BaseResponse.ResponseUri }
          elseif ($r.BaseResponse.PSObject.Properties['RequestMessage'] -and $r.BaseResponse.RequestMessage) { $final = $r.BaseResponse.RequestMessage.RequestUri }
        }
        if ($final -and $final.Scheme -ne 'https') {
          Remove-Item -LiteralPath $Destino -Force -ErrorAction SilentlyContinue
          throw 'o download foi redirecionado para fora do HTTPS e foi descartado'
        }
        return
      } catch {
        $ultimo = $_
        $status = 0
        if ($_.Exception.PSObject.Properties['Response'] -and $_.Exception.Response) { try { $status = [int]$_.Exception.Response.StatusCode } catch { $status = 0 } }
        if ($status -ge 400 -and $status -lt 500) { break }      # 404, 401, 403: repetir nao resolve
        if ($tentativa -lt 3) { Start-Sleep -Seconds 2 }
      }
    }
    throw $ultimo
  }

  function Cabecalhos-Api([string]$Aceita) {
    return @{ Authorization = "Bearer $($E.Token)"; Accept = $Aceita; 'X-GitHub-Api-Version' = '2022-11-28' }
  }

  function Baixar([string]$Nome) {      # baixa <Nome> da release para a pasta temporaria; lanca erro com o motivo
    $destino = Join-Path $E.Tmp $Nome
    if ($UrlBase) {
      $E.Origem = "$UrlBase/v$Versao/$Nome"
      Baixar-Https $E.Origem $destino
      return
    }
    if ($E.Token) {
      $E.Origem = "$Api/repos/$Repo/releases (v$Versao, $Nome; acesso com a credencial do ambiente)"
      if (-not $E.Release) {
        try { $E.Release = Invoke-RestMethod -Uri "$Api/repos/$Repo/releases/tags/v$Versao" -Headers (Cabecalhos-Api 'application/vnd.github+json') -UseBasicParsing }
        catch {
          $lista = Invoke-RestMethod -Uri "$Api/repos/$Repo/releases?per_page=100" -Headers (Cabecalhos-Api 'application/vnd.github+json') -UseBasicParsing
          $E.Release = @($lista) | Where-Object { $_.tag_name -eq "v$Versao" } | Select-Object -First 1
        }
      }
      $ativo = $null
      if ($E.Release) { $ativo = @($E.Release.assets) | Where-Object { $_.name -eq $Nome } | Select-Object -First 1 }
      if (-not $ativo) { throw "a release v$Versao nao tem o arquivo $Nome (ou a credencial nao enxerga essa release)" }
      Baixar-Https ([string]$ativo.url) $destino (Cabecalhos-Api 'application/octet-stream')
      return
    }
    $E.Origem = "https://github.com/$Repo/releases/download/v$Versao/$Nome"
    try { Baixar-Https $E.Origem $destino; return }
    catch {
      $erroPublico = $_
      # Sem acesso publico (rascunho ou repositorio privado): tenta o GitHub CLI ja autenticado desta pessoa.
      $gh = Get-Command gh.exe -ErrorAction SilentlyContinue
      if ($gh -and (Rodar-Nativo $gh.Source @('auth', 'status')).Codigo -eq 0) {
        $E.Origem = "gh release download v$Versao --repo $Repo ($Nome)"
        $r = Rodar-Nativo $gh.Source @('release', 'download', "v$Versao", '--repo', $Repo, '--pattern', $Nome, '--dir', $E.Tmp, '--clobber')
        if ($r.Codigo -eq 0) { return }
        throw "gh: $($r.Saida)"
      }
      throw $erroPublico
    }
  }

  function Falha-De-Download([string]$Nome, $Erro) {
    $motivo = if ($Erro.Exception) { $Erro.Exception.Message } else { [string]$Erro }
    Falhar $S.Download ("nao foi possivel baixar $Nome (versao $Versao).`n  origem: $($E.Origem)`n  motivo: $motivo`n" +
      "  Confira: (1) a versao $Versao existe em https://github.com/$Repo/releases ; (2) a release esta publicada`n" +
      "  (rascunho so abre para quem tem acesso ao repositorio); (3) repositorio privado: defina `$env:GH_TOKEN com uma`n" +
      "  credencial de leitura, ou rode 'gh auth login'; (4) ha internet e HTTPS liberado nesta maquina.")
  }

  # ---------------------------------------------------------------------------- PATH
  function Chave-Do-Path([bool]$Maquina, [bool]$Escrita) {
    if ($Maquina) { return [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager\Environment', $Escrita) }
    return [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $Escrita)
  }
  function Ajustar-Path([string]$Pasta, [bool]$Maquina, [bool]$Remover) {
    # Le e grava sem expandir variaveis (%USERPROFILE% etc.) e mantendo o tipo do valor. A pasta entra
    # no FIM do PATH: nunca passa na frente de um comando que a pessoa ja tenha.
    $k = Chave-Do-Path $Maquina $true
    if (-not $k) { return $false }
    try {
      $atual = [string]$k.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
      $tipo = [Microsoft.Win32.RegistryValueKind]::ExpandString
      if ($k.GetValueNames() -contains 'Path') { $tipo = $k.GetValueKind('Path') }
      $alvo = $Pasta.TrimEnd('\').ToLowerInvariant()
      $partes = @($atual -split ';')
      $presente = @($partes | Where-Object { $_.Trim().TrimEnd('\').ToLowerInvariant() -eq $alvo }).Count -gt 0
      # So a nossa pasta entra ou sai; o restante do valor fica exatamente como estava.
      if ($Remover) {
        if (-not $presente) { return $false }
        $novo = @($partes | Where-Object { $_.Trim().TrimEnd('\').ToLowerInvariant() -ne $alvo }) -join ';'
      } else {
        if ($presente) { return $false }
        if (-not $atual) { $novo = $Pasta } elseif ($atual.EndsWith(';')) { $novo = $atual + $Pasta + ';' } else { $novo = $atual + ';' + $Pasta }
      }
      $k.SetValue('Path', $novo, $tipo)
    } finally { $k.Close() }
    # Avisa os programas abertos (Explorer, novos terminais) de que o ambiente mudou.
    try { [Environment]::SetEnvironmentVariable('BRAIA_TESTES_AMBIENTE', $null, $(if ($Maquina) { 'Machine' } else { 'User' })) } catch { }
    return $true
  }

  try {
    if ($Op.Ajuda) { Mostrar-Ajuda; $global:LASTEXITCODE = 0; return }

    # ---- opcoes (parametro > variavel de ambiente > padrao)
    $Modo = if ($Op.Modo) { $Op.Modo } elseif ($env:BRAIA_MODO) { $env:BRAIA_MODO } else { 'local' }
    $Versao = if ($Op.Versao) { $Op.Versao } elseif ($env:BRAIA_VERSAO) { $env:BRAIA_VERSAO } else { $Op.VersaoPadrao }
    $Repo = if ($Op.Repositorio) { $Op.Repositorio } elseif ($env:BRAIA_REPOSITORIO) { $env:BRAIA_REPOSITORIO } else { $Op.RepositorioPadrao }
    $Porta = if ($Op.Porta) { [int]$Op.Porta } elseif ($env:BRAIA_PORTA) { [int]$env:BRAIA_PORTA } else { 0 }
    $Api = if ($env:BRAIA_API_BASE) { $env:BRAIA_API_BASE.TrimEnd('/') } else { 'https://api.github.com' }
    $UrlBase = if ($env:BRAIA_URL_BASE) { $env:BRAIA_URL_BASE.TrimEnd('/') } else { '' }
    $ShaFixado = if ($Op.Sha256) { $Op.Sha256.ToLowerInvariant() } else { '' }
    foreach ($nomeVar in 'BRAIA_GITHUB_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN') {
      $valor = [Environment]::GetEnvironmentVariable($nomeVar)
      if ($valor -and -not $E.Token) { $E.Token = $valor }
    }
    $Versao = $Versao -replace '^v', ''
    $Modo = $Modo.ToLowerInvariant()
    if ($Modo -notin 'local', 'vps') { Falhar $S.Uso "modo invalido: '$Modo' (use: -Modo local  ou  -Modo vps)" }
    if ($Versao -notmatch '^\d+\.\d+\.\d+([-+][0-9A-Za-z.]+)?$') { Falhar $S.Uso "versao invalida: '$Versao' (exemplo: -Versao 0.3.0)" }
    if ($Repo -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') { Falhar $S.Uso "repositorio invalido: '$Repo' (formato: organizacao/repositorio)" }
    if ($Porta -and ($Porta -lt 1024 -or $Porta -gt 65535)) { Falhar $S.Uso "porta invalida: $Porta (use um numero de 1024 a 65535)" }
    if ($ShaFixado -and $ShaFixado -notmatch '^[0-9a-f]{64}$') { Falhar $S.Uso '-Sha256 espera 64 digitos hexadecimais' }
    foreach ($u in $UrlBase, $Api) { if ($u -and $u -notmatch '^https://') { Falhar $S.Uso "endereco recusado (so HTTPS): $u" } }
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

    # ---- sistema e arquitetura
    if ($env:OS -ne 'Windows_NT') { Falhar $S.Incompativel 'este instalador e para Windows. No Linux e no macOS use o install.sh (veja docs/INSTALACAO.md).' }
    # Vale a arquitetura da MAQUINA, nao a do processo: num Windows ARM64, um PowerShell de x64
    # (emulado) ve PROCESSOR_ARCHITECTURE=AMD64 no proprio ambiente e escolheria o executavel errado.
    # O registro do sistema guarda o valor real; o identificador do processador confirma.
    $arqSo = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $identificador = [string]$env:PROCESSOR_IDENTIFIER
    try {
      $doSistema = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager\Environment')
      if ($doSistema) {
        $valor = [string]$doSistema.GetValue('PROCESSOR_ARCHITECTURE', '')
        if ($valor) { $arqSo = $valor }
        $identificador += ' ' + [string]$doSistema.GetValue('PROCESSOR_IDENTIFIER', '')
        $doSistema.Close()
      }
    } catch { }
    if ($arqSo -eq 'AMD64' -and $identificador -match '(^|\s)ARMv\d') { $arqSo = 'ARM64' }
    switch ($arqSo) {
      'AMD64' { $Arq = 'x64' }
      'ARM64' { $Arq = 'arm64' }
      default { Falhar $S.Incompativel "arquitetura sem executavel da Braia: $arqSo. Disponiveis: x64 (Intel/AMD de 64 bits) e arm64." }
    }
    $EAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($Modo -eq 'local') {
      $Prog = if ($env:BRAIA_BASE) { $env:BRAIA_BASE } else { Join-Path $env:LOCALAPPDATA $Marca }
    } else {
      $arquivosDeProgramas = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
      $Prog = Join-Path $arquivosDeProgramas $Marca
    }
    $BinDir = Join-Path $Prog 'bin'
    $Exe = Join-Path $BinDir "$Comando.exe"
    $ExeMarca = Join-Path $BinDir "$Marca.exe"
    $Guardado = Join-Path $BinDir 'anterior'
    $Arquivo = "braia-$Versao-windows-$Arq.exe"

    # ---- desinstalar
    if ($Op.Desinstalar) {
      if ($Modo -eq 'vps' -and -not $EAdmin) { Falhar $S.Privilegio 'remover o servico do sistema precisa de elevacao: abra o PowerShell como Administrador e repita.' }
      if (-not (Test-Path -LiteralPath $Exe)) {
        [void](Ajustar-Path $BinDir ($Modo -eq 'vps') $true)
        Diz "A Braia nao esta instalada neste modo ($Modo) nesta maquina; nada a remover."
        $global:LASTEXITCODE = 0; return
      }
      $argumentos = @('--confirmo'); if ($Op.ApagarDados) { $argumentos += '--apagar-dados' }
      $ErrorActionPreference = 'Continue'
      if ($Modo -eq 'vps') { & $Exe servico desinstalar @argumentos } else { & $Exe desinstalar @argumentos }
      $rc = $LASTEXITCODE
      $ErrorActionPreference = 'Stop'
      [void](Ajustar-Path $BinDir ($Modo -eq 'vps') $true)
      $global:LASTEXITCODE = $rc; return
    }

    Diz 'Braia de testes - instalador (Super Brain)'
    Diz "  sistema ................. windows $Arq"
    if ($Modo -eq 'local') { Diz '  modo .................... local (primeiro plano nesta janela; sem inicio automatico)' }
    else { Diz '  modo .................... vps (Windows Service; inicia com a maquina e reinicia em caso de falha)' }
    Diz "  versao .................. $Versao (release v$Versao de $Repo)"
    if (Test-Path -LiteralPath $Exe) {
      $E.TinhaAnterior = $true
      $existente = Ler-Json-Do-Braia $Exe @('versao', '--json')
      $E.VersaoAnterior = if ($existente -and $existente.versao) { "versao $($existente.versao)" } else { 'versao desconhecida' }
      Diz "  instalacao existente .... $($E.VersaoAnterior) (configuracao e dados serao preservados)"
    }
    if ($Modo -eq 'vps' -and -not $EAdmin) {
      Falhar $S.Privilegio ("o modo vps registra um Windows Service e precisa de elevacao.`n" +
        "  Abra o PowerShell como Administrador (botao direito > Executar como administrador) e repita o comando.")
    }

    # ---- uma instalacao por vez nesta pasta
    New-Item -ItemType Directory -Force -Path $BinDir | Out-Null
    $trava = Join-Path $Prog '.instalando'
    if (Test-Path -LiteralPath $trava) {
      $outro = 0
      try { $outro = [int](Get-Content -LiteralPath (Join-Path $trava 'pid') -ErrorAction Stop | Select-Object -First 1) } catch { $outro = 0 }
      if ($outro -and (Get-Process -Id $outro -ErrorAction SilentlyContinue)) {
        Falhar $S.Ocupado "ja ha outra instalacao da Braia em andamento nesta maquina (PID $outro). Aguarde ela terminar."
      }
      Remove-Item -LiteralPath $trava -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path $trava | Out-Null
    $E.Trava = $trava
    Set-Content -LiteralPath (Join-Path $trava 'pid') -Value $PID -Encoding ascii
    $E.Tmp = Join-Path $Prog ('.baixando.' + [IO.Path]::GetRandomFileName().Replace('.', ''))
    New-Item -ItemType Directory -Path $E.Tmp | Out-Null

    # ---- 1) soma de verificacao publicada na release; 2) executavel; 3) conferencia
    try { Baixar 'SHA256SUMS.txt' } catch { if ($_.TargetObject -and $_.TargetObject.PSObject.Properties['BraiaCodigo']) { throw }; Falha-De-Download 'SHA256SUMS.txt' $_ }
    $esperado = ''; $disponiveis = @()
    foreach ($linha in Get-Content -LiteralPath (Join-Path $E.Tmp 'SHA256SUMS.txt')) {
      $partes = @($linha.Trim() -split '\s+', 2)
      if ($partes.Count -lt 2) { continue }
      $nome = $partes[1].TrimStart('*')
      if ($nome -like 'braia-*') { $disponiveis += $nome }
      if ($nome -eq $Arquivo) { $esperado = $partes[0].ToLowerInvariant() }
    }
    if (-not $esperado) {
      Falhar $S.Incompativel ("a release v$Versao nao tem executavel para windows-$Arq ($Arquivo).`n  Executaveis desta release: " + $(if ($disponiveis) { $disponiveis -join ' ' } else { 'nenhum' }))
    }
    if ($esperado -notmatch '^[0-9a-f]{64}$') { Falhar $S.Integridade "o arquivo SHA256SUMS.txt da release esta malformado para $Arquivo." }
    Diz "  baixando ................ $Arquivo"
    try { Baixar $Arquivo } catch { if ($_.TargetObject -and $_.TargetObject.PSObject.Properties['BraiaCodigo']) { throw }; Falha-De-Download $Arquivo $_ }
    $novo = Join-Path $E.Tmp $Arquivo
    $obtido = (Get-FileHash -LiteralPath $novo -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($obtido -ne $esperado) {
      Falhar $S.Integridade ("o executavel baixado NAO confere com o SHA-256 publicado na release (arquivo corrompido ou adulterado).`n" +
        "  esperado: $esperado`n  obtido:   $obtido`n  O arquivo baixado foi descartado.")
    }
    if ($ShaFixado -and $obtido -ne $ShaFixado) {
      Falhar $S.Integridade ("o executavel baixado NAO confere com o SHA-256 informado em -Sha256.`n" +
        "  informado: $ShaFixado`n  obtido:    $obtido`n  O arquivo baixado foi descartado.")
    }
    Diz "  integridade ............. SHA-256 confere ($($obtido.Substring(0, 16))...)"
    if ($Op.ExigirAtestado) {
      $gh = Get-Command gh.exe -ErrorAction SilentlyContinue
      if (-not $gh) { Falhar $S.Integridade '-ExigirAtestado precisa do GitHub CLI (gh) instalado e autenticado.' }
      $r = Rodar-Nativo $gh.Source @('attestation', 'verify', $novo, '--repo', $Repo)
      if ($r.Codigo -ne 0) { Falhar $S.Integridade "o atestado de procedencia do GitHub nao confirmou este executavel: $(@($r.Saida -split "`n")[-1])" }
      Diz "  procedencia ............. atestado do GitHub confere (compilado pelo fluxo de $Repo)"
    }

    # A credencial de download serve so a este instalador. Daqui em diante o `braia` (e, por ele, o
    # motor) nao a recebe pelo ambiente; ela volta ao ambiente desta janela quando o instalador termina.
    foreach ($nomeVar in 'BRAIA_GITHUB_TOKEN', 'GH_TOKEN', 'GITHUB_TOKEN') {
      $valor = [Environment]::GetEnvironmentVariable($nomeVar)
      if ($null -ne $valor) { $E.Credenciais[$nomeVar] = $valor; [Environment]::SetEnvironmentVariable($nomeVar, $null) }
    }

    # ---- prova de que o artefato serve para ESTA maquina, antes de tocar na instalacao
    $info = Ler-Json-Do-Braia $novo @('versao', '--json')
    if (-not $info -or $info.versao -ne $Versao -or $info.sistema -ne 'windows' -or $info.arquitetura -ne $Arq) {
      $resposta = if ($info) { $info | ConvertTo-Json -Compress } else { "nenhuma. $($E.MotivoExec)" }
      Falhar $S.Incompativel "o executavel baixado nao roda nesta maquina ou nao e o esperado (windows-$Arq, versao $Versao).`n  resposta: $resposta"
    }
    Diz "  executavel .............. roda nesta maquina e se identifica como $Versao (windows-$Arq)"

    # A Braia local em execucao continua com o executavel antigo ate ser encerrada; nao abrimos uma segunda.
    $jaRodando = $false
    if ($Modo -eq 'local' -and $E.TinhaAnterior) {
      $estadoAtual = Ler-Json-Do-Braia $Exe @('estado', '--json')
      $jaRodando = [bool]($estadoAtual -and $estadoAtual.emExecucao)
    }

    # ---- troca: um .exe em uso pode ser renomeado, nao sobrescrito; o anterior fica guardado
    $igual = $false
    if ($E.TinhaAnterior) { $igual = ((Get-FileHash -LiteralPath $Exe -Algorithm SHA256).Hash.ToLowerInvariant() -eq $obtido) }
    if ($igual) {
      Diz "  instalado ............... $Exe (ja era este mesmo executavel)"
    } else {
      if ($E.TinhaAnterior) {
        New-Item -ItemType Directory -Force -Path $Guardado | Out-Null
        foreach ($velho in Get-ChildItem -LiteralPath $Guardado -File -ErrorAction SilentlyContinue) {
          try { Remove-Item -LiteralPath $velho.FullName -Force -ErrorAction Stop }
          catch { if ($velho.Extension -ne '.velho') { try { Rename-Item -LiteralPath $velho.FullName -NewName ($velho.Name + '.' + [IO.Path]::GetRandomFileName().Replace('.', '') + '.velho') -ErrorAction Stop } catch { } } }
        }
        Move-Item -LiteralPath $Exe -Destination (Join-Path $Guardado "$Comando.exe") -Force
      }
      Move-Item -LiteralPath $novo -Destination $Exe -Force
      $E.Etapa = 'trocada'
      Diz ("  instalado ............... $Exe" + $(if ($E.TinhaAnterior) { " (versao anterior guardada em $Guardado)" } else { '' }))
    }
    function Publicar-Nome-Da-Marca {
      if (Test-Path -LiteralPath $ExeMarca) {
        if ((Get-FileHash -LiteralPath $ExeMarca -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $Exe -Algorithm SHA256).Hash) { return }
        try { Remove-Item -LiteralPath $ExeMarca -Force -ErrorAction Stop }
        catch { New-Item -ItemType Directory -Force -Path $Guardado | Out-Null; Move-Item -LiteralPath $ExeMarca -Destination (Join-Path $Guardado ("$Marca." + [IO.Path]::GetRandomFileName().Replace('.', '') + '.velho')) -Force }
      }
      Copy-Item -LiteralPath $Exe -Destination $ExeMarca -Force
    }
    Publicar-Nome-Da-Marca
    function Restaurar-Anterior {
      $guardadoExe = Join-Path $Guardado "$Comando.exe"
      if ($E.Etapa -ne 'trocada' -or -not (Test-Path -LiteralPath $guardadoExe)) { return $false }
      $descartado = Join-Path $Guardado ("$Comando." + [IO.Path]::GetRandomFileName().Replace('.', '') + '.velho')
      Move-Item -LiteralPath $Exe -Destination $descartado -Force
      Move-Item -LiteralPath $guardadoExe -Destination $Exe -Force
      Publicar-Nome-Da-Marca
      $E.Etapa = 'restaurada'
      return $true
    }

    # ---- comando no PATH (no fim: nunca toma o lugar de um `braia` que ja exista)
    $outroBraia = Get-Command $Comando -ErrorAction SilentlyContinue | Where-Object { $_.Source -ne $Exe } | Select-Object -First 1
    $noPath = $false
    if (-not $Op.SemPath) {
      $mudou = Ajustar-Path $BinDir ($Modo -eq 'vps') $false
      if (@($env:Path -split ';' | ForEach-Object { $_.TrimEnd('\').ToLowerInvariant() }) -notcontains $BinDir.TrimEnd('\').ToLowerInvariant()) { $env:Path = $env:Path.TrimEnd(';') + ';' + $BinDir }
      $noPath = $true
      if ($mudou) { Diz "  PATH .................... $BinDir acrescentado ao PATH $(if ($Modo -eq 'vps') { 'do sistema' } else { 'do usuario' }) (vale nesta janela e nos proximos terminais)" }
    }
    if ($outroBraia) {
      Aviso "ja existe outro '$Comando' nesta maquina ($($outroBraia.Source)); ele foi mantido. O comando desta instalacao e: $Marca"
      $Chamar = $Marca; $ExeChamado = $ExeMarca
      Diz "  comando ................. $Marca"
    } else {
      $Chamar = $Comando; $ExeChamado = $Exe
      Diz "  comando ................. $Comando   (tambem: $Marca)"
    }
    if (-not $noPath) { $Chamar = "& '$ExeChamado'" }
    Limpar

    # ---- modo vps: Windows Service
    if ($Modo -eq 'vps') {
      if ($Op.NaoIniciar) {
        Diz ''; Diz "Braia de testes $Versao instalada | modo vps | servico NAO registrado (pedido: -NaoIniciar)"
        Diz "Para registrar e iniciar o servico (PowerShell como Administrador):  $Chamar servico instalar"
        $global:LASTEXITCODE = 0; return
      }
      $argumentos = @('servico', 'instalar')
      if ($Porta) { $argumentos += @('--porta', "$Porta") }
      if ($Op.Enxuto) { $argumentos += '--enxuto' }
      Diz ''
      $ErrorActionPreference = 'Continue'       # a saida do braia vai direto para a janela
      & $ExeChamado @argumentos
      $rc = $LASTEXITCODE
      $ErrorActionPreference = 'Stop'
      if ($rc -ne 0) {
        if ($E.TinhaAnterior -and (Restaurar-Anterior)) {
          if ((Rodar-Nativo $Exe @('servico', 'iniciar')).Codigo -ne 0) { Aviso "a versao anterior foi restaurada, mas o servico nao voltou a iniciar; veja: $Chamar servico registros" }
        }
        Falhar $rc "Braia de testes $Versao | modo vps | iniciou com sucesso: NAO (codigo $rc; detalhes acima)."
      }
      $global:LASTEXITCODE = 0; return
    }

    # ---- aplicativo de mesa (modo local, Windows x64): baixa da release app-*, confere o SHA-256,
    # instala sem administrador e, depois que o servidor responder, aponta o aplicativo para esta
    # maquina e o abre. Pular: BRAIA_SEM_APP=1. Falha aqui nunca derruba a instalacao do servidor.
    $AppTag = 'app-0.2.1'; $AppArquivo = 'Braia-Testes-0.2.1-windows-x64-instalador.exe'
    $AppSha = '7e5f8f27fb862c02f48e7d0322266cc1c29af0a8e12d77eb2013bca5253eec10'
    $AppExe = ''
    if ($Modo -eq 'local' -and $Arq -eq 'x64' -and $env:BRAIA_SEM_APP -ne '1' -and -not $env:BRAIA_BASE) {
      try {
        $AppExe = Join-Path $env:LOCALAPPDATA 'Programs\BraiaTestes\Braia.exe'
        if (Test-Path -LiteralPath $AppExe) {
          Diz '  aplicativo de mesa ...... ja instalado (mantido)'
        } else {
          $appTmp = Join-Path ([IO.Path]::GetTempPath()) ('braia-app-' + [IO.Path]::GetRandomFileName().Replace('.', ''))
          New-Item -ItemType Directory -Path $appTmp | Out-Null
          $appBaixado = Join-Path $appTmp $AppArquivo
          $urlApp = if ($UrlBase) { "$UrlBase/$AppArquivo" } else { "https://github.com/$Repo/releases/download/$AppTag/$AppArquivo" }
          Diz '  aplicativo de mesa ...... baixando (cerca de 120 MB)'
          $h = @{}; if ($E.Token) { $h = @{ Authorization = "Bearer $($E.Token)" } }; Baixar-Https $urlApp $appBaixado $h
          $shaApp = (Get-FileHash -LiteralPath $appBaixado -Algorithm SHA256).Hash.ToLowerInvariant()
          if ($shaApp -ne $AppSha) { throw "SHA-256 do aplicativo nao confere (esperado $AppSha, obtido $shaApp)" }
          $pi = Start-Process -FilePath $appBaixado -ArgumentList '/S' -PassThru -Wait
          if ($pi.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $AppExe)) { throw "o instalador do aplicativo terminou com codigo $($pi.ExitCode)" }
          Diz "  aplicativo de mesa ...... instalado: $AppExe"
          Remove-Item -LiteralPath $appTmp -Recurse -Force -ErrorAction SilentlyContinue
        }
      } catch {
        $AppExe = ''
        Aviso "o aplicativo de mesa nao foi instalado ($($_.Exception.Message)). O servidor segue normalmente; para tentar de novo, rode o comando outra vez."
      }
    }
    if ($AppExe -and -not $Op.NaoIniciar) {
      # Ajudante oculto: espera o servidor responder (a primeira partida instala o motor e leva varios
      # minutos), grava a conexao no aplicativo e o abre.
      $portaApp = if ($Porta) { $Porta } else { 59240 }
      $roteiro = "`$ErrorActionPreference='SilentlyContinue'; for (`$i=0; `$i -lt 270; `$i++) { try { if ((Invoke-WebRequest -Uri 'http://127.0.0.1:$portaApp' -UseBasicParsing -TimeoutSec 3).StatusCode -eq 200) { break } } catch { }; Start-Sleep -Seconds 5 }; & '$ExeChamado' conectar-app *> `$null; Start-Process -FilePath '$AppExe'"
      try {
        Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList '-NoProfile', '-EncodedCommand', ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($roteiro)))
        Diz '  aplicativo de mesa ...... abrira sozinho quando o servidor estiver no ar'
      } catch { Aviso "nao consegui agendar a abertura do aplicativo: $($_.Exception.Message)" }
    }

    # ---- modo local: primeiro plano
    if ($Op.NaoIniciar -or $jaRodando) {
      Diz ''
      if ($jaRodando) {
        Diz "Braia de testes $Versao instalada | modo local | a Braia JA ESTA em execucao nesta maquina (nao foi aberta outra)."
        Diz "Para passar a usar a versao instalada agora:  $Chamar parar   e depois   $Chamar"
      } else {
        Diz "Braia de testes $Versao instalada | modo local | NAO iniciada (pedido: -NaoIniciar)"
        Diz "Para iniciar (tambem depois de religar a maquina):  $Chamar"
      }
      $global:LASTEXITCODE = 0; return
    }
    $marcaDePartida = Join-Path (Join-Path $Prog 'estado') 'ultima-partida.json'
    Remove-Item -LiteralPath $marcaDePartida -Force -ErrorAction SilentlyContinue
    $argumentos = @('iniciar')
    if ($Porta) { $argumentos += @('--porta', "$Porta") }
    if ($Op.Enxuto) { $argumentos += '--enxuto' }
    Diz ''
    Diz 'Iniciando a Braia em primeiro plano (modo local). Para encerrar: Ctrl+C ou feche esta janela.'
    $rc = -1
    try {
      $ErrorActionPreference = 'Continue'       # a saida do braia vai direto para a janela
      & $ExeChamado @argumentos
      $rc = $LASTEXITCODE
      $ErrorActionPreference = 'Stop'
    } finally {
      # Tambem passa por aqui quando a pessoa encerra com Ctrl+C.
      Diz ''
      if (Test-Path -LiteralPath $marcaDePartida) {
        Diz "Braia de testes $Versao | modo local | iniciou com sucesso: SIM | sessao encerrada."
        Diz "Inicio automatico desativado. Para iniciar de novo (tambem depois de religar a maquina):  $Chamar"
        $E.Etapa = 'pronta'
      } elseif ($rc -in -1, 0, 130) {
        Diz "Braia de testes $Versao instalada | modo local | iniciou com sucesso: NAO (interrompida antes de iniciar)."
        Diz "Para iniciar:  $Chamar"
        $E.Etapa = 'pronta'
      }
    }
    if ($E.Etapa -eq 'pronta') { $global:LASTEXITCODE = $(if ($rc -in -1, 0, 130) { 0 } else { $rc }); return }
    if ($rc -in 22, 23) {
      $E.Etapa = 'pronta'
      Falhar $rc "Braia de testes $Versao instalada | modo local | iniciou com sucesso: NAO (codigo ${rc}: porta ocupada ou Braia ja em execucao; detalhes acima). A instalacao esta pronta; para iniciar:  $Chamar"
    }
    if ($E.TinhaAnterior -and (Restaurar-Anterior)) {
      Falhar $rc "Braia de testes $Versao | modo local | iniciou com sucesso: NAO (codigo $rc; detalhes acima)."
    }
    if ($E.Etapa -eq 'trocada') { $E.Etapa = 'pronta' }
    Falhar $rc ("Braia de testes $Versao | modo local | iniciou com sucesso: NAO (codigo $rc; detalhes acima).`n" +
      "  O executavel esta instalado em $Exe; depois de corrigir a causa, inicie com:  $Chamar")
  } catch {
    $alvo = $_.TargetObject
    if ($alvo -and $alvo.PSObject.Properties['BraiaCodigo']) { $codigo = [int]$alvo.BraiaCodigo; $mensagem = [string]$alvo.Mensagem }
    else { $codigo = 1; $mensagem = "falha inesperada no instalador: $($_.Exception.Message)" }
    Write-Host ''
    Write-Host "ERRO: $mensagem" -ForegroundColor Red
    switch ($E.Etapa) {
      'antes' {
        if ($E.TinhaAnterior) { Write-Host "A instalacao anterior da Braia ($($E.VersaoAnterior)) nao foi alterada e continua valendo." }
        else { Write-Host 'Nada foi instalado nem alterado nesta maquina.' }
      }
      'restaurada' { Write-Host "O executavel anterior da Braia ($($E.VersaoAnterior)) foi restaurado e continua valendo." }
    }
    Limpar
    $global:LASTEXITCODE = $(if ($codigo) { $codigo } else { 1 })
  } finally {
    foreach ($nomeVar in @($E.Credenciais.Keys)) { [Environment]::SetEnvironmentVariable($nomeVar, $E.Credenciais[$nomeVar]) }
  }
} $BraiaOpcoes

# Executado como arquivo (powershell -File install.ps1 ...): devolve o codigo de saida ao chamador.
# Colado com `irm | iex`, nao ha `exit`: a janela continua aberta e o codigo fica em $LASTEXITCODE.
if ($PSCommandPath) { exit $LASTEXITCODE }
