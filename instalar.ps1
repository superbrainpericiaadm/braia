# Braia - instalador unico para Windows e comando de manutencao `braia` (Fase 9 do plano unico).
# Somente ASCII neste arquivo (o PowerShell 5.1 le .ps1 sem BOM como ANSI).
#
#   powershell -ExecutionPolicy Bypass -c "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/instalar.ps1))) -Produto contadora -Modo local -Licenca CHAVE -Cliente escritorio-x"
#
# Modos no Windows: local (Braia neste computador) | cliente (so o aplicativo, ligado por tunel SSH a uma
# Braia que JA existe na VPS; exige -Vps usuario@ip). O modo servidor e so Linux (instalar.sh na VPS).
# Manutencao, depois de instalado (o mesmo arquivo vira %USERPROFILE%\.braia\bin\braia.ps1, com braia.cmd):
#   braia conectar -Vps usuario@ip -Licenca CHAVE -Cliente C
#   braia licenca status|liberar     braia atualizar     braia relatorio     braia google     braia remover
param(
  [Parameter(Position = 0)][string]$Comando = 'instalar',
  [Parameter(Position = 1)][string]$Acao = '',
  [string]$Produto = '', [string]$Modo = '', [string]$Licenca = '', [string]$Cliente = '', [string]$Vps = '',
  [string]$Nome = $env:COMPUTERNAME, [string]$Canal = $(if ($env:BRAIA_CANAL) { $env:BRAIA_CANAL } else { 'producao' }),
  [string]$Ref = $(if ($env:BRAIA_REF) { $env:BRAIA_REF } else { 'main' }),
  [switch]$PedirLicenca
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Raw = "https://raw.githubusercontent.com/superbrainpericiaadm/braia/$Ref"
$Dir = Join-Path $env:USERPROFILE '.braia'
$Cache = Join-Path $Dir 'cache'
New-Item -ItemType Directory -Force -Path (Join-Path $Dir 'logs'), $Cache, (Join-Path $Dir 'bin') | Out-Null
$Log = Join-Path $Dir ("logs\instalar-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
$T0 = Get-Date
$HermesHome = if ($env:HERMES_HOME) { $env:HERMES_HOME } else { Join-Path $env:LOCALAPPDATA 'hermes-braia' }
$DadosApp = Join-Path $env:APPDATA 'Braia-braia'

function Say($m) { Write-Host "Braia " -ForegroundColor Red -NoNewline; Write-Host $m; Add-Content -Path $Log -Value ("{0} {1}" -f (Get-Date -Format T), $m) }
function Fail($m) { Write-Host "Braia: ERRO $m" -ForegroundColor Red; Add-Content -Path $Log -Value "ERRO $m"; exit 1 }
function Etapa($m) { Say ("[{0}s] {1}" -f [int]((Get-Date) - $T0).TotalSeconds, $m) }
function Sha($p) { (Get-FileHash -Algorithm SHA256 -Path $p).Hash.ToLower() }
function IdMaquina {
  $g = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid).MachineGuid
  $b = [Text.Encoding]::UTF8.GetBytes("braia:$g")
  -join ([Security.Cryptography.SHA256]::Create().ComputeHash($b) | ForEach-Object { $_.ToString('x2') })
}
function SalvarPrivado($p, $texto) {
  Set-Content -Path $p -Value $texto -Encoding ASCII
  & icacls $p /inheritance:r /grant:r "$($env:USERNAME):F" | Out-Null
}
function SolicitarLicenca {
  if (-not $Licenca -and $PedirLicenca) {
    $entrada = Read-Host 'Chave de licenca' -AsSecureString
    $Licenca = (New-Object System.Net.NetworkCredential('', $entrada)).Password.Trim()
  }
  if (-not $Licenca) { Fail '-Licenca CHAVE e obrigatoria sem -PedirLicenca' }
  return $Licenca
}
function RodarNativo {
  param([string]$Executavel, [string[]]$Argumentos)
  # O Windows PowerShell trata stderr como erro, inclusive progresso e avisos.
  $ErrorActionPreference = 'Continue'
  & $Executavel @Argumentos 2>>$Log
}
function LerCanal {
  try { Invoke-WebRequest -UseBasicParsing "$Raw/canal/$Canal.json" -OutFile (Join-Path $Dir 'canal.json') } catch { Fail "nao consegui ler o canal $Canal" }
  $script:C = Get-Content (Join-Path $Dir 'canal.json') -Raw | ConvertFrom-Json
}
function Api($rota, $obj) {
  try { Invoke-RestMethod -Method Post -Uri ($C.licencas_url + $rota) -ContentType 'application/json' -Body ($obj | ConvertTo-Json -Compress) -TimeoutSec 30 }
  catch {
    $r = $_.ErrorDetails.Message
    if ($r) { $j = $r | ConvertFrom-Json; Fail $j.mensagem } else { Fail "servico de licencas fora do ar; tente de novo em instantes" }
  }
}
function Ativar($tipo) {
  $r = Api '/v1/ativar' @{ chave = $Licenca; maquina_id = (IdMaquina); nome = $Nome; produto = $Produto; tipo = $tipo }
  SalvarPrivado (Join-Path $Dir 'licenca.json') ($r | ConvertTo-Json -Depth 5 -Compress)
  SalvarPrivado (Join-Path $Dir 'chave') $Licenca
  Say ("licenca ok: {0} de {1} computadores em uso" -f $r.usadas, $(if ($null -eq $r.limite) { 'ilimitado' } else { $r.limite }))
  $script:Lic = $r
}
function Token { (Get-Content (Join-Path $Dir 'licenca.json') -Raw | ConvertFrom-Json).token }

# baixar com cache por SHA, retomada quando o servidor permite e conferencia de SHA-256
function Baixar($url, $dest, $esperado) {
  $c = Join-Path $Cache $esperado
  if ((Test-Path $c) -and ((Sha $c) -eq $esperado)) { Copy-Item $c $dest -Force; Say "  (cache) $(Split-Path $dest -Leaf)"; return $true }
  $argumentos = @('-fsSL', '--retry', '3', '--connect-timeout', '15', '-o', $dest, $url)
  if (Test-Path $dest) {
    RodarNativo curl.exe (@('-C', '-') + $argumentos)
    if ($LASTEXITCODE -ne 0) { RodarNativo curl.exe $argumentos }
  } else {
    RodarNativo curl.exe $argumentos
  }
  if ($LASTEXITCODE -ne 0) { return $false }
  if ((Sha $dest) -ne $esperado) { Remove-Item $dest -Force; Fail "SHA-256 diferente em $(Split-Path $dest -Leaf): download corrompido ou adulterado" }
  Copy-Item $dest $c -Force
  return $true
}
function BaixarRelease($nome, $esperado, $dest) {
  $rapido = "$($C.downloads_url)/app/$($C.aplicativo.tag)/$nome"
  $espelho = "$($C.github_espelho)/$($C.aplicativo.tag)/$nome"
  $r = $false
  try { Invoke-WebRequest -UseBasicParsing -Method Head -Uri $rapido -TimeoutSec 8 | Out-Null; $r = Baixar $rapido $dest $esperado } catch { }
  if (-not $r) { Say '  servidor rapido indisponivel; usando o espelho do GitHub'; if (-not (Baixar $espelho $dest $esperado)) { Fail "falha ao baixar $nome" } }
}

function InstalarApp {
  $a = $C.aplicativo.arquivos.'windows-x64'
  $dest = Join-Path $Cache $a.arquivo
  Etapa "baixando o aplicativo ($($a.arquivo))"
  BaixarRelease $a.arquivo $a.sha256 $dest
  # Sem assinatura digital (decisao 6): tira a marca da internet SO deste arquivo; SmartScreen continua ligado.
  Unblock-File -Path $dest
  Etapa 'instalando o aplicativo (instalador silencioso por usuario)'
  $p = Start-Process -FilePath $dest -ArgumentList '/S' -PassThru
  # O aplicativo pode abrir ao final. A espera termina com a saida do instalador.
  $p.WaitForExit()
  if ($p.ExitCode -ne 0) { Fail "o instalador do aplicativo terminou com codigo $($p.ExitCode); veja o capitulo 1 do manual (SmartScreen/antivirus)" }
}
function MarcaNoApp {
  $p = Join-Path $HermesHome 'desktop-plugins\braia-especializacao'
  New-Item -ItemType Directory -Force -Path $p | Out-Null
  Invoke-WebRequest -UseBasicParsing "$Raw/app/sobreposicao/desktop-plugins/braia-especializacao/plugin.js" -OutFile (Join-Path $p 'plugin.js')
  Copy-Item (Join-Path $Dir 'produto.json') (Join-Path $p 'produto.json') -Force
}
function PacoteProduto {
  Etapa "baixando o pacote do produto $Produto"
  $z = Join-Path $Cache "pacote-$Produto.tar.zst"; $d = Join-Path $Cache "pacote-$Produto"
  RodarNativo curl.exe @("-fsSL", "--retry", "5", "-o", $z, $Lic.download.url); if ($LASTEXITCODE -ne 0) { Fail 'falha ao baixar o pacote do produto' }
  if (Test-Path $d) { Remove-Item -Recurse -Force $d }; New-Item -ItemType Directory -Force -Path $d | Out-Null
  RodarNativo tar.exe @("--zstd", "-xf", $z, "-C", $d)
  if ($LASTEXITCODE -ne 0) { Fail 'o tar do Windows nao abriu o pacote .tar.zst (Windows 10 1803+ / 11 necessario)' }
  Copy-Item (Join-Path $d 'produto\produto.json') (Join-Path $Dir 'produto.json') -Force
}
function GoogleCliente {
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Method Post -Uri ($C.licencas_url + '/v1/google-cliente') -ContentType 'application/json' -Body (@{ token = (Token) } | ConvertTo-Json -Compress)
    New-Item -ItemType Directory -Force -Path $HermesHome | Out-Null
    SalvarPrivado (Join-Path $HermesHome 'google_client_secret.json') $r.Content
    Say 'cliente do app Google gravado (braia-google-login pronta)'
  } catch { Say "AVISO: cliente Google indisponivel agora; rode 'braia google' depois" }
}

function PythonMotor($motor) {
  # O PM guarda o ambiente ativo fora do checkout nas instalacoes novas.
  foreach ($registro in (Get-ChildItem -Path (Join-Path $HermesHome 'installs') -Directory -ErrorAction SilentlyContinue)) {
    $raiz = Join-Path $registro.FullName 'inputs\.project-root'
    $fatos = Join-Path $registro.FullName 'facts.json'
    if ((Test-Path $raiz) -and (Test-Path $fatos) -and (Get-Content $raiz -Raw).Trim() -eq (Resolve-Path $motor).Path) {
      $estado = Get-Content $fatos -Raw | ConvertFrom-Json
      if ($estado.packages.venv.environment) {
        $python = Join-Path $estado.packages.venv.environment 'Scripts\python.exe'
        if (Test-Path $python) { return $python }
      }
    }
  }
  return @((Join-Path $motor 'venv\Scripts\python.exe'), (Join-Path $motor '.venv\Scripts\python.exe')) |
    Where-Object { Test-Path $_ } | Select-Object -First 1
}
function ModoLocal {
  Ativar 'computador'; PacoteProduto
  Etapa 'instalando o motor (instalador original do Hermes, copia da SuperBrain, com a trava de atualizacao)'
  $s = (Invoke-WebRequest -UseBasicParsing "$Raw/install.ps1").Content
  $motor = Join-Path $HermesHome 'hermes-agent'
  & ([scriptblock]::Create($s)) -NonInteractive -HermesHome $HermesHome -InstallDir $motor *>> $Log
  if (-not (Test-Path $motor)) { Fail "motor nao encontrado em $HermesHome; veja $Log" }
  $py = PythonMotor $motor
  if (-not $py) { Fail "Python do motor nao encontrado em $HermesHome; veja $Log" }
  & $py (Join-Path $motor 'scripts\braia_travar_instalacao.py') $motor $HermesHome $C.motor.ramo $C.motor.commit
  if ($LASTEXITCODE -ne 0) { Fail 'falha ao aplicar a trava de atualizacao' }
  Etapa "aplicando o pacote $Produto (skills, SOUL antes da 1a abertura, skin, produto.json)"
  $ap = Join-Path $Cache 'aplicar_pacote.py'
  Invoke-WebRequest -UseBasicParsing "$Raw/instalador/aplicar_pacote.py" -OutFile $ap
  & $py $ap --pacote (Join-Path $Cache "pacote-$Produto") --home $HermesHome --versao $C.skills.versao
  if ($LASTEXITCODE -ne 0) { Fail 'falha ao aplicar o pacote do produto' }
  MarcaNoApp; GoogleCliente; InstalarApp
}

function ModoCliente {
  if (-not $Vps) { Fail 'modo cliente precisa de -Vps usuario@ip (a Braia da VPS ja tem que existir)' }
  if (-not (Get-Command ssh.exe -ErrorAction SilentlyContinue)) { Fail 'OpenSSH Client ausente: Configuracoes > Apps > Recursos opcionais > Cliente OpenSSH' }
  Ativar 'computador'
  $k = Join-Path $env:USERPROFILE '.ssh\braia_ed25519'
  if (-not (Test-Path $k)) { New-Item -ItemType Directory -Force -Path (Split-Path $k) | Out-Null; & ssh-keygen.exe -q -t ed25519 -N '""' -C "braia-$Nome" -f $k }
  Etapa "lendo a Braia que ja existe na VPS $Vps"
  # o usuario de tunel nao tem shell: o unico comando aceito e "braia-info" (porta, produto, token do app)
  $info = RodarNativo ssh.exe @("-i", $k, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "ConnectTimeout=15", "-o", "StrictHostKeyChecking=accept-new", $Vps, "braia-info")
  if ($LASTEXITCODE -ne 0 -or -not ("$info" -match '"porta"')) {
    Say 'ACAO DO TECNICO: autorize este computador na VPS (uma vez), como root la:'
    Say ("  braia servidor autorizar --cliente $Cliente --chave '" + (Get-Content "$k.pub") + "'")
    Fail 'sem acesso ao tunel ainda; rode de novo depois de autorizar'
  }
  $vi = ("$info" | ConvertFrom-Json)
  $porta = "$($vi.porta)"; $tok = $vi.token
  Set-Content -Path (Join-Path $Dir 'produto.json') -Value ($vi.produto | ConvertTo-Json -Depth 6) -Encoding UTF8
  MarcaNoApp
  Etapa "criando o tunel SSH (127.0.0.1:59250 -> VPS 127.0.0.1:$porta) que sobe com o Windows"
  $cmd = "ssh.exe -N -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -o ExitOnForwardFailure=yes -o BatchMode=yes -o IdentitiesOnly=yes -i `"$k`" -L 127.0.0.1:59250:127.0.0.1:$($porta.Trim()) $Vps"
  $vbs = Join-Path $Dir 'bin\tunel.vbs'
  Set-Content -Path $vbs -Encoding ASCII -Value ("Set s = CreateObject(""WScript.Shell"")`r`nDo`r`n  s.Run ""{0}"", 0, True`r`n  WScript.Sleep 5000`r`nLoop" -f $cmd.Replace('"', '""'))
  $acao = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument "`"$vbs`""
  Register-ScheduledTask -TaskName 'Braia - tunel SSH' -Action $acao -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME) -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit 0) -Force | Out-Null
  Start-ScheduledTask -TaskName 'Braia - tunel SSH'
  New-Item -ItemType Directory -Force -Path $DadosApp | Out-Null
  $con = @{ mode = 'remote'; remote = @{ url = 'http://127.0.0.1:59250'; label = (Get-Content (Join-Path $Dir 'produto.json') -Raw | ConvertFrom-Json).atalho; authMode = 'token'; token = @{ encoding = 'plain'; value = "$tok".Trim() } }; profiles = @{} }
  SalvarPrivado (Join-Path $DadosApp 'connection.json') ($con | ConvertTo-Json -Depth 5 -Compress)
  InstalarApp
}

function InstalarComando {
  $alvo = Join-Path $Dir 'bin\braia.ps1'
  if ($PSCommandPath) { Copy-Item $PSCommandPath $alvo -Force } else { Invoke-WebRequest -UseBasicParsing "$Raw/instalar.ps1" -OutFile $alvo }
  Set-Content -Path (Join-Path $Dir 'bin\braia.cmd') -Encoding ASCII -Value "@powershell -NoProfile -ExecutionPolicy Bypass -File `"%~dp0braia.ps1`" %*"
  $u = [Environment]::GetEnvironmentVariable('Path', 'User')
  if ($u -notlike "*\.braia\bin*") { [Environment]::SetEnvironmentVariable('Path', "$u;$Dir\bin", 'User') }
  @{ produto = $Produto; modo = $Modo; cliente = $Cliente; vps = $Vps; canal = $Canal; ref = $Ref } | ConvertTo-Json | Set-Content (Join-Path $Dir 'instalacao.json')
}
function Conf { if (Test-Path (Join-Path $Dir 'instalacao.json')) { Get-Content (Join-Path $Dir 'instalacao.json') -Raw | ConvertFrom-Json } }

function Relatorio {
  $i = Conf
  Write-Host ("== Braia - relatorio ({0}) ==" -f (Get-Date -Format 'dd/MM/yyyy HH:mm'))
  Write-Host "produto: $($i.produto)  modo: $($i.modo)  canal: $($i.canal)  sistema: windows-x64"
  if (Test-Path (Join-Path $Dir 'canal.json')) { $c = Get-Content (Join-Path $Dir 'canal.json') -Raw | ConvertFrom-Json; Write-Host "versao do canal: $($c.versao)  motor: $($c.motor.commit.Substring(0,12))" }
  $m = Join-Path $HermesHome '.braia-produto.json'; if (Test-Path $m) { Write-Host "pacote aplicado: $(Get-Content $m -Raw)" }
  $s = Join-Path $HermesHome 'skills'; if (Test-Path $s) { Write-Host "skills carregadas: $((Get-ChildItem -Recurse -Filter SKILL.md $s).Count)" }
  if ($i.modo -eq 'cliente') { $t = Test-NetConnection 127.0.0.1 -Port 59250 -WarningAction SilentlyContinue; Write-Host ("tunel SSH: " + $(if ($t.TcpTestSucceeded) { 'respondendo' } else { 'NAO responde (Agendador de Tarefas > Braia - tunel SSH)' })) }
  Write-Host '(sem segredos: chave, token, senhas e .env nunca aparecem aqui)'
}
function Remover {
  $copia = Join-Path $env:USERPROFILE ("braia-copia-{0}.zip" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
  if (Test-Path $HermesHome) { Say "copia dos dados em $copia"; Compress-Archive -Path $HermesHome -DestinationPath $copia }
  if (Test-Path (Join-Path $Dir 'licenca.json')) { try { Api '/v1/liberar' @{ token = (Token) } | Out-Null } catch { } }
  Unregister-ScheduledTask -TaskName 'Braia - tunel SSH' -Confirm:$false -ErrorAction SilentlyContinue
  $un = Get-ChildItem "$env:LOCALAPPDATA\Programs" -Recurse -Filter 'Uninstall Braia*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($un) { Start-Process $un.FullName -ArgumentList '/S' -Wait }
  Remove-Item -LiteralPath (Join-Path $DadosApp 'connection.json') -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $HermesHome -Recurse -Force -ErrorAction SilentlyContinue
  Say "Braia removida. Vaga da licenca liberada. Copia: $copia"
  Remove-Item -Recurse -Force $Dir -ErrorAction SilentlyContinue
}

if ($Comando -ne 'instalar') {
  $instalacao = Conf
  if ($instalacao) {
    if (-not $PSBoundParameters.ContainsKey('Canal') -and $instalacao.canal) { $Canal = $instalacao.canal }
    if (-not $PSBoundParameters.ContainsKey('Ref') -and $instalacao.ref) { $Ref = $instalacao.ref }
    $Raw = "https://raw.githubusercontent.com/superbrainpericiaadm/braia/$Ref"
  }
}

switch ($Comando) {
  'instalar' {
    if ($Produto -eq 'advogada') { Fail 'Advogada nao e produto (so teste de layout)' }
    if ($Produto -notin @('contadora', 'engenheira', 'pericial')) { Fail '-Produto contadora|engenheira|pericial' }
    $Licenca = SolicitarLicenca
    LerCanal; Etapa "Braia $Produto, modo $Modo, canal $Canal ($($C.versao))"
    switch ($Modo) { 'local' { ModoLocal } 'cliente' { ModoCliente } 'servidor' { Fail 'o modo servidor roda na VPS Linux (instalar.sh)' } default { Fail '-Modo local|cliente' } }
    InstalarComando; Etapa ("concluido em {0}s" -f [int]((Get-Date) - $T0).TotalSeconds); Relatorio
  }
  'conectar' { $i = Conf; if (-not $Produto -and $i) { $Produto = $i.produto }; $Modo = 'cliente'; $Licenca = SolicitarLicenca; LerCanal; ModoCliente; InstalarComando }
  'licenca' { LerCanal; if ($Acao -eq 'liberar') { Api '/v1/liberar' @{ token = (Token) }; Remove-Item (Join-Path $Dir 'licenca.json') } else { Api '/v1/status' @{ token = (Token) } | ConvertTo-Json -Depth 5 } }
  'relatorio' { Relatorio }
  'remover' { LerCanal; Remover }
  'google' { LerCanal; GoogleCliente }
  'atualizar' {
    $i = Conf; $Canal = $i.canal; $Ref = $i.ref; $Raw = "https://raw.githubusercontent.com/superbrainpericiaadm/braia/$Ref"
    $antes = (Get-Content (Join-Path $Dir 'canal.json') -Raw | ConvertFrom-Json).versao; LerCanal
    if ($antes -eq $C.versao) { Say "ja esta na versao liberada pela SuperBrain ($antes)"; break }
    Say "versao liberada pela SuperBrain: $antes -> $($C.versao)"
    $Produto = $i.produto; $Modo = $i.modo; $Cliente = $i.cliente; $Vps = $i.vps; $Licenca = (Get-Content (Join-Path $Dir 'chave')).Trim()
    if ($Modo -eq 'local') { ModoLocal } else { InstalarApp }
  }
  default { Fail "comando desconhecido: $Comando" }
}
