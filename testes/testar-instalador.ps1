# Bancada de testes do install.ps1 (Windows): servidor HTTPS local no lugar do GitHub e motor
# simulado no lugar do motor de verdade. Tudo acontece dentro de uma pasta de trabalho (BRAIA_BASE
# proprio); so o modo local e exercitado, SEM administrador. O modo vps (Windows Service) so entra
# na parte que nao exige elevacao: a recusa clara quando falta o administrador.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File testes\testar-instalador.ps1 `
#       -Atual saida\windows-x64\braia-0.3.0-windows-x64.exe `
#       -Anterior saida\teste-0.2.9-windows-x64\braia-0.2.9-windows-x64.exe [-Pasta DIR] [-ComPath]
#
# A "versao anterior" e o mesmo codigo compilado com BRAIA_VERSAO_DE_TESTE (ver build\compilar-windows.ps1).
# -ComPath tambem exercita a entrada no PATH do usuario (registro) e confere que ela sai sem deixar
# diferenca; sem a opcao, o PATH do usuario nao e tocado (todas as instalacoes usam -SemPath).
# Saida: uma linha por verificacao (PASSOU/FALHOU) e o total. Codigo 0 so se todas passarem.
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$Atual,
  [Parameter(Mandatory = $true)][string]$Anterior,
  [string]$Pasta,
  [int]$PortaSrv = 59443,
  [int]$PortaBraia = 59265,
  [string]$Python,
  [switch]$ComPath
)
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$Aqui = $PSScriptRoot
$Raiz = Split-Path -Parent $Aqui
$Atual = (Resolve-Path -LiteralPath $Atual).Path
$Anterior = (Resolve-Path -LiteralPath $Anterior).Path
if (-not $Pasta) { $Pasta = Join-Path $env:TEMP ('braia-bancada-' + [IO.Path]::GetRandomFileName().Replace('.', '')) }
New-Item -ItemType Directory -Force -Path $Pasta | Out-Null
$T = (Resolve-Path -LiteralPath $Pasta).Path
if ($T -match '\s' -or $Raiz -match '\s') { Write-Host 'a pasta de trabalho e a pasta do repositorio nao podem ter espacos no caminho'; exit 2 }
$PsExe = (Get-Command powershell.exe).Source
$script:Passou = 0; $script:Falhou = 0; $script:Falhas = @(); $script:Pulados = @(); $script:NumFilho = 0
$script:RC = 0; $script:SAIDA = ''

function Ok([string]$d) { $script:Passou++; Write-Host "PASSOU  $d" }
function Nok([string]$d, [string]$detalhe = '') { $script:Falhou++; $script:Falhas += $d; Write-Host "FALHOU  $d"; if ($detalhe) { Write-Host "        $detalhe" } }
function Pulado([string]$d, [string]$motivo) { $script:Pulados += "$d ($motivo)"; Write-Host "PULADO  $d - $motivo" }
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

function Executar([string]$Programa, [string]$Argumentos, [int]$LimiteS = 120) {
  # Programa nativo com a saida capturada, sem passar pelas armadilhas de redirecionamento do PowerShell 5.1.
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

# ------------------------------------------------------------------ versoes e ferramentas
$iAtual = Json-Do-Braia $Atual 'versao --json'; $iAnt = Json-Do-Braia $Anterior 'versao --json'
if (-not $iAtual -or -not $iAnt -or $iAtual.versao -eq $iAnt.versao) { Write-Host 'os dois executaveis precisam responder e ter versoes diferentes'; exit 2 }
$VAtual = $iAtual.versao; $VAnt = $iAnt.versao; $Arq = $iAtual.arquitetura
if (-not $Python) { $Python = (Executar (Get-Command python.exe).Source '-c "import sys; print(getattr(sys, ''_base_executable'', sys.executable))"').Saida.Trim() }
if (-not (Test-Path -LiteralPath $Python)) { Write-Host 'nao achei o Python para o servidor e o motor de teste (use -Python)'; exit 2 }
$OpenSsl = $null
foreach ($c in @((Get-Command openssl.exe -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source), "$env:ProgramFiles\Git\usr\bin\openssl.exe", "$env:ProgramFiles\Git\mingw64\bin\openssl.exe")) {
  if ($c -and (Test-Path -LiteralPath $c)) { $OpenSsl = $c; break }
}
if (-not $OpenSsl) { Write-Host 'nao achei o openssl (vem com o Git para Windows) para gerar o certificado de teste'; exit 2 }

# ------------------------------------------------------------------ releases de mentira
$R = Join-Path $T 'releases'
if (Test-Path -LiteralPath $R) { Remove-Item -LiteralPath $R -Recurse -Force }
foreach ($d in $R, (Join-Path $T 'saidas'), (Join-Path $T 'filhos')) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
function Escrever-Somas([string]$d) {
  $linhas = @(Get-ChildItem -LiteralPath $d -File -Filter 'braia-*' | ForEach-Object { '{0}  {1}' -f (Sha $_.FullName), $_.Name })
  [IO.File]::WriteAllText((Join-Path $d 'SHA256SUMS.txt'), (($linhas -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
}
function Publicar([string]$Tag, [string]$Origem, [string]$Nome) {
  $d = Join-Path $R $Tag; New-Item -ItemType Directory -Force -Path $d | Out-Null
  Copy-Item -LiteralPath $Origem -Destination (Join-Path $d $Nome) -Force
  Escrever-Somas $d
}
$NAtual = "braia-$VAtual-windows-$Arq.exe"; $NAnt = "braia-$VAnt-windows-$Arq.exe"
Publicar "v$VAtual" $Atual $NAtual
Publicar "v$VAnt" $Anterior $NAnt; [IO.File]::WriteAllText((Join-Path $R "v$VAnt\.rascunho"), '')                 # rascunho: so com credencial
Publicar 'v7.7.7' $Atual "braia-7.7.7-windows-$Arq.exe"                                                                 # adulterado depois da soma
$f = [IO.File]::Open((Join-Path $R "v7.7.7\braia-7.7.7-windows-$Arq.exe"), 'Append'); $f.WriteByte(120); $f.Close()
New-Item -ItemType Directory -Force -Path (Join-Path $R 'v7.7.8') | Out-Null
[IO.File]::WriteAllText((Join-Path $R 'v7.7.8\SHA256SUMS.txt'), ("0" * 64 + "  braia-7.7.8-outrosistema-$Arq`n"))
$lixo = New-Object byte[] 4096; (New-Object Random).NextBytes($lixo); [IO.File]::WriteAllBytes((Join-Path $T 'lixo.bin'), $lixo)
Publicar 'v7.7.9' (Join-Path $T 'lixo.bin') "braia-7.7.9-windows-$Arq.exe"                                             # nao e um executavel
Publicar 'v7.8.0' $Atual "braia-7.8.0-windows-$Arq.exe"                                                                 # roda, mas e outra versao

# ------------------------------------------------------------------ certificado, credencial e servidor de teste
$Cert = Join-Path $T 'cert.pem'; $Chave = Join-Path $T 'chave.pem'; $Cnf = Join-Path $T 'openssl.cnf'
[IO.File]::WriteAllText($Cnf, "[req]`ndistinguished_name=dn`nx509_extensions=ext`nprompt=no`n[dn]`nCN=127.0.0.1`n[ext]`nsubjectAltName=IP:127.0.0.1`n")
$g = Executar $OpenSsl "req -x509 -newkey rsa:2048 -nodes -keyout `"$Chave`" -out `"$Cert`" -days 2 -config `"$Cnf`""
if ($g.Codigo -ne 0 -or -not (Test-Path -LiteralPath $Cert)) { Write-Host "falha ao gerar o certificado de teste: $($g.Erro)"; exit 2 }
$Digital = (New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 $Cert).Thumbprint
$bytes = New-Object byte[] 12; (New-Object Security.Cryptography.RNGCryptoServiceProvider).GetBytes($bytes)
$TokenTeste = 'credencial-de-teste-' + (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
[IO.File]::WriteAllText((Join-Path $T 'token.txt'), "$TokenTeste`n")
$Pedidos = Join-Path $T 'pedidos.log'; [IO.File]::WriteAllText($Pedidos, '')
$Srv = "https://127.0.0.1:$PortaSrv"
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Python; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
$psi.Arguments = "`"$Aqui\servidor-https-local.py`" --raiz `"$R`" --cert `"$Cert`" --chave `"$Chave`" --porta $PortaSrv --registro `"$Pedidos`" --token-arquivo `"$T\token.txt`" --instaladores `"$Raiz`""
$ProcSrv = [System.Diagnostics.Process]::Start($psi)

# Confianca no certificado de teste, valida so dentro de cada PowerShell filho (nada e instalado na maquina).
$Prelude = "Add-Type -TypeDefinition 'using System.Net; using System.Net.Security; using System.Security.Cryptography.X509Certificates; public static class BraiaTesteTls { public static string Digital; public static bool Validar(object s, X509Certificate c, X509Chain ch, SslPolicyErrors e) { if (e == SslPolicyErrors.None) return true; return c != null && new X509Certificate2(c).Thumbprint == Digital; } public static void Ligar(string d) { Digital = d; ServicePointManager.ServerCertificateValidationCallback = Validar; } }'; [BraiaTesteTls]::Ligar('$Digital')"

function Iniciar-Filho([string]$Linha, [string]$Saida, [switch]$ConsoleProprio) {
  # Um PowerShell novo que executa a linha como se tivesse sido colada (sem arquivo de script: $PSCommandPath vazio).
  $script:NumFilho++
  $arq = Join-Path $T ('filhos\{0:d2}.txt' -f $script:NumFilho)
  $corpo = @($Prelude, $Linha, 'Write-Host ("CONTINUOU-DEPOIS-DO-INSTALADOR codigo=" + $global:LASTEXITCODE)', 'exit $global:LASTEXITCODE') -join "`r`n"
  [IO.File]::WriteAllText($arq, $corpo, [Text.Encoding]::ASCII)
  $comando = "& ([scriptblock]::Create([IO.File]::ReadAllText('$arq')))"
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $env:ComSpec
  $psi.Arguments = '/d /s /c ""{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "{1}" > "{2}" 2>&1"' -f $PsExe, $comando, $Saida
  if ($ConsoleProprio) { $psi.UseShellExecute = $true; $psi.WindowStyle = 'Hidden' } else { $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true }
  return [System.Diagnostics.Process]::Start($psi)
}
function Instalar([string]$Nome, [string]$Parametros, [hashtable]$Amb = @{}) {
  $script:SAIDA = Join-Path $T "saidas\$Nome.txt"
  $antes = Definir-Ambiente $Amb
  try {
    $p = Iniciar-Filho "& ([scriptblock]::Create((irm $Srv/install.ps1))) $Parametros" $script:SAIDA
    if (-not $p.WaitForExit(300000)) { try { $p.Kill() } catch { }; $script:RC = -999 } else { $script:RC = $p.ExitCode }
  } finally { [void](Definir-Ambiente $antes) }
}

# ------------------------------------------------------------------ ambiente isolado
$Base = Join-Path $T 'base'
$Guardar = Definir-Ambiente @{
  BRAIA_BASE = $Base; BRAIA_URL_BASE = "$Srv/releases/download"; BRAIA_API_BASE = "$Srv/api"
  BRAIA_MOTOR_BIN = (Join-Path $Aqui 'motor-simulado.cmd'); PYTHON_DO_TESTE = $Python; BRAIA_ESPERA_INICIO = '20'
  GH_TOKEN = $null; GITHUB_TOKEN = $null; BRAIA_GITHUB_TOKEN = $null; BRAIA_VERSAO = $null
  BRAIA_PORTA = $null; BRAIA_REPOSITORIO = $null; MOTOR_SIMULADO_FALHA = $null; BRAIA_SEM_PATH = $null
  # As secoes 1 a 16 exercitam o modo local em primeiro plano (o comportamento ate a 0.3.x, hoje pedido com
  # -PrimeiroPlano); a secao 17 exercita o fluxo novo do computador do cliente.
  BRAIA_MODO = 'local'; BRAIA_PRIMEIRO_PLANO = '1'; BRAIA_NAO_INTERATIVO = $null; BRAIA_VPS = $null; BRAIA_SEM_APP = $null
  BRAIA_APP_EXE = $null; BRAIA_APP_DADOS = $null; BRAIA_ATALHOS_EM = $null
}
$Bin = Join-Path $Base 'bin\braia.exe'; $BinMarca = Join-Path $Base 'bin\braia-testes.exe'
$Conf = Join-Path $Base 'config'; $Registros = Join-Path $Base 'registros'
$MarcaPartida = Join-Path $Base 'estado\ultima-partida.json'

function Responde { $j = Json-Do-Braia $Bin 'estado --json'; return [bool]($j -and $j.http -eq 200) }
function Porta-Aberta([int]$p) { $c = New-Object Net.Sockets.TcpClient; try { $a = $c.BeginConnect('127.0.0.1', $p, $null, $null); $ok = $a.AsyncWaitHandle.WaitOne(800) -and $c.Connected; return [bool]$ok } catch { return $false } finally { $c.Close() } }
function Porta-Fechada { return -not (Porta-Aberta $PortaBraia) }
function Motores { return @(Get-CimInstance Win32_Process -Filter "Name like 'python%'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -like '*motor-simulado.py*' -and ($_.CommandLine -like "*--port $PortaBraia*" -or $_.CommandLine -like '*gateway run*') }) }
function Servidores { return @(Motores | Where-Object { $_.CommandLine -like "*--port $PortaBraia*" }) }
function Sem-Motor { return @(Motores).Count -eq 0 }
function Braias { return @(Get-Process -Name 'braia', 'braia-testes' -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($T, [StringComparison]::OrdinalIgnoreCase) }) }
function Pid-Da-Braia { try { return [int]((Get-Content -LiteralPath (Join-Path $Base 'estado\execucao.json') -Raw | ConvertFrom-Json).pid) } catch { return 0 } }
function Sem-Sobras { return @(Get-ChildItem -LiteralPath $Base -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '.baixando.*' -or $_.Name -eq '.instalando' }).Count -eq 0 }
function Path-Do-Usuario { $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment'); try { return [string]$k.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } finally { $k.Close() } }
function Encerrar-Tudo {
  if (Test-Path -LiteralPath $Bin) { [void](Executar $Bin 'parar' 60) }
  foreach ($p in Braias) { try { $p.Kill() } catch { } }
  foreach ($m in Motores) { try { Stop-Process -Id $m.ProcessId -Force -ErrorAction SilentlyContinue } catch { } }
}

$PathAntes = Path-Do-Usuario
try {
  if (-not (Esperar 20 { Porta-Aberta $PortaSrv })) { Write-Host 'o servidor de testes nao subiu'; exit 2 }
  Write-Host "== bancada: windows-$Arq | atual $VAtual | anterior $VAnt | pasta $T"

  Write-Host '-- 1. comando de uma linha, instalacao limpa'
  Instalar '01-uma-linha' '-NaoIniciar -SemPath'
  Codigo '& ([scriptblock]::Create((irm ...))) -NaoIniciar instala' 0
  Confere "executavel instalado em $Bin" { Test-Path -LiteralPath $Bin }
  Confere "o executavel instalado informa a versao $VAtual" { (Json-Do-Braia $Bin 'versao --json').versao -eq $VAtual }
  Confere 'comando braia-testes.exe publicado ao lado' { (Test-Path -LiteralPath $BinMarca) -and ((Sha $BinMarca) -eq (Sha $Bin)) }
  Tem-Texto 'o instalador conferiu o SHA-256' 'SHA-256 confere'
  Tem-Texto 'o resumo informa versao, modo e que nao iniciou' 'instalada | modo local | NAO iniciada'
  Tem-Texto 'a sessao do PowerShell continua aberta depois do instalador (sem exit)' 'CONTINUOU-DEPOIS-DO-INSTALADOR codigo=0'
  Confere 'nao sobrou pasta temporaria nem trava' { Sem-Sobras }
  Confere 'com -SemPath o PATH do usuario nao foi tocado' { (Path-Do-Usuario) -ceq $PathAntes }
  $HBin = Sha $Bin

  Write-Host '-- 2. reinstalacao da mesma versao'
  Instalar '02-reinstalar' '-NaoIniciar -SemPath'
  Codigo 'reinstalar a mesma versao' 0
  Tem-Texto 'reconhece que ja era o mesmo executavel' 'ja era este mesmo executavel'
  Tem-Texto 'informa a instalacao existente' "instalacao existente .... versao $VAtual"

  Write-Host '-- 3. modo local: irm | iex inicia em primeiro plano'
  $script:SAIDA = Join-Path $T 'saidas\03-iniciar.txt'
  # A forma colada de verdade nao aceita parametros: a porta e o "nao mexer no PATH" vem pelo ambiente.
  # Com uma credencial de download no ambiente, como na variante de repositorio privado: ela nao pode
  # chegar ao motor (conferido na secao 14).
  $antes = Definir-Ambiente @{ BRAIA_PORTA = "$PortaBraia"; BRAIA_SEM_PATH = $(if ($ComPath) { $null } else { '1' }); GH_TOKEN = $TokenTeste; MOTOR_SIMULADO_SUJA_PATH = '1' }
  $pInst = Iniciar-Filho "irm $Srv/install.ps1 | iex" $script:SAIDA -ConsoleProprio
  [void](Definir-Ambiente $antes)
  if (Esperar 90 { Responde }) { Ok "a Braia iniciou e responde em 127.0.0.1:$PortaBraia" } else { Nok 'a Braia iniciou e responde' "veja $($script:SAIDA)" }
  [void](Esperar 15 { Test-Path -LiteralPath $MarcaPartida })
  Tem-Texto 'a tela informa versao e modo' "Braia de testes $VAtual  |  modo local (primeiro plano)"
  Tem-Texto 'a tela informa que iniciou com sucesso' 'iniciou com sucesso ..... SIM'
  Tem-Texto 'a tela informa que o inicio automatico esta desativado' 'inicio automatico ....... desativado'
  Confere 'marca da ultima partida gravada' { (Get-Item -LiteralPath $MarcaPartida).Length -gt 0 }
  Confere 'a porta escolhida ficou na configuracao' { (Get-Content -LiteralPath (Join-Path $Conf 'braia.json') -Raw | ConvertFrom-Json).porta -eq $PortaBraia }
  $HEnv = Sha (Join-Path $Conf 'servidor.env'); $HConf = Sha (Join-Path $Conf 'braia.json')
  # O motor de verdade registra a propria pasta no INICIO do PATH do usuario na partida (visto na primeira
  # instalacao real: o comando `hermes` da pessoa passava a ser o do motor da Braia). O simulado faz o mesmo.
  $PastaMotor = Join-Path $Base 'hermes'
  Confere 'o motor registrou a propria pasta no PATH do usuario, como o motor real' { Esperar 20 { @(Get-ChildItem -LiteralPath $Registros -File -Recurse | Select-String -SimpleMatch -Pattern 'registrou a propria pasta no PATH do usuario' -List).Count -gt 0 } }
  if (Esperar 20 { (Path-Do-Usuario).IndexOf($PastaMotor, [StringComparison]::OrdinalIgnoreCase) -lt 0 }) { Ok 'a Braia retirou a pasta do motor do PATH do usuario' } else { Nok 'a Braia retirou a pasta do motor do PATH do usuario' (Path-Do-Usuario) }
  Confere 'a retirada ficou no registro da Braia' { Esperar 10 { @(Get-ChildItem -LiteralPath $Registros -File -Recurse | Select-String -SimpleMatch -Pattern 'a entrada foi retirada' -List).Count -gt 0 } }
  if (-not $ComPath) { Confere 'BRAIA_SEM_PATH=1: o PATH do usuario nao foi tocado pela forma colada' { (Path-Do-Usuario) -ceq $PathAntes } }

  Write-Host '-- 4. sem processos duplicados'
  Instalar '04-ja-rodando' "-Porta $PortaBraia -SemPath"
  Codigo 'instalar de novo com a Braia rodando nao falha' 0
  Tem-Texto 'avisa que ja esta em execucao e nao abre outra' 'JA ESTA em execucao'
  $script:SAIDA = Join-Path $T 'saidas\04-segunda.txt'
  $r = Executar $Bin "iniciar --porta $PortaBraia" 60; $script:RC = $r.Codigo; [IO.File]::WriteAllText($script:SAIDA, $r.Saida + $r.Erro)
  Codigo "um segundo 'braia iniciar' e recusado" 23
  Confere 'ha um unico servidor em execucao' { @(Servidores).Count -eq 1 }

  Write-Host '-- 5. fechar a janela interrompe a sessao'
  $alvo = Pid-Da-Braia
  $fechar = "Add-Type -Namespace W -Name K -MemberDefinition '[DllImport(\`"kernel32.dll\`")] public static extern bool FreeConsole(); [DllImport(\`"kernel32.dll\`")] public static extern bool AttachConsole(uint p); [DllImport(\`"kernel32.dll\`")] public static extern System.IntPtr GetConsoleWindow(); [DllImport(\`"user32.dll\`")] public static extern bool PostMessage(System.IntPtr h, uint m, System.IntPtr w, System.IntPtr l);'; [void][W.K]::FreeConsole(); if (-not [W.K]::AttachConsole($alvo)) { exit 3 }; `$h = [W.K]::GetConsoleWindow(); [void][W.K]::FreeConsole(); if (`$h -eq [IntPtr]::Zero) { exit 4 }; [void][W.K]::PostMessage(`$h, 0x10, [IntPtr]::Zero, [IntPtr]::Zero); exit 0"
  $rf = Executar $PsExe "-NoProfile -NonInteractive -Command `"$fechar`"" 60
  if ($rf.Codigo -eq 0) {
    if (Esperar 40 { (Porta-Fechada) -and @(Braias).Count -eq 0 }) { Ok 'fechar a janela do console encerra a Braia e fecha a porta' } else { Nok 'fechar a janela do console encerra a Braia' ("processos: " + ((Braias | ForEach-Object { $_.Id }) -join ' ')) }
    if (Esperar 15 { Sem-Motor }) { Ok 'servidor e agendador encerram junto com a janela' } else { Nok 'servidor e agendador encerram junto com a janela' ((Motores | ForEach-Object { $_.ProcessId }) -join ' ') }
  } else {
    Pulado 'fechar a janela do console' "nao foi possivel alcancar a janela por automacao (codigo $($rf.Codigo)); usando encerramento do processo"
    foreach ($p in Braias) { try { $p.Kill() } catch { } }
    if (Esperar 40 { (Porta-Fechada) -and (Sem-Motor) }) { Ok 'encerrar o processo fecha a porta e leva servidor e agendador junto' } else { Nok 'encerrar o processo fecha a porta e leva servidor e agendador junto' }
  }
  try { if (-not $pInst.WaitForExit(15000)) { $pInst.Kill() } } catch { }

  Write-Host '-- 6. o comando instalado volta a iniciar; parada pedida e queda brusca nao deixam sobras'
  $script:SAIDA = Join-Path $T 'saidas\06-comando.txt'
  $p6 = Iniciar-Filho "& '$Bin'" $script:SAIDA
  if (Esperar 60 { Responde }) { Ok "'braia' (comando instalado) iniciou de novo e responde" } else { Nok 'o comando instalado iniciou de novo' "veja $($script:SAIDA)" }
  Confere 'usou a porta guardada na configuracao' { (Json-Do-Braia $Bin 'estado --json').porta -eq $PortaBraia }
  $bruto = Pid-Da-Braia
  try { Stop-Process -Id $bruto -Force -ErrorAction Stop } catch { }
  if (Esperar 40 { (Porta-Fechada) -and (Sem-Motor) }) { Ok 'queda brusca (processo encerrado a forca): servidor e agendador morrem junto' } else { Nok 'queda brusca: servidor e agendador morrem junto' ((Motores | ForEach-Object { $_.ProcessId }) -join ' ') }
  [void](Esperar 15 { @(Braias).Count -eq 0 })
  Confere 'nenhum processo da Braia sobrou depois da queda brusca' { @(Braias).Count -eq 0 }
  $script:SAIDA = Join-Path $T 'saidas\06-instalador-e-parar.txt'
  $antes = Definir-Ambiente @{ BRAIA_PORTA = "$PortaBraia" }
  $p6b = Iniciar-Filho "& ([scriptblock]::Create((irm $Srv/install.ps1))) -SemPath" $script:SAIDA
  [void](Definir-Ambiente $antes)
  if (Esperar 60 { Responde }) { Ok 'inicia de novo depois da queda brusca (pelo instalador)' } else { Nok 'inicia de novo depois da queda brusca' "veja $($script:SAIDA)" }
  $r = Executar $Bin 'parar' 120; $script:RC = $r.Codigo
  Codigo "'braia parar' encerra" 0
  Confere 'porta fechada depois de parar' { Esperar 10 { Porta-Fechada } }
  Confere 'nenhum processo do motor sobrou' { Esperar 10 { Sem-Motor } }
  try { [void]$p6b.WaitForExit(30000) } catch { }
  Tem-Texto 'o instalador mostra o resumo final (iniciou: SIM)' 'iniciou com sucesso: SIM'
  Tem-Texto 'o resumo ensina o comando para iniciar de novo' 'Para iniciar de novo'
  Tem-Texto 'depois de encerrada a Braia, a sessao do PowerShell continua' 'CONTINUOU-DEPOIS-DO-INSTALADOR'

  Write-Host '-- 7. modo local nao liga inicio automatico'
  $run = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
  Confere 'nenhuma entrada de inicio (Run) do usuario aponta para a Braia de testes' { -not ($run -and (@($run.PSObject.Properties | Where-Object { "$($_.Value)" -like "*$Base*" -or "$($_.Value)" -like '*braia-testes*' }).Count -gt 0)) }
  Confere 'nenhum atalho na pasta Inicializar' { @(Get-ChildItem -LiteralPath ([Environment]::GetFolderPath('Startup')) -Filter '*braia-testes*' -ErrorAction SilentlyContinue).Count -eq 0 }
  Confere 'nenhuma tarefa agendada da Braia de testes' { -not ((Executar "$env:SystemRoot\System32\schtasks.exe" '/query /fo csv /nh' 120).Saida -match 'braia-testes|BraiaTestes') }
  $sc = Executar "$env:SystemRoot\System32\sc.exe" 'query BraiaTestes' 30
  if ($sc.Codigo -eq 1060) { Ok 'nenhum Windows Service criado pelo modo local' } else { Pulado 'nenhum Windows Service criado pelo modo local' 'ja existe um servico BraiaTestes nesta maquina (instalacao em modo servidor)' }
  Confere "'braia estado' declara inicio automatico desativado" { (Executar $Bin 'estado' 60).Saida -match 'inicio automatico \.+ desativado' }

  Write-Host '-- 8. versao explicita, por rascunho, com credencial (repositorio privado)'
  Instalar '08-rascunho-sem-credencial' "-Versao $VAnt -NaoIniciar -SemPath"
  Codigo 'rascunho sem credencial: falha de download' 30
  Tem-Texto 'explica o que conferir' 'rascunho so abre para quem tem acesso'
  Tem-Texto 'informa que a instalacao anterior foi preservada' 'nao foi alterada e continua valendo'
  Confere 'executavel instalado intacto' { (Sha $Bin) -eq $HBin }
  $amostra = Join-Path $T 'vazou.txt'; [IO.File]::WriteAllText($amostra, '')
  $vigia = Start-Job -ArgumentList $TokenTeste, $amostra -ScriptBlock {
    param($tok, $arq)
    while ($true) { Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($tok) } | ForEach-Object { Add-Content -LiteralPath $arq -Value $_.ProcessId }; Start-Sleep -Milliseconds 100 }
  }
  Start-Sleep -Seconds 2
  Instalar '08-com-credencial' "-Versao $VAnt -NaoIniciar -SemPath" @{ BRAIA_URL_BASE = $null; GH_TOKEN = $TokenTeste }
  Stop-Job $vigia; Remove-Job $vigia -Force
  Codigo "versao explicita ($VAnt) com credencial no ambiente" 0
  Confere "o executavel instalado agora informa $VAnt" { (Json-Do-Braia $Bin 'versao --json').versao -eq $VAnt }
  Confere 'a release (rascunho) foi lida pela API com credencial' { Texto-Em $Pedidos 'releases?per_page=100 200 auth=sim' }
  Confere 'o arquivo veio pela API com credencial' { [bool](Select-String -LiteralPath $Pedidos -Pattern '/releases/assets/\d+ 200 auth=sim' -Quiet) }
  Confere 'a credencial nao apareceu na linha de comando de nenhum processo' { (Get-Item -LiteralPath $amostra).Length -eq 0 }
  Nega 'a credencial nao apareceu na saida do instalador' { Texto-Em $script:SAIDA $TokenTeste }
  Confere 'a versao trocada fica guardada (bin\anterior)' { Test-Path -LiteralPath (Join-Path $Base 'bin\anterior\braia.exe') }

  Write-Host '-- 9. atualizacao preserva a configuracao'
  Instalar '09-atualizar' '-NaoIniciar -SemPath'
  Codigo "atualizar de $VAnt para $VAtual" 0
  Confere "o executavel instalado informa $VAtual" { (Json-Do-Braia $Bin 'versao --json').versao -eq $VAtual }
  Confere 'credencial de acesso preservada' { (Sha (Join-Path $Conf 'servidor.env')) -eq $HEnv }
  Confere 'configuracao preservada' { (Sha (Join-Path $Conf 'braia.json')) -eq $HConf }
  Confere 'braia-testes.exe acompanha a versao instalada' { (Sha $BinMarca) -eq (Sha $Bin) }
  $HBin = Sha $Bin

  Write-Host '-- 10. falha de download, de integridade e artefato incompativel preservam a instalacao'
  $intacto = { ((Sha $Bin) -eq $HBin) -and ((Json-Do-Braia $Bin 'versao --json').versao -eq $VAtual) -and (Sem-Sobras) }
  Instalar '10-versao-inexistente' '-Versao 9.9.9 -NaoIniciar -SemPath'
  Codigo 'versao que nao existe: falha de download' 30
  Tem-Texto 'erro claro de download' 'nao foi possivel baixar SHA256SUMS.txt (versao 9.9.9)'
  Confere 'instalacao anterior intacta apos falha de download' $intacto
  Instalar '10-integridade' '-Versao 7.7.7 -NaoIniciar -SemPath'
  Codigo 'arquivo adulterado: falha de integridade' 31
  Tem-Texto 'erro claro de integridade' 'NAO confere com o SHA-256 publicado na release'
  Confere 'instalacao anterior intacta apos falha de integridade' $intacto
  Instalar '10-sha-fixado' ('-Sha256 ' + ('0' * 64) + ' -NaoIniciar -SemPath')
  Codigo '-Sha256 diferente do arquivo: falha de integridade' 31
  Confere 'instalacao anterior intacta apos -Sha256 divergente' $intacto
  Instalar '10-sem-plataforma' '-Versao 7.7.8 -NaoIniciar -SemPath'
  Codigo 'release sem executavel para esta plataforma' 32
  Tem-Texto 'erro claro de plataforma indisponivel' "nao tem executavel para windows-$Arq"
  Instalar '10-nao-executa' '-Versao 7.7.9 -NaoIniciar -SemPath'
  Codigo 'arquivo que nao e executavel desta plataforma' 32
  Tem-Texto 'erro claro de artefato incompativel' 'nao roda nesta maquina ou nao e o esperado'
  Instalar '10-outra-versao' '-Versao 7.8.0 -NaoIniciar -SemPath'
  Codigo 'executavel que se identifica como outra versao' 32
  Confere 'instalacao anterior intacta apos artefatos incompativeis' $intacto

  Write-Host '-- 11. falha na partida devolve o executavel anterior'
  Instalar '11-preparo' "-Versao $VAnt -NaoIniciar -SemPath" @{ BRAIA_URL_BASE = $null; GH_TOKEN = $TokenTeste }
  Codigo "preparo: voltar para a versao $VAnt" 0
  Instalar '11-partida-falha' "-Porta $PortaBraia -SemPath" @{ MOTOR_SIMULADO_FALHA = 'cai' }
  Codigo 'a versao nova nao inicia: o instalador devolve o codigo do braia' 20
  Tem-Texto 'o resumo informa que NAO iniciou' 'iniciou com sucesso: NAO'
  Tem-Texto 'informa que o executavel anterior foi restaurado' 'foi restaurado e continua valendo'
  Confere "o executavel em uso voltou a ser o $VAnt" { (Json-Do-Braia $Bin 'versao --json').versao -eq $VAnt }
  Confere 'braia-testes.exe voltou junto' { (Sha $BinMarca) -eq (Sha $Bin) }
  if (Esperar 20 { (Porta-Fechada) -and (Sem-Motor) }) { Ok 'nada ficou em execucao apos a partida falha' } else { Nok 'nada ficou em execucao apos a partida falha' }
  Instalar '11-volta' '-NaoIniciar -SemPath'
  Codigo 'instalar de novo a versao atual depois da falha' 0

  Write-Host '-- 12. limites e uso'
  Instalar '12-http' '-NaoIniciar -SemPath' @{ BRAIA_URL_BASE = "http://127.0.0.1:$PortaSrv/releases/download" }
  Codigo 'endereco sem HTTPS e recusado' 2
  Tem-Texto 'explica a recusa' 'so HTTPS'
  Instalar '12-modo' '-Modo outro -SemPath'; Codigo 'modo invalido' 2
  Instalar '12-versao' '-Versao abc -SemPath'; Codigo 'versao invalida' 2
  $eAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  if ($eAdmin) { Pulado 'modo servidor sem elevacao e recusado' 'esta sessao e de administrador' } else {
    Instalar '12-servidor-sem-admin' '-Modo servidor -SemPath'
    Codigo 'modo servidor sem elevacao e recusado antes de qualquer mudanca' 10
    Tem-Texto 'avisa que precisa de administrador' 'precisa de elevacao'
    $arquivosDeProgramas = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
    Nega 'nada foi criado na pasta de programas do sistema' { Test-Path -LiteralPath (Join-Path $arquivosDeProgramas 'braia-testes') }
  }

  Write-Host "-- 13. outro 'braia' ja existente nao e substituido"
  $outro = Join-Path $T 'outro'; New-Item -ItemType Directory -Force -Path $outro | Out-Null
  [IO.File]::WriteAllText((Join-Path $outro 'braia.cmd'), "@echo outro-braia`r`n", [Text.Encoding]::ASCII)
  $base2 = Join-Path $T 'base2'
  Instalar '13-colisao' '-NaoIniciar -SemPath' @{ BRAIA_BASE = $base2; Path = "$outro;$env:Path" }
  Codigo "instala mesmo havendo outro 'braia' na maquina" 0
  Tem-Texto 'avisa que o outro foi mantido' 'ele foi mantido. O comando desta instalacao e: braia-testes'
  Confere 'o comando braia-testes funciona e se apresenta com esse nome' { (Executar (Join-Path $base2 'bin\braia-testes.exe') '--help' 60).Saida -match '  braia-testes iniciar' }
  Instalar '13-remover' '-Desinstalar -ApagarDados' @{ BRAIA_BASE = $base2 }
  Confere 'a segunda instalacao foi removida por inteiro' { Esperar 15 { -not (Test-Path -LiteralPath $base2) } }

  Write-Host '-- 17. computador do cliente: modo LOCAL em segundo plano, interface, atalho e parada'
  # Daqui em diante vale o fluxo novo (sem BRAIA_PRIMEIRO_PLANO): o instalador conclui com `braia concluir`.
  # Pasta propria; o aplicativo de mesa e o simulado (BRAIA_APP_EXE), que so adota a conexao e fica vivo.
  $Base3 = Join-Path $T 'base3'; $Bin3 = Join-Path $Base3 'bin\braia.exe'; $Mesa = Join-Path $T 'mesa'; $DadosApp = Join-Path $T 'dados-app'
  $Porta3 = $PortaBraia + 1
  function Servidores3 { return @(Get-CimInstance Win32_Process -Filter "Name like 'python%'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -like '*motor-simulado.py*' -and $_.CommandLine -like "*--port $Porta3*" }) }
  function Responde3 { $j = Json-Do-Braia $Bin3 'estado --json'; return [bool]($j -and $j.http -eq 200) }
  function Braia3([string]$Nome, [string]$Argumentos, [int]$LimiteS = 180) {
    $script:SAIDA = Join-Path $T "saidas\$Nome.txt"
    $r = Executar $Bin3 $Argumentos $LimiteS; $script:RC = $r.Codigo
    [IO.File]::WriteAllText($script:SAIDA, $r.Saida + $r.Erro)
  }
  $antesCliente = Definir-Ambiente @{
    BRAIA_BASE = $Base3; BRAIA_MODO = $null; BRAIA_PRIMEIRO_PLANO = $null; BRAIA_NAO_INTERATIVO = '1'; BRAIA_PORTA = $null
    BRAIA_APP_EXE = (Join-Path $Aqui 'app-simulado.cmd'); BRAIA_APP_DADOS = $DadosApp; BRAIA_ATALHOS_EM = $Mesa; APP_SIMULADO_SEGUNDOS = '900'
  }
  try {
    Instalar '17-sem-modo' '-SemPath'
    Codigo 'sem -Modo e sem janela interativa: erro de uso' 2
    Tem-Texto 'explica as opcoes de modo' 'falta escolher onde a Braia vai rodar'
    Instalar '17-vps-sem-destino' '-Modo vps -SemPath'
    Codigo 'modo vps sem destino e sem janela interativa: erro de uso' 2
    Tem-Texto 'pede o endereco do servidor e aponta o modo servidor' 'precisa do endereco SSH do SEU servidor'
    Instalar '17-vps-destino-invalido' "-Modo vps -Vps '-oProxyCommand=calc' -SemPath"
    Codigo 'destino que parece opcao do ssh e recusado' 2
    Instalar '17-vps-em-outro-modo' '-Modo local -Vps usuario@exemplo.invalid -SemPath'
    Codigo '-Vps fora do modo vps e recusado' 2
    Nega 'nada foi instalado pelos erros de uso' { Test-Path -LiteralPath $Bin3 }

    Instalar '17-local' "-Modo local -Porta $Porta3 -SemPath"
    Codigo 'modo LOCAL: o instalador termina sozinho, com o motor em segundo plano' 0
    Tem-Texto 'o resumo informa modo, partida e interface' 'modo LOCAL | iniciou com sucesso: SIM | interface: ABERTA'
    Tem-Texto 'a sessao do PowerShell continua aberta depois do instalador' 'CONTINUOU-DEPOIS-DO-INSTALADOR codigo=0'
    Confere 'o motor continua em execucao depois que o instalador terminou' { Responde3 }
    Confere 'ha um unico servidor em execucao' { @(Servidores3).Count -eq 1 }
    Confere 'o modo ficou gravado' { (Executar $Bin3 'modo' 60).Saida.Trim() -eq 'local' }
    Confere 'a interface recebeu a conexao desta instalacao' { $j = Get-Content -LiteralPath (Join-Path $DadosApp 'connection.json') -Raw | ConvertFrom-Json; $j.mode -eq 'remote' -and $j.remote.url -eq "http://127.0.0.1:$Porta3" -and $j.remote.label -like 'Braia LOCAL*' }
    Confere 'a interface carregou a conexao (registro que so o aplicativo grava)' { (Get-Content -LiteralPath (Join-Path $DadosApp 'connections.json') -Raw) -match "127\.0\.0\.1:$Porta3" }
    $Lnk = Join-Path $Mesa 'Braia.lnk'
    Confere 'atalho "Braia" criado na area de trabalho' { Test-Path -LiteralPath $Lnk }
    $atalho = (New-Object -ComObject WScript.Shell).CreateShortcut($Lnk)
    # O alvo e braia.exe ou, quando ja ha outro 'braia' na maquina, braia-testes.exe: os dois ficam na pasta bin desta instalacao.
    Confere 'o atalho aponta para o comando desta instalacao, com o argumento abrir' { ((Split-Path -Parent $atalho.TargetPath) -ieq (Split-Path -Parent $Bin3)) -and ((Split-Path -Leaf $atalho.TargetPath) -match '^braia(-testes)?\.exe$') -and (Test-Path -LiteralPath $atalho.TargetPath) -and $atalho.Arguments -eq 'abrir' }
    Confere 'o atalho usa o icone do executavel da Braia' { $atalho.IconLocation -ieq "$($atalho.TargetPath),0" }
    Confere 'atalhos de parar e de estado no menu' { (Test-Path -LiteralPath (Join-Path $Mesa 'menu\Braia - Parar.lnk')) -and (Test-Path -LiteralPath (Join-Path $Mesa 'menu\Braia - Estado.lnk')) }

    Instalar '17-atualizar-sem-modo' '-SemPath'
    Codigo 'reinstalar sem -Modo e sem janela interativa mantem o modo instalado' 0
    Tem-Texto 'manteve o modo LOCAL' 'modo .................... LOCAL'
    Confere 'nao abriu um segundo servidor' { @(Servidores3).Count -eq 1 }

    Braia3 '17-parar' 'parar'
    Codigo "'braia parar' encerra o motor em segundo plano" 0
    Confere 'porta fechada depois de parar' { Esperar 10 { -not (Porta-Aberta $Porta3) } }
    Confere 'nenhum processo do motor sobrou' { Esperar 10 { @(Servidores3).Count -eq 0 } }
    Confere "'braia estado' informa que esta parada" { (Executar $Bin3 'estado' 60).Saida -match 'em execucao \.+ nao' }

    # O que o atalho faz: o alvo do .lnk com os argumentos do .lnk.
    $script:SAIDA = Join-Path $T 'saidas\17-atalho.txt'
    $r = Executar $atalho.TargetPath $atalho.Arguments 240; $script:RC = $r.Codigo; [IO.File]::WriteAllText($script:SAIDA, $r.Saida + $r.Erro)
    Codigo 'o atalho abre a Braia de novo depois de fechada (motor e interface)' 0
    Confere 'o motor voltou a responder pelo atalho' { Responde3 }
    Tem-Texto 'o atalho confirma a interface aberta' 'interface ............... ABERTA'
    $script:SAIDA = Join-Path $T 'saidas\17-atalho-2.txt'
    $r = Executar $atalho.TargetPath $atalho.Arguments 240; $script:RC = $r.Codigo; [IO.File]::WriteAllText($script:SAIDA, $r.Saida + $r.Erro)
    Codigo 'usar o atalho com tudo ja no ar nao falha' 0
    Confere 'e nao abre um segundo servidor' { @(Servidores3).Count -eq 1 }

    $bruto3 = 0; try { $bruto3 = [int]((Get-Content -LiteralPath (Join-Path $Base3 'estado\execucao.json') -Raw | ConvertFrom-Json).pid) } catch { }
    try { Stop-Process -Id $bruto3 -Force -ErrorAction Stop } catch { }
    if (Esperar 40 { -not (Porta-Aberta $Porta3) -and @(Servidores3).Count -eq 0 }) { Ok 'queda brusca do motor em segundo plano: servidor e agendador morrem junto' } else { Nok 'queda brusca do motor em segundo plano: servidor e agendador morrem junto' }
    Braia3 '17-apos-queda' 'abrir' 240
    Codigo 'abre de novo depois de uma queda brusca' 0
    Confere 'sem servidor duplicado depois da queda' { @(Servidores3).Count -eq 1 }
    Confere "'braia estado' informa que a sessao anterior nao encerrou normalmente" { (Executar $Bin3 'estado' 60).Saida -match 'ultima queda' }
    Confere "'braia recuperacao' explica o que acontece com o que estava em andamento" { (Executar $Bin3 'recuperacao' 60).Saida -match 'NAO e repetida sozinha' }
    Braia3 '17-parar-2' 'parar'
    Braia3 '17-apos-parada-limpa' 'abrir' 240
    Codigo 'abre de novo depois de uma parada normal' 0
    Nega 'depois de uma parada normal a marca de queda sai' { (Executar $Bin3 'estado' 60).Saida -match 'ultima queda' }

    $linha3 = @(Get-Content -LiteralPath (Join-Path $Base3 'config\servidor.env') | Where-Object { $_ -like 'HERMES_DASHBOARD_SESSION_TOKEN=*' }) | Select-Object -First 1
    $Token3 = if ($linha3) { ($linha3 -split '=', 2)[1].Trim('"') } else { '' }
    Confere 'achei a credencial de acesso desta instalacao para a varredura' { $Token3.Length -ge 20 }
    Nega 'credencial de acesso ausente das telas do fluxo novo' { @(Get-ChildItem -LiteralPath (Join-Path $T 'saidas') -File | Select-String -SimpleMatch -Pattern $Token3 -List).Count -gt 0 }
    Nega 'credencial de acesso ausente dos registros' { @(Get-ChildItem -LiteralPath (Join-Path $Base3 'registros') -File -Recurse | Select-String -SimpleMatch -Pattern $Token3 -List).Count -gt 0 }
    $run3 = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue
    Confere 'nenhuma entrada de inicio automatico criada pelo modo LOCAL' { -not ($run3 -and (@($run3.PSObject.Properties | Where-Object { "$($_.Value)" -like "*$Base3*" }).Count -gt 0)) }

    Instalar '17-desinstalar' '-Desinstalar -ApagarDados'
    Codigo 'desinstalar sem -Modo usa o modo instalado e apaga os dados' 0
    Confere 'motor encerrado pela desinstalacao' { Esperar 15 { @(Servidores3).Count -eq 0 } }
    Nega 'atalhos removidos' { (Test-Path -LiteralPath $Lnk) -or (Test-Path -LiteralPath (Join-Path $Mesa 'menu\Braia.lnk')) -or (Test-Path -LiteralPath (Join-Path $Mesa 'menu\Braia - Parar.lnk')) }
    Confere 'pasta de dados removida' { Esperar 20 { -not (Test-Path -LiteralPath $Base3) } }
    Nega 'dados do aplicativo removidos' { Test-Path -LiteralPath (Join-Path $DadosApp 'connection.json') }
  } finally {
    try { New-Item -ItemType Directory -Force -Path $DadosApp | Out-Null; [IO.File]::WriteAllText((Join-Path $DadosApp 'app-simulado.fechar'), '') } catch { }
    if (Test-Path -LiteralPath $Bin3) { [void](Executar $Bin3 'parar' 60) }
    foreach ($m in @(Get-CimInstance Win32_Process -Filter "Name like 'python%'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and ($_.CommandLine -like '*app-simulado.py*' -or ($_.CommandLine -like '*motor-simulado.py*' -and $_.CommandLine -like "*--port $Porta3*")) })) { try { Stop-Process -Id $m.ProcessId -Force -ErrorAction SilentlyContinue } catch { } }
    [void](Definir-Ambiente $antesCliente)
  }

  Write-Host '-- 14. credenciais fora das telas e dos registros; so os enderecos esperados'
  $linhaEnv = @(Get-Content -LiteralPath (Join-Path $Conf 'servidor.env') | Where-Object { $_ -like 'HERMES_DASHBOARD_SESSION_TOKEN=*' }) | Select-Object -First 1
  $TokenSrv = if ($linhaEnv) { ($linhaEnv -split '=', 2)[1].Trim('"') } else { '' }
  Confere 'achei a credencial de acesso para a varredura' { $TokenSrv.Length -ge 20 }
  $telas = @(Get-ChildItem -LiteralPath (Join-Path $T 'saidas') -File)
  $regs = @(Get-ChildItem -LiteralPath $Registros -File -Recurse -ErrorAction SilentlyContinue)
  Nega 'credencial de acesso ausente das telas' { @($telas | Select-String -SimpleMatch -Pattern $TokenSrv -List).Count -gt 0 }
  Nega 'credencial de acesso ausente dos registros' { @($regs | Select-String -SimpleMatch -Pattern $TokenSrv -List).Count -gt 0 }
  Nega 'credencial de teste (GitHub) ausente das telas' { @($telas | Select-String -SimpleMatch -Pattern $TokenTeste -List).Count -gt 0 }
  Nega 'segredo impresso pelo motor nao chega ao registro' { @($regs | Select-String -SimpleMatch -Pattern 'SEGREDO-DE-TESTE' -List).Count -gt 0 }
  Confere 'o registro guarda a linha mascarada' { @($regs | Select-String -SimpleMatch -Pattern 'Bearer <oculto>' -List).Count -gt 0 }
  Confere 'o motor iniciou sem a credencial de download no ambiente' { @($regs | Select-String -SimpleMatch -Pattern 'credencial do GitHub no ambiente: nao' -List).Count -gt 0 }
  Nega 'nenhuma partida do motor recebeu a credencial de download' { @($regs | Select-String -SimpleMatch -Pattern 'credencial do GitHub no ambiente: sim' -List).Count -gt 0 }
  $esperados = '^/(install\.ps1|releases/download/v[0-9.]+/(SHA256SUMS\.txt|braia-[0-9.]+-[a-z]+-[a-z0-9]+\.exe)|api/repos/[^/]+/[^/]+/releases(/tags/v[0-9.]+|/assets/[0-9]+|\?per_page=100))$'
  $caminhos = @(Get-Content -LiteralPath $Pedidos | ForEach-Object { ($_ -split ' ')[2] })
  $fora = @($caminhos | Where-Object { $_ -notmatch $esperados } | Sort-Object -Unique)
  if ($fora.Count -eq 0) { Ok "todos os $($caminhos.Count) pedidos foram aos enderecos esperados" } else { Nok 'pedidos fora do esperado' ($fora -join ' ') }
  $urls = @(Get-Content -LiteralPath (Join-Path $Raiz 'install.ps1') | Where-Object { $_ -notmatch '^\s*#' } | ForEach-Object { [regex]::Matches($_, 'https?://[A-Za-z0-9.-]+') | ForEach-Object { $_.Value } } | Sort-Object -Unique)
  # Fora do GitHub, o instalador so fala com a propria maquina (espera o servidor local para abrir o aplicativo de mesa).
  $urls = @($urls | Where-Object { $_ -ne 'http://127.0.0.1' })
  if (($urls -join ' ') -eq 'https://api.github.com https://github.com') { Ok 'o codigo do install.ps1 so cita github.com, api.github.com e a propria maquina' } else { Nok 'enderecos citados no install.ps1' ($urls -join ' ') }

  Write-Host '-- 15. desinstalacao'
  # Como o motor real (pacotes do Git), o simulado deixa arquivos somente leitura: um no programa do motor, outro nos dados.
  $SoLeituraPrograma = Join-Path $Base 'hermes\hermes-agent\.git\objects\pack\pack-simulado.pack'
  $SoLeituraDados = Join-Path $Base 'hermes\dados-simulados\somente-leitura.dat'
  Confere 'o motor deixou arquivos somente leitura, como os pacotes do Git do motor real' { (Get-Item -LiteralPath $SoLeituraPrograma -Force).IsReadOnly -and (Get-Item -LiteralPath $SoLeituraDados -Force).IsReadOnly }
  Instalar '15-desinstalar' '-Desinstalar'
  Codigo 'desinstalar preservando os dados' 0
  Nega 'executavel removido' { Test-Path -LiteralPath $Bin }
  Nega 'o programa do motor saiu inteiro, inclusive o arquivo somente leitura' { Test-Path -LiteralPath (Join-Path $Base 'hermes\hermes-agent') }
  Confere 'os dados do motor ficaram' { Test-Path -LiteralPath $SoLeituraDados }
  Confere 'configuracao e credencial preservadas' { (Sha (Join-Path $Conf 'servidor.env')) -eq $HEnv }
  Instalar '15-reinstalar' '-NaoIniciar -SemPath'
  Codigo 'reinstalar logo depois de desinstalar' 0
  Start-Sleep -Seconds 6       # a limpeza atrasada da desinstalacao nao pode atingir a reinstalacao
  Confere 'a reinstalacao continua inteira depois da limpeza atrasada' { (Test-Path -LiteralPath $Bin) -and ((Json-Do-Braia $Bin 'versao --json').versao -eq $VAtual) }
  Confere 'a reinstalacao aproveitou a credencial guardada' { (Sha (Join-Path $Conf 'servidor.env')) -eq $HEnv }
  Confere 'a pasta de descarte da desinstalacao sumiu' { Esperar 15 { @(Get-ChildItem -LiteralPath $T -Force -Filter 'braia-testes.removendo-*').Count -eq 0 } }

  if ($ComPath) {
    Write-Host '-- 16. entrada no PATH do usuario (registro): entra no fim e sai sem deixar diferenca'
    Instalar '16-com-path' '-NaoIniciar'
    Codigo 'instalar com o PATH do usuario' 0
    $pathComBraia = Path-Do-Usuario
    Confere 'a pasta bin entrou no FIM do PATH do usuario' { $pathComBraia.TrimEnd(';').EndsWith((Join-Path $Base 'bin'), [StringComparison]::OrdinalIgnoreCase) }
    Confere 'o restante do PATH ficou identico' { $pathComBraia.StartsWith($PathAntes.TrimEnd(';'), [StringComparison]::Ordinal) }
    Instalar '16-com-path-2' '-NaoIniciar'
    Confere 'reinstalar nao duplica a entrada' { (Path-Do-Usuario) -ceq $pathComBraia }
  } else {
    Pulado 'entrada no PATH do usuario' 'rode com -ComPath para exercitar o registro do PATH'
  }
  Instalar '15-apagar' '-Desinstalar -ApagarDados'
  Codigo 'desinstalar apagando os dados' 0
  Tem-Texto 'a desinstalacao informa que os dados foram removidos' 'dados removidos'
  Confere 'pasta de dados removida, inclusive o arquivo somente leitura' { Esperar 15 { -not (Test-Path -LiteralPath $Base) } }
  Confere 'a pasta de descarte tambem sumiu depois de apagar os dados' { Esperar 30 { @(Get-ChildItem -LiteralPath $T -Force -Filter 'braia-testes.removendo-*').Count -eq 0 } }
  Confere 'o PATH do usuario ficou exatamente como antes da bancada' { (Path-Do-Usuario) -ceq $PathAntes }
} catch {
  # Um erro inesperado da propria bancada nunca pode virar "tudo passou".
  Nok 'a bancada foi interrompida por um erro inesperado' ("$_" + ' | ' + $_.InvocationInfo.PositionMessage)
} finally {
  Encerrar-Tudo
  try { if ($ProcSrv -and -not $ProcSrv.HasExited) { $ProcSrv.Kill() } } catch { }
  # Rede de seguranca: se algo interrompeu a bancada no meio, o PATH do usuario volta ao valor original.
  if ((Path-Do-Usuario) -cne $PathAntes) {
    $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    try { $tipo = if ($k.GetValueNames() -contains 'Path') { $k.GetValueKind('Path') } else { [Microsoft.Win32.RegistryValueKind]::ExpandString }; $k.SetValue('Path', $PathAntes, $tipo) } finally { $k.Close() }
    Write-Host 'aviso: o PATH do usuario foi devolvido ao valor original pela bancada'
  }
  [void](Definir-Ambiente $Guardar)
}

Write-Host ''
Write-Host "== resultado: $($script:Passou) passaram, $($script:Falhou) falharam, $($script:Pulados.Count) pulados (windows-$Arq, atual $VAtual, anterior $VAnt)"
foreach ($p in $script:Pulados) { Write-Host "  pulado: $p" }
if ($script:Falhou -gt 0) { Write-Host 'falhas:'; foreach ($f in $script:Falhas) { Write-Host "  - $f" }; Write-Host "saidas guardadas em $T\saidas"; exit 1 }
exit 0
