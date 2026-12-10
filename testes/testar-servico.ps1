# Bancada do modo servidor no Windows (Windows Service), com o motor simulado no lugar do motor de
# verdade e um servidor HTTPS local no lugar do GitHub.
#
# ATENCAO: precisa de PowerShell COMO ADMINISTRADOR e MEXE NA MAQUINA de verdade (cria e remove o
# servico Braia, a pasta em Arquivos de Programas, a pasta em ProgramData e a entrada no PATH
# do sistema). Feita para maquinas descartaveis (GitHub Actions) ou de testes. Recusa rodar se ja
# houver uma Braia instalada em modo servidor.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File testes\testar-servico.ps1 `
#       -Atual saida\windows-x64\braia-0.3.0-windows-x64.exe `
#       -Anterior saida\teste-0.0.1-windows-x64\braia-0.0.1-windows-x64.exe [-Pasta DIR]
#
# O Python usado pelo motor simulado precisa estar instalado para todos os usuarios: o servico roda
# numa conta propria (NT SERVICE\Braia), que nao le a pasta de perfil de quem roda a bancada.
# Saida: uma linha por verificacao (PASSOU/FALHOU) e o total. Codigo 0 so se todas passarem.
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$Atual,
  [Parameter(Mandatory = $true)][string]$Anterior,
  [string]$Pasta,
  [int]$PortaSrv = 59443,
  [int]$PortaBraia = 59262,
  [int]$PortaOcupada = 59266,
  [string]$Python
)
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$Aqui = $PSScriptRoot
$Raiz = Split-Path -Parent $Aqui
# instaladores testados (padrao: os da raiz). O fluxo do executavel `braia` aponta para testes\legado\.
$Inst = if ($env:BRAIA_INSTALADORES) { $env:BRAIA_INSTALADORES } else { $Raiz }
$Servico = 'Braia'
$EAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $EAdmin) { Write-Host 'esta bancada precisa de PowerShell aberto como Administrador'; exit 2 }
$Atual = (Resolve-Path -LiteralPath $Atual).Path
$Anterior = (Resolve-Path -LiteralPath $Anterior).Path
if (-not $Pasta) { $Pasta = Join-Path $env:TEMP ('braia-servico-' + [IO.Path]::GetRandomFileName().Replace('.', '')) }
New-Item -ItemType Directory -Force -Path $Pasta | Out-Null
$T = (Resolve-Path -LiteralPath $Pasta).Path
if ($T -match '\s' -or $Raiz -match '\s') { Write-Host 'a pasta de trabalho e a pasta do repositorio nao podem ter espacos no caminho'; exit 2 }
$PsExe = (Get-Command powershell.exe).Source
$Sc = Join-Path $env:SystemRoot 'System32\sc.exe'
$script:Passou = 0; $script:Falhou = 0; $script:Falhas = @(); $script:NumFilho = 0
$script:RC = 0; $script:SAIDA = ''

function Ok([string]$d) { $script:Passou++; Write-Host "PASSOU  $d" }
function Nok([string]$d, [string]$detalhe = '') { $script:Falhou++; $script:Falhas += $d; Write-Host "FALHOU  $d"; if ($detalhe) { Write-Host "        $detalhe" } }
# As conferencias rodam o bloco de quem chama DENTRO da funcao: nomes internos proprios, para nunca esconder uma variavel do bloco.
function Confere([string]$__d, [scriptblock]$__c) { $__ok = $false; try { $__ok = [bool](& $__c) } catch { $__ok = $false }; if ($__ok) { Ok $__d } else { Nok $__d ("condicao: " + $__c.ToString().Trim()) } }
function Nega([string]$__d, [scriptblock]$__c) { $__ok = $true; try { $__ok = [bool](& $__c) } catch { $__ok = $false }; if ($__ok) { Nok $__d ("nao deveria: " + $__c.ToString().Trim()) } else { Ok $__d } }
function Codigo([string]$d, [int]$esperado) { if ($script:RC -eq $esperado) { Ok "$d (codigo $($script:RC))" } else { Nok $d "codigo esperado $esperado, obtido $($script:RC); saida em $($script:SAIDA)" } }
function Texto-Em([string]$arquivo, [string]$trecho) { return [bool](Select-String -LiteralPath $arquivo -SimpleMatch -Pattern $trecho -Quiet -ErrorAction SilentlyContinue) }
function Tem-Texto([string]$d, [string]$trecho) { if (Texto-Em $script:SAIDA $trecho) { Ok $d } else { Nok $d "nao achei '$trecho' em $($script:SAIDA)" } }
function Esperar([int]$__segundos, [scriptblock]$__c) {
  $__fim = (Get-Date).AddSeconds($__segundos)
  while ((Get-Date) -lt $__fim) { $__ok = $false; try { $__ok = [bool](& $__c) } catch { $__ok = $false }; if ($__ok) { return $true }; Start-Sleep -Milliseconds 500 }
  return $false
}
function Sha([string]$arquivo) { return (Get-FileHash -LiteralPath $arquivo -Algorithm SHA256).Hash.ToLowerInvariant() }
function Executar([string]$Programa, [string]$Argumentos, [int]$LimiteS = 180) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $Programa; $psi.Arguments = $Argumentos; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $p = [System.Diagnostics.Process]::Start($psi)
  $saida = $p.StandardOutput.ReadToEndAsync(); $erro = $p.StandardError.ReadToEndAsync()
  if (-not $p.WaitForExit($LimiteS * 1000)) { try { $p.Kill() } catch { } }
  $p.WaitForExit()
  return @{ Codigo = $p.ExitCode; Saida = [string]$saida.Result; Erro = [string]$erro.Result }
}
function Json-Do-Braia([string]$Programa, [string]$Argumentos) {
  try {
    $r = Executar $Programa $Argumentos 60
    $linha = @($r.Saida -split "`n" | Where-Object { $_.TrimStart().StartsWith('{') }) | Select-Object -Last 1
    if ($linha) { return ($linha | ConvertFrom-Json) }
  } catch { }
  return $null
}
function Definir-Ambiente([hashtable]$Amb) {
  $antes = @{}
  foreach ($k in $Amb.Keys) { $antes[$k] = [Environment]::GetEnvironmentVariable($k, 'Process'); [Environment]::SetEnvironmentVariable($k, $Amb[$k], 'Process') }
  return $antes
}
function Path-Do-Sistema {
  $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager\Environment')
  try { return [string]$k.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } finally { $k.Close() }
}

# ------------------------------------------------------------------ versoes, ferramentas e pastas do modo servidor
$iAtual = Json-Do-Braia $Atual 'versao --json'; $iAnt = Json-Do-Braia $Anterior 'versao --json'
if (-not $iAtual -or -not $iAnt -or $iAtual.versao -eq $iAnt.versao) { Write-Host 'os dois executaveis precisam responder e ter versoes diferentes'; exit 2 }
$VAtual = $iAtual.versao; $VAnt = $iAnt.versao; $Arq = $iAtual.arquitetura
if (-not $Python) { $Python = (Executar (Get-Command python.exe).Source '-c "import sys; print(getattr(sys, ''_base_executable'', sys.executable))"').Saida.Trim() }
if (-not (Test-Path -LiteralPath $Python)) { Write-Host 'nao achei o Python para o servidor e o motor de teste (use -Python)'; exit 2 }
if ($Python.StartsWith($env:USERPROFILE, [StringComparison]::OrdinalIgnoreCase)) {
  Write-Host "aviso: o Python ($Python) fica na pasta de perfil; a conta do servico pode nao alcanca-lo (use -Python com um Python instalado para todos)"
}
$OpenSsl = $null
foreach ($c in @((Get-Command openssl.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source), "$env:ProgramFiles\Git\usr\bin\openssl.exe", "$env:ProgramFiles\Git\mingw64\bin\openssl.exe")) {
  if ($c -and (Test-Path -LiteralPath $c)) { $OpenSsl = $c; break }
}
if (-not $OpenSsl) { Write-Host 'nao achei o openssl (vem com o Git para Windows) para gerar o certificado de teste'; exit 2 }

$Programas = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
$Prog = Join-Path $Programas 'braia'; $Bin = Join-Path $Prog 'bin\braia.exe'
$Base = Join-Path $env:ProgramData 'braia'; $Conf = Join-Path $Base 'config'; $Registros = Join-Path $Base 'registros'
$MotorDir = Join-Path $env:ProgramData 'braia-motor-simulado'
function Servico-Existe { return (Executar $Sc "query $Servico" 30).Codigo -ne 1060 }
if ((Servico-Existe) -or (Test-Path -LiteralPath $Prog) -or (Test-Path -LiteralPath $Base)) {
  Write-Host "ja existe uma Braia em modo servidor nesta maquina (servico $Servico, $Prog ou $Base); a bancada nao roda por cima dela"; exit 2
}

# ------------------------------------------------------------------ releases, certificado e servidor de teste
$R = Join-Path $T 'releases'
if (Test-Path -LiteralPath $R) { Remove-Item -LiteralPath $R -Recurse -Force }
foreach ($d in $R, (Join-Path $T 'saidas'), (Join-Path $T 'filhos'), $MotorDir) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
function Publicar([string]$Tag, [string]$Origem, [string]$Nome) {
  $d = Join-Path $R $Tag; New-Item -ItemType Directory -Force -Path $d | Out-Null
  Copy-Item -LiteralPath $Origem -Destination (Join-Path $d $Nome) -Force
  $linhas = @(Get-ChildItem -LiteralPath $d -File -Filter 'braia-*' | ForEach-Object { '{0}  {1}' -f (Sha $_.FullName), $_.Name })
  [IO.File]::WriteAllText((Join-Path $d 'SHA256SUMS.txt'), (($linhas -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
}
Publicar "v$VAtual" $Atual "braia-$VAtual-windows-$Arq.exe"
Publicar "v$VAnt" $Anterior "braia-$VAnt-windows-$Arq.exe"
$Cert = Join-Path $T 'cert.pem'; $Chave = Join-Path $T 'chave.pem'; $Cnf = Join-Path $T 'openssl.cnf'
[IO.File]::WriteAllText($Cnf, "[req]`ndistinguished_name=dn`nx509_extensions=ext`nprompt=no`n[dn]`nCN=127.0.0.1`n[ext]`nsubjectAltName=IP:127.0.0.1`n")
$g = Executar $OpenSsl "req -x509 -newkey rsa:2048 -nodes -keyout `"$Chave`" -out `"$Cert`" -days 2 -config `"$Cnf`""
if ($g.Codigo -ne 0 -or -not (Test-Path -LiteralPath $Cert)) { Write-Host "falha ao gerar o certificado de teste: $($g.Erro)"; exit 2 }
$Digital = (New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $Cert).Thumbprint
$Pedidos = Join-Path $T 'pedidos.log'; [IO.File]::WriteAllText($Pedidos, '')
$Srv = "https://127.0.0.1:$PortaSrv"
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Python; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
$psi.Arguments = "`"$Aqui\servidor-https-local.py`" --raiz `"$R`" --cert `"$Cert`" --chave `"$Chave`" --porta $PortaSrv --registro `"$Pedidos`" --instaladores `"$Inst`""
$ProcSrv = [System.Diagnostics.Process]::Start($psi)

# Motor simulado fora da pasta de perfil, com o Python escrito por extenso (o servico nao herda variaveis desta janela).
Copy-Item -LiteralPath (Join-Path $Aqui 'motor-simulado.py') -Destination (Join-Path $MotorDir 'motor-simulado.py') -Force
$MotorCmd = Join-Path $MotorDir 'motor-simulado.cmd'
[IO.File]::WriteAllText($MotorCmd, "@echo off`r`n`"$Python`" `"%~dp0motor-simulado.py`" %*`r`n", [Text.Encoding]::ASCII)

# Confianca no certificado de teste, valida so dentro de cada PowerShell filho (nada e instalado na maquina).
$Prelude = "Add-Type -TypeDefinition 'using System.Net; using System.Net.Security; using System.Security.Cryptography.X509Certificates; public static class BraiaTesteTls { public static string Digital; public static bool Validar(object s, X509Certificate c, X509Chain ch, SslPolicyErrors e) { if (e == SslPolicyErrors.None) return true; return c != null && new X509Certificate2(c).Thumbprint == Digital; } public static void Ligar(string d) { Digital = d; ServicePointManager.ServerCertificateValidationCallback = Validar; } }'; [BraiaTesteTls]::Ligar('$Digital')"
function Instalar([string]$Nome, [string]$Parametros) {
  # O comando de uma linha de verdade, num PowerShell novo, como se tivesse sido colado.
  $script:SAIDA = Join-Path $T "saidas\$Nome.txt"; $script:NumFilho++
  $arq = Join-Path $T ('filhos\{0:d2}.txt' -f $script:NumFilho)
  $corpo = @($Prelude, "& ([scriptblock]::Create((irm $Srv/install.ps1))) $Parametros", 'exit $global:LASTEXITCODE') -join "`r`n"
  [IO.File]::WriteAllText($arq, $corpo, [Text.Encoding]::ASCII)
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $env:ComSpec; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $psi.Arguments = '/d /s /c ""{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "{1}" > "{2}" 2>&1"' -f $PsExe, "& ([scriptblock]::Create([IO.File]::ReadAllText('$arq')))", $script:SAIDA
  $p = [System.Diagnostics.Process]::Start($psi)
  if (-not $p.WaitForExit(600000)) { try { $p.Kill() } catch { }; $script:RC = -999 } else { $script:RC = $p.ExitCode }
}
function Braia([string]$Nome, [string]$Argumentos) {
  $script:SAIDA = Join-Path $T "saidas\$Nome.txt"
  $r = Executar $Bin $Argumentos 240
  [IO.File]::WriteAllText($script:SAIDA, $r.Saida + $r.Erro); $script:RC = $r.Codigo
}

$Guardar = Definir-Ambiente @{
  BRAIA_URL_BASE = "$Srv/releases/download"; BRAIA_MOTOR_BIN = $MotorCmd; BRAIA_ESPERA_INICIO = '60'
  GH_TOKEN = $null; GITHUB_TOKEN = $null; BRAIA_GITHUB_TOKEN = $null; BRAIA_MODO = $null; BRAIA_VERSAO = $null
  BRAIA_PORTA = $null; BRAIA_REPOSITORIO = $null; BRAIA_BASE = $null; BRAIA_SEM_PATH = $null; BRAIA_API_BASE = $null
  MOTOR_SIMULADO_FALHA = $null; PYTHON_DO_TESTE = $null
}

function Estado { return Json-Do-Braia $Bin 'servico estado --json' }
function Responde { $j = Estado; return [bool]($j -and $j.http -eq 200) }
function Pid-Do-Servico { try { return [int](Get-CimInstance Win32_Service -Filter "Name='$Servico'" -ErrorAction Stop).ProcessId } catch { return 0 } }
function Pid-Do-Supervisor { try { return [int]((Get-Content -LiteralPath (Join-Path $Base 'estado\execucao.json') -Raw | ConvertFrom-Json).pid) } catch { return 0 } }
function Servidores { return @(Get-CimInstance Win32_Process -Filter "Name like 'python%'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -like '*motor-simulado.py*' -and $_.CommandLine -like "*--port $PortaBraia*" }) }
function Um-Servidor { return @(Servidores).Count -eq 1 }
function Sem-Servidor { return @(Servidores).Count -eq 0 }
function Porta-Na-Config { try { return [int]((Get-Content -LiteralPath (Join-Path $Conf 'braia.json') -Raw | ConvertFrom-Json).porta) } catch { return 0 } }
function Marca-Da-Credencial { return Sha (Join-Path $Conf 'servidor.env') }
function Sem-Descarte { return @(Get-ChildItem -LiteralPath $Programas -Force -Filter 'braia.removendo-*' -ErrorAction SilentlyContinue).Count -eq 0 }

$PathAntes = Path-Do-Sistema
$Ocupante = $null
try {
  if (-not (Esperar 20 { $c = New-Object Net.Sockets.TcpClient; try { $c.Connect('127.0.0.1', $PortaSrv); $c.Connected } finally { $c.Close() } })) { Write-Host 'o servidor de testes nao subiu'; exit 2 }
  Write-Host "== bancada do modo servidor: windows-$Arq | atual $VAtual | anterior $VAnt | porta $PortaBraia | pasta $T"

  Write-Host '-- A. porta ocupada por outro programa: recusa sem alterar nada'
  $Ocupante = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), $PortaOcupada
  $Ocupante.Start()
  Instalar 'A-porta-ocupada' "-Modo servidor -Porta $PortaOcupada"
  Codigo 'porta de outro programa e recusada' 22
  Tem-Texto 'explica e manda escolher outra porta' 'ja esta em uso por outro programa nesta maquina; nada foi alterado'
  Nega 'nenhum servico foi registrado' { Servico-Existe }
  Nega 'nenhuma pasta de dados foi criada' { Test-Path -LiteralPath $Base }
  Confere 'o outro programa continua dono da porta dele' { $Ocupante.Server.IsBound }
  Instalar 'A-limpar' '-Modo servidor -Desinstalar -ApagarDados'
  Codigo 'remover o executavel deixado pela tentativa' 0
  if (Esperar 30 { -not (Test-Path -LiteralPath $Prog) -and (Sem-Descarte) }) { Ok 'nada ficou na pasta de programas' } else { Nok 'nada ficou na pasta de programas' }
  $Ocupante.Stop(); $Ocupante = $null

  Write-Host '-- B. instalacao limpa pelo comando de uma linha'
  Instalar 'B-instalar' "-Modo servidor -Porta $PortaBraia"
  Codigo '& ([scriptblock]::Create((irm ...))) -Modo servidor instala e inicia o servico' 0
  Tem-Texto 'o resumo informa versao e modo' "Braia $VAtual  |  modo servidor (servico do sistema)"
  Tem-Texto 'o resumo informa que iniciou com sucesso' 'iniciou com sucesso ..... SIM'
  Tem-Texto 'o resumo ensina a consultar o servico' 'Como consultar e operar:'
  Tem-Texto 'o resumo avisa que o motor e de teste' 'motor de TESTE'
  Confere 'o servico responde (estado --json: http 200)' { Responde }
  Confere 'a porta pedida ficou na configuracao' { (Porta-Na-Config) -eq $PortaBraia }
  $qc = (Executar $Sc "qc $Servico" 30).Saida
  Confere 'o servico inicia com a maquina (AUTO_START)' { $qc -match 'AUTO_START' }
  Confere 'o servico roda na conta propria, sem privilegio de administrador' { $qc -match 'NT SERVICE\\Braia' }
  Confere 'ha um unico servidor em execucao' { Um-Servidor }
  Confere 'a pasta do programa entrou no PATH do sistema' { (Path-Do-Sistema) -like "*$Prog\bin*" }
  $HEnv = Marca-Da-Credencial

  Write-Host '-- C. independe de sessao de login'
  Confere 'o processo do servico roda na sessao 0 (sem area de trabalho de ninguem)' { (Get-Process -Id (Pid-Do-Servico)).SessionId -eq 0 }
  Confere 'os processos do motor tambem estao na sessao 0' { @(Servidores | Where-Object { $_.SessionId -ne 0 }).Count -eq 0 }
  Confere 'reinicio em falha configurado (acoes de falha com 5000 ms)' { (Executar $Sc "qfailure $Servico" 30).Saida -match '5000' }

  Write-Host '-- D. reinicio em falha'
  $S1 = Pid-Do-Supervisor
  Stop-Process -Id $S1 -Force
  if (Esperar 150 { $n = Pid-Do-Supervisor; $n -ne 0 -and $n -ne $S1 -and (Responde) }) { Ok 'depois de encerrado a forca o servico voltou sozinho e responde (PID novo)' } else { Nok 'depois de encerrado a forca o servico voltou sozinho' "PID antes $S1, agora $(Pid-Do-Supervisor)" }
  Confere 'continua havendo um unico servidor' { Um-Servidor }

  Write-Host '-- E. operar o servico'
  Braia 'E-reiniciar' 'servico reiniciar'; Codigo 'servico reiniciar' 0
  Braia 'E-parar' 'servico parar'; Codigo 'servico parar' 0
  if (Esperar 30 { Sem-Servidor }) { Ok 'parado: nenhum servidor em execucao' } else { Nok 'parado: nenhum servidor em execucao' }
  Nega 'parado: estado nao declara resposta' { Responde }
  Braia 'E-iniciar' 'servico iniciar'; Codigo 'servico iniciar' 0
  Confere 'responde de novo' { Responde }
  Braia 'E-registros' 'servico registros 20'; Codigo 'servico registros' 0

  Write-Host '-- F. reinstalar sem repetir as opcoes preserva a configuracao'
  Instalar 'F-reinstalar' '-Modo servidor'
  Codigo 'reinstalar a mesma versao' 0
  Tem-Texto 'reconhece a instalacao existente' "instalacao existente .... versao $VAtual"
  Confere 'a porta escolhida antes foi preservada' { (Porta-Na-Config) -eq $PortaBraia }
  Confere 'a credencial de acesso foi preservada' { (Marca-Da-Credencial) -eq $HEnv }
  Confere 'nunca ha dois servicos nem dois servidores' { Um-Servidor }
  Confere 'responde' { Responde }

  Write-Host '-- G. versao explicita e volta'
  $PG = Pid-Do-Servico
  Instalar 'G-anterior' "-Modo servidor -Versao $VAnt"
  Codigo "instalar a versao $VAnt por cima" 0
  Confere "o servico agora roda a $VAnt" { (Estado).versao -eq $VAnt }
  Confere 'o servico foi reiniciado para a troca de versao (PID novo)' { $n = Pid-Do-Servico; $n -ne 0 -and $n -ne $PG }
  Instalar 'G-atual' '-Modo servidor'
  Codigo "atualizar para a $VAtual" 0
  Confere "o servico agora roda a $VAtual" { (Estado).versao -eq $VAtual }
  Confere 'a credencial de acesso foi preservada' { (Marca-Da-Credencial) -eq $HEnv }
  Confere 'um unico servidor depois das trocas' { Um-Servidor }

  Write-Host '-- H. falhas com o servico no ar preservam a instalacao'
  $PH = Pid-Do-Servico
  Instalar 'H-download' '-Modo servidor -Versao 9.9.9'
  Codigo 'versao que nao existe: falha de download' 30
  Instalar 'H-integridade' ('-Modo servidor -Sha256 ' + ('0' * 64))
  Codigo '-Sha256 divergente: falha de integridade' 31
  Confere 'o servico nem foi reiniciado (mesmo PID)' { (Pid-Do-Servico) -eq $PH }
  Confere 'responde' { Responde }

  Write-Host '-- I. credenciais fora das telas e dos registros'
  $TokenSrv = ''
  try { $TokenSrv = ((Get-Content -LiteralPath (Join-Path $Conf 'servidor.env') | Where-Object { $_ -like 'HERMES_DASHBOARD_SESSION_TOKEN=*' } | Select-Object -First 1) -split '=', 2)[1].Trim().Trim('"') } catch { }
  Confere 'achei a credencial de acesso para a varredura' { $TokenSrv.Length -ge 20 }
  if ($TokenSrv.Length -ge 20) {
    $telas = @(Get-ChildItem -LiteralPath (Join-Path $T 'saidas') -File)
    $regs = @(Get-ChildItem -LiteralPath $Registros -File -Recurse -ErrorAction SilentlyContinue)
    Nega 'credencial ausente das telas' { @($telas | Select-String -SimpleMatch -Pattern $TokenSrv -List).Count -gt 0 }
    Nega 'credencial ausente dos registros do servico' { @($regs | Select-String -SimpleMatch -Pattern $TokenSrv -List).Count -gt 0 }
    Nega 'segredo impresso pelo motor nao chega ao registro' { @($regs | Select-String -SimpleMatch -Pattern 'SEGREDO-DE-TESTE' -List).Count -gt 0 }
  }
  $TokenSrv = ''

  Write-Host '-- J. desinstalar preservando dados, reinstalar e desinstalar apagando tudo'
  Instalar 'J-desinstalar' '-Modo servidor -Desinstalar'
  Codigo 'desinstalar preservando os dados' 0
  Nega 'servico removido' { Servico-Existe }
  if (Esperar 30 { -not (Test-Path -LiteralPath $Prog) -and (Sem-Descarte) }) { Ok 'programa removido' } else { Nok 'programa removido' }
  if (Esperar 30 { Sem-Servidor }) { Ok 'nenhum processo em execucao' } else { Nok 'nenhum processo em execucao' }
  Confere 'configuracao e credencial preservadas' { (Marca-Da-Credencial) -eq $HEnv }
  Instalar 'J-reinstalar' '-Modo servidor'
  Codigo 'reinstalar depois de desinstalar' 0
  Confere 'a reinstalacao aproveitou a porta' { (Porta-Na-Config) -eq $PortaBraia }
  Confere 'a reinstalacao aproveitou a credencial' { (Marca-Da-Credencial) -eq $HEnv }
  Confere 'responde' { Responde }
  Instalar 'J-apagar' '-Modo servidor -Desinstalar -ApagarDados'
  Codigo 'desinstalar apagando os dados' 0
  Nega 'servico removido' { Servico-Existe }
  Nega 'pasta de dados e de configuracao removida' { Test-Path -LiteralPath $Base }
  if (Esperar 30 { -not (Test-Path -LiteralPath $Prog) -and (Sem-Descarte) }) { Ok 'programa removido' } else { Nok 'programa removido' }
  Confere 'o PATH do sistema ficou exatamente como antes da bancada' { (Path-Do-Sistema) -ceq $PathAntes }
} catch {
  # Um erro inesperado da propria bancada nunca pode virar "tudo passou".
  Nok 'a bancada foi interrompida por um erro inesperado' ("$_" + ' | ' + $_.InvocationInfo.PositionMessage)
} finally {
  # Rede de seguranca: se a bancada parar no meio, a maquina nao fica com o servico de teste.
  if ($Ocupante) { try { $Ocupante.Stop() } catch { } }
  if (Servico-Existe) { [void](Executar $Sc "stop $Servico" 60); Start-Sleep -Seconds 5; [void](Executar $Sc "delete $Servico" 60) }
  foreach ($d in $Prog, $Base, $MotorDir) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } }
  if ((Path-Do-Sistema) -cne $PathAntes) {
    $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager\Environment', $true)
    try { $k.SetValue('Path', $PathAntes, $k.GetValueKind('Path')) } finally { $k.Close() }
    Write-Host 'aviso: o PATH do sistema foi devolvido ao valor original pela bancada'
  }
  if ($ProcSrv -and -not $ProcSrv.HasExited) { try { $ProcSrv.Kill() } catch { } }
  [void](Definir-Ambiente $Guardar)
}

Write-Host ''
Write-Host "== resultado: $($script:Passou) passaram, $($script:Falhou) falharam (modo servidor, windows-$Arq, atual $VAtual, anterior $VAnt)"
if ($script:Falhou -gt 0) {
  Write-Host 'falhas:'; foreach ($f in $script:Falhas) { Write-Host "  - $f" }
  Write-Host "saidas guardadas em $T\saidas"
  exit 1
}
exit 0
