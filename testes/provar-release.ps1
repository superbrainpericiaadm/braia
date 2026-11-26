<#
Prova do comando de uma linha do Windows, MODO LOCAL, com o MOTOR DE VERDADE, a partir da release
publicada no GitHub. E para uma maquina LIMPA e descartavel (um executor do GitHub Actions): instala
de verdade em %LOCALAPPDATA%\braia-testes e recusa rodar onde a Braia de testes ja exista.

  powershell -NoProfile -ExecutionPolicy Bypass -File testes\provar-release.ps1
             [-Repositorio org/repo] [-Ramo main] [-Porta 59240] [-EsperaMotor 2400] [-Pasta DIR] [-Privado] [-ComApp]

O que faz, nesta ordem:
  1. instala com o comando documentado do modo LOCAL (-Modo local; sem janela interativa nao ha como
     responder a pergunta LOCAL ou VPS), que baixa o executavel da release, confere o SHA-256, instala
     o motor, inicia a Braia em segundo plano, cria o atalho e termina sozinho;
  2. confere a tela, o estado, a porta, o atalho, o PATH e o que mudou no ambiente do usuario;
  3. encerra o processo da Braia a forca e confere que nada sobrou e que a queda ficou anotada;
  4. inicia de novo pelo que o atalho executa (braia abrir) e para com `braia parar`;
  5. reinstala sem iniciar e sem informar o modo (modo, configuracao e motor preservados);
  6. desinstala apagando os dados e confere que o atalho, o PATH e o ambiente voltaram ao que eram;
  7. procura a credencial de acesso nas telas e nos registros guardados.
-ComApp tambem instala e abre o aplicativo de mesa (a interface com a identidade Braia) e confere que
ele carregou a conexao desta instalacao. Sem a opcao, a prova e so do motor e do atalho.
-Privado usa o GitHub CLI autenticado (repositorio privado ou release em rascunho; a credencial vem
pelo ambiente, GH_TOKEN, e nunca vai para a linha de comando).
Saida: 0 se tudo passou | 1 se algo falhou | 2 se nao pode comecar.
#>
[CmdletBinding()]
param(
  [string]$Repositorio = 'superbrainpericiaadm/braia-testes',
  [string]$Ramo = 'main',
  [int]$Porta = 59240,
  [int]$EsperaMotor = 2400,
  [string]$Pasta,
  [switch]$Privado,
  [switch]$ComApp
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
if ($Repositorio -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' -or $Ramo -notmatch '^[A-Za-z0-9_./-]+$') { Write-Host 'repositorio ou ramo invalido'; exit 2 }
if (-not $Pasta) { $Pasta = Join-Path $env:TEMP ('braia-prova-' + [IO.Path]::GetRandomFileName().Replace('.', '')) }
New-Item -ItemType Directory -Force -Path $Pasta | Out-Null
$T = (Resolve-Path -LiteralPath $Pasta).Path
if ($T -match '\s') { Write-Host 'a pasta de trabalho nao pode ter espacos no caminho'; exit 2 }
$Telas = Join-Path $T 'telas'; $Filhos = Join-Path $T 'filhos'
foreach ($d in $Telas, $Filhos) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
$PsExe = (Get-Command powershell.exe).Source

$Base = Join-Path $env:LOCALAPPDATA 'braia-testes'
$Bin = Join-Path $Base 'bin\braia.exe'
$Conf = Join-Path $Base 'config'; $Registros = Join-Path $Base 'registros'
$MarcaPartida = Join-Path $Base 'estado\ultima-partida.json'
if (Test-Path -LiteralPath $Base) { Write-Host "esta maquina ja tem a Braia de testes em $Base; esta prova e so para maquina limpa"; exit 2 }
if ($Porta -ne 59240) { $env:BRAIA_PORTA = "$Porta" }
# O instalador tambem instala e abre o aplicativo de mesa. Sem -ComApp a prova e do motor e do atalho.
if (-not $ComApp) { $env:BRAIA_SEM_APP = '1' }
$Mesa = [Environment]::GetFolderPath('Desktop')
$Lnk = if ($Mesa) { Join-Path $Mesa 'Braia.lnk' } else { '' }
if ($Lnk -and (Test-Path -LiteralPath $Lnk)) { Write-Host "ja existe um atalho Braia em $Mesa; esta prova e so para maquina limpa"; exit 2 }

$Url = "https://raw.githubusercontent.com/$Repositorio/$Ramo/install.ps1"
if ($Privado) {
  $Obter = "(gh api -H 'Accept: application/vnd.github.raw' 'repos/$Repositorio/contents/install.ps1?ref=$Ramo' | Out-String)"
} else {
  $Obter = "(irm $Url)"
}
$LinhaColada = "& ([scriptblock]::Create($Obter)) -Modo local"

$script:Passou = 0; $script:Falhou = 0; $script:Falhas = @(); $script:NumFilho = 0; $script:SAIDA = ''
function Ok([string]$d) { $script:Passou++; Write-Host "PASSOU  $d" }
function Nok([string]$d, [string]$detalhe = '') { $script:Falhou++; $script:Falhas += $d; Write-Host "FALHOU  $d"; if ($detalhe) { Write-Host "        $detalhe" } }
# As conferencias rodam o bloco de quem chama DENTRO da funcao: os nomes internos sao proprios (__ok, __d, __c)
# para nunca esconder uma variavel usada no bloco. Um $r interno fez "braia parar terminou com codigo 0" falhar a toa.
function Confere([string]$__d, [scriptblock]$__c) { $__ok = $false; try { $__ok = [bool](& $__c) } catch { $__ok = $false }; if ($__ok) { Ok $__d } else { Nok $__d ("condicao: " + $__c.ToString().Trim()) } }
function Nega([string]$__d, [scriptblock]$__c) { $__ok = $true; try { $__ok = [bool](& $__c) } catch { $__ok = $false }; if ($__ok) { Nok $__d ("nao deveria: " + $__c.ToString().Trim()) } else { Ok $__d } }
function Texto-Em([string]$arquivo, [string]$trecho) { return [bool](Select-String -LiteralPath $arquivo -SimpleMatch -Pattern $trecho -Quiet -ErrorAction SilentlyContinue) }
function Tem-Texto([string]$d, [string]$trecho) { if (Texto-Em $script:SAIDA $trecho) { Ok $d } else { Nok $d "nao achei '$trecho' em $($script:SAIDA)" } }
function Esperar([int]$__segundos, [scriptblock]$__c) {
  $__fim = (Get-Date).AddSeconds($__segundos)
  while ((Get-Date) -lt $__fim) { $__ok = $false; try { $__ok = [bool](& $__c) } catch { $__ok = $false }; if ($__ok) { return $true }; Start-Sleep -Milliseconds 500 }
  return $false
}
function Sha([string]$arquivo) { return (Get-FileHash -LiteralPath $arquivo -Algorithm SHA256).Hash.ToLowerInvariant() }
function Executar([string]$Programa, [string]$Argumentos, [int]$LimiteS = 120) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $Programa; $psi.Arguments = $Argumentos; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $p = [System.Diagnostics.Process]::Start($psi)
  $saida = $p.StandardOutput.ReadToEndAsync(); $erro = $p.StandardError.ReadToEndAsync()
  if (-not $p.WaitForExit($LimiteS * 1000)) { try { $p.Kill() } catch { } }
  $p.WaitForExit()
  return @{ Codigo = $p.ExitCode; Saida = [string]$saida.Result; Erro = [string]$erro.Result }
}
function Estado {
  try {
    $r = Executar $Bin 'estado --json' 60
    $linha = @($r.Saida -split "`n" | Where-Object { $_.TrimStart().StartsWith('{') }) | Select-Object -Last 1
    if ($linha) { return ($linha | ConvertFrom-Json) }
  } catch { }
  return $null
}
function Responde { $j = Estado; return [bool]($j -and $j.http -eq 200) }
function Porta-Aberta { $c = New-Object Net.Sockets.TcpClient; try { $a = $c.BeginConnect('127.0.0.1', $Porta, $null, $null); $ok = $a.AsyncWaitHandle.WaitOne(800) -and $c.Connected; return [bool]$ok } catch { return $false } finally { $c.Close() } }
function Pid-Da-Braia { try { return [int]((Get-Content -LiteralPath (Join-Path $Base 'estado\execucao.json') -Raw | ConvertFrom-Json).pid) } catch { return 0 } }
function Processos-Da-Braia {
  # Tudo o que roda a partir da pasta da Braia: o proprio braia.exe e o motor instalado dentro dela.
  return @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($Base + '\', [StringComparison]::OrdinalIgnoreCase) })
}
function Iniciar-Filho([string]$Linha, [string]$Saida) {
  # Um PowerShell novo que executa a linha como se tivesse sido colada (sem arquivo de script).
  $script:NumFilho++
  $arq = Join-Path $Filhos ('{0:d2}.txt' -f $script:NumFilho)
  $corpo = @($Linha, 'Write-Host ("CONTINUOU-DEPOIS-DO-INSTALADOR codigo=" + $global:LASTEXITCODE)', 'exit $global:LASTEXITCODE') -join "`r`n"
  [IO.File]::WriteAllText($arq, $corpo, [Text.Encoding]::ASCII)
  $comando = "& ([scriptblock]::Create([IO.File]::ReadAllText('$arq')))"
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $env:ComSpec
  $psi.Arguments = '/d /s /c ""{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "{1}" > "{2}" 2>&1"' -f $PsExe, $comando, $Saida
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  return [System.Diagnostics.Process]::Start($psi)
}
function Iniciar-Braia([string]$Argumentos, [string]$Saida) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $env:ComSpec
  $psi.Arguments = '/d /s /c ""{0}" {1} > "{2}" 2>&1"' -f $Bin, $Argumentos, $Saida
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  return [System.Diagnostics.Process]::Start($psi)
}
function Ultima-Linha([string]$arquivo) {
  $l = @(Get-Content -LiteralPath $arquivo -Tail 3 -ErrorAction SilentlyContinue | Where-Object { $_.Trim() }) | Select-Object -Last 1
  if (-not $l) { return '' }
  $l = ($l -replace '[^\x20-\x7E]', '?').Trim()
  if ($l.Length -gt 110) { return $l.Substring(0, 110) } else { return $l }
}

# ------------------------------------------------------------------ retrato da maquina antes
function Ambiente-Do-Usuario {
  $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment')
  try {
    $t = @{}
    foreach ($n in $k.GetValueNames()) { $t[$n] = [string]$k.GetValue($n, '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) }
    return $t
  } finally { $k.Close() }
}
function Entradas-Do-Path([string]$p) { return @($p -split ';' | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }) }
function Inicio-Automatico {
  # Tudo o que faria algo iniciar sozinho: tarefas agendadas, servicos, chaves Run e a pasta Inicializar.
  $itens = @()
  $itens += @(Get-ScheduledTask -ErrorAction SilentlyContinue | ForEach-Object { 'tarefa:' + $_.TaskPath + $_.TaskName })
  $itens += @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | ForEach-Object { 'servico:' + $_.Name })
  foreach ($c in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce') {
    $v = Get-ItemProperty -Path $c -ErrorAction SilentlyContinue
    if ($v) { $itens += @($v.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object { "run:$c\$($_.Name)" }) }
  }
  foreach ($d in [Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('CommonStartup')) {
    if ($d -and (Test-Path -LiteralPath $d)) { $itens += @(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue | ForEach-Object { 'inicializar:' + $_.FullName }) }
  }
  return @($itens | Sort-Object -Unique)
}
function Pastas-Do-Perfil {
  $itens = @()
  foreach ($d in $env:LOCALAPPDATA, $env:APPDATA, $env:USERPROFILE, (Join-Path $env:USERPROFILE '.local'), (Join-Path $env:USERPROFILE '.cache')) {
    if ($d -and (Test-Path -LiteralPath $d)) { $itens += @(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) }
  }
  return @($itens | Sort-Object -Unique)
}
function Comando-Hermes-No-Path {
  $achados = @()
  $caminho = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
  foreach ($d in ($caminho -split ';' | Where-Object { $_ })) {
    foreach ($e in 'hermes.exe', 'hermes.cmd', 'hermes.bat', 'hermes.ps1') {
      $p = Join-Path ([Environment]::ExpandEnvironmentVariables($d)) $e
      if (Test-Path -LiteralPath $p -PathType Leaf) { $achados += $p }
    }
  }
  return @($achados | Sort-Object -Unique)
}

$AmbAntes = Ambiente-Do-Usuario
$PathAntes = [string]$AmbAntes['Path']
$AutoAntes = Inicio-Automatico
$PastasAntes = Pastas-Do-Perfil
$HermesAntes = Comando-Hermes-No-Path
$TokenSrv = ''
$Inicio = Get-Date

try {
  Write-Host "== prova com o motor real | $Repositorio ($Ramo) | porta $Porta | $(if ($Privado) { 'acesso pelo GitHub CLI' } else { 'endereco publico' }) | pasta $T"
  Write-Host "   comando: $LinhaColada"

  Write-Host '-- 1. o comando de uma linha (modo LOCAL) instala, inicia em segundo plano e termina sozinho (motor de verdade)'
  $script:SAIDA = Join-Path $Telas '01-instalar-e-iniciar.txt'
  $pInst = Iniciar-Filho $LinhaColada $script:SAIDA
  $fim = (Get-Date).AddSeconds($EsperaMotor); $proximo = (Get-Date).AddSeconds(30)
  while ((Get-Date) -lt $fim -and -not $pInst.HasExited) {
    if ((Get-Date) -ge $proximo) { Write-Host ("   ... {0,4} s  {1}" -f [int]((Get-Date) - $Inicio).TotalSeconds, (Ultima-Linha $script:SAIDA)); $proximo = (Get-Date).AddSeconds(30) }
    Start-Sleep -Seconds 2
  }
  $SegundosDoComando = [int]((Get-Date) - $Inicio).TotalSeconds
  if (-not $pInst.HasExited) { try { $pInst.Kill() } catch { }; Nok "o instalador terminou sozinho em $EsperaMotor s" "veja $($script:SAIDA)" }
  else { Confere "o instalador terminou sozinho com codigo 0 ($SegundosDoComando s do comando ate o fim)" { $pInst.ExitCode -eq 0 } }
  $subiu = (Test-Path -LiteralPath $MarcaPartida) -and (Porta-Aberta) -and (Responde)
  if ($subiu) { Ok "a Braia continua em execucao depois do instalador e responde em 127.0.0.1:$Porta" }
  else { Nok 'a Braia continua em execucao depois do instalador e responde' "veja $($script:SAIDA)" }
  Tem-Texto 'o instalador conferiu o SHA-256 do executavel' 'SHA-256 confere'
  Tem-Texto 'o instalador provou que o executavel roda nesta maquina' 'roda nesta maquina e se identifica como'
  Confere 'o instalador do motor foi conferido antes de rodar' { @(Get-ChildItem -LiteralPath $Registros -File -Recurse | Select-String -SimpleMatch -Pattern 'instalador conferido (sha256' -List).Count -gt 0 }
  Tem-Texto 'o resumo informa o modo LOCAL e que iniciou com sucesso' 'modo LOCAL | iniciou com sucesso: SIM'
  Tem-Texto 'a tela informa o endereco local' "http://127.0.0.1:$Porta, somente este computador"
  Tem-Texto 'a tela diz o que acontece com o computador desligado' 'com ele desligado ou suspenso, nada roda'
  Tem-Texto 'a tela separa a instalacao do motor da conexao do provedor de IA' 'provedor de IA: PENDENTE'
  Tem-Texto 'a sessao do PowerShell continua aberta depois do instalador' 'CONTINUOU-DEPOIS-DO-INSTALADOR codigo=0'
  if ($ComApp) {
    Tem-Texto 'a interface com a identidade Braia abriu e carregou a conexao desta instalacao' 'interface: ABERTA'
    Confere 'o aplicativo de mesa esta em execucao' { @(Get-Process -Name 'Braia' -ErrorAction SilentlyContinue).Count -ge 1 }
  }
  if (-not $subiu) { throw 'sem a Braia em execucao o resto da prova nao faz sentido' }

  Write-Host '-- 2. estado, porta, PATH e ambiente'
  $j = Estado
  Confere 'estado: em execucao, respondendo 200, motor instalado, sem inicio automatico' { $j.emExecucao -and $j.http -eq 200 -and $j.motorInstalado -and -not $j.inicioAutomatico -and $j.modo -eq 'local' }
  Confere 'o modo gravado e LOCAL' { (Executar $Bin 'modo' 60).Saida.Trim() -eq 'local' }
  Confere 'atalho "Braia" criado na area de trabalho de verdade' { $Lnk -and (Test-Path -LiteralPath $Lnk) }
  $atalho = $null; try { $atalho = (New-Object -ComObject WScript.Shell).CreateShortcut($Lnk) } catch { }
  Confere 'o atalho aponta para o braia.exe instalado, com o comando abrir, e usa o icone dele' { $atalho -and $atalho.TargetPath -ieq $Bin -and $atalho.Arguments -like 'abrir*' -and $atalho.IconLocation -like "$Bin,*" }
  $cron = Executar $Bin 'motor -- cron list' 240
  Write-Host ("        motor -- cron list: codigo {0} | {1}" -f $cron.Codigo, ((($cron.Saida + ' ' + $cron.Erro).Trim() -replace '\s+', ' ') -replace '[^\x20-\x7E]', '?'))
  Confere 'o agendador do motor de verdade responde sem provedor de IA (cron list)' { $cron.Codigo -eq 0 }
  $escutas = @(Get-NetTCPConnection -State Listen -LocalPort $Porta -ErrorAction SilentlyContinue)
  Write-Host ("        escutas na porta {0}: {1}" -f $Porta, (($escutas | ForEach-Object { $_.LocalAddress }) -join ', '))
  Confere 'a porta so escuta em 127.0.0.1' { $escutas.Count -ge 1 -and @($escutas | Where-Object { $_.LocalAddress -ne '127.0.0.1' }).Count -eq 0 }
  $v = Executar $Bin 'motor -- --version' 120
  $linhaVersao = @(($v.Saida + "`n" + $v.Erro) -split "`n" | Where-Object { $_.Trim() }) | Select-Object -First 1
  Write-Host "        motor: $(([string]$linhaVersao -replace '[^\x20-\x7E]', '?').Trim())"
  Confere 'o motor instalado e o Hermes Agent 0.21.7' { ($v.Saida + $v.Erro) -match '0\.21\.7' }
  $linhaEnv = @(Get-Content -LiteralPath (Join-Path $Conf 'servidor.env') -ErrorAction SilentlyContinue | Where-Object { $_ -like 'HERMES_DASHBOARD_SESSION_TOKEN=*' }) | Select-Object -First 1
  $TokenSrv = if ($linhaEnv) { ($linhaEnv -split '=', 2)[1].Trim('"') } else { '' }
  Confere 'a credencial de acesso foi gerada nesta maquina' { $TokenSrv.Length -ge 20 }
  function Sha-Se-Existe([string]$a) { if (Test-Path -LiteralPath $a) { return (Sha $a) } else { return 'ausente' } }
  $HEnv = Sha (Join-Path $Conf 'servidor.env'); $HConf = Sha-Se-Existe (Join-Path $Conf 'braia.json')     # braia.json so existe com porta escolhida
  try { $pagina = Invoke-WebRequest -Uri "http://127.0.0.1:$Porta/" -UseBasicParsing -TimeoutSec 30; Write-Host "        GET / -> $([int]$pagina.StatusCode) ($($pagina.Headers['Content-Type']), $($pagina.RawContentLength) bytes)" }
  catch { Write-Host "        GET / -> $($_.Exception.Message)" }

  # O motor registra a propria pasta no PATH do usuario na partida e a Braia a retira em seguida:
  # o que vale e o estado estavel, alguns segundos depois da primeira resposta.
  $PastaMotor = Join-Path $Base 'hermes'
  function Path-Limpo { return ([string](Ambiente-Do-Usuario)['Path']).IndexOf($PastaMotor, [StringComparison]::OrdinalIgnoreCase) -lt 0 }
  Start-Sleep -Seconds 20
  if (Esperar 30 { Path-Limpo }) { Ok 'a pasta do motor nao fica no PATH do usuario (20 s depois da partida)' } else { Nok 'a pasta do motor nao fica no PATH do usuario (20 s depois da partida)' }
  $AmbDepois = Ambiente-Do-Usuario
  $pathNovo = @(Entradas-Do-Path ([string]$AmbDepois['Path']) | Where-Object { (Entradas-Do-Path $PathAntes) -notcontains $_ })
  $pathSumiu = @(Entradas-Do-Path $PathAntes | Where-Object { (Entradas-Do-Path ([string]$AmbDepois['Path'])) -notcontains $_ })
  Write-Host "        PATH do usuario: acrescentado [$($pathNovo -join '; ')] | removido [$($pathSumiu -join '; ')]"
  Confere 'o PATH do usuario ganhou so a pasta bin da Braia' { $pathNovo.Count -eq 1 -and $pathNovo[0] -ieq (Join-Path $Base 'bin') -and $pathSumiu.Count -eq 0 }
  $varsNovas = @($AmbDepois.Keys | Where-Object { -not $AmbAntes.ContainsKey($_) })
  $varsMudadas = @($AmbAntes.Keys | Where-Object { $_ -ine 'Path' -and $AmbDepois.ContainsKey($_) -and $AmbDepois[$_] -cne $AmbAntes[$_] })
  Write-Host "        variaveis do usuario: novas [$($varsNovas -join ', ')] | alteradas [$($varsMudadas -join ', ')]"
  Confere 'nenhuma variavel de ambiente do usuario foi criada ou alterada (fora o PATH)' { $varsNovas.Count -eq 0 -and $varsMudadas.Count -eq 0 }
  $autoNovo = @(Inicio-Automatico | Where-Object { $AutoAntes -notcontains $_ })
  Write-Host "        inicio automatico novo: [$($autoNovo -join '; ')]"
  Confere 'nada foi registrado para iniciar sozinho (tarefa, servico, Run, Inicializar)' { $autoNovo.Count -eq 0 }
  $hermesNovo = @(Comando-Hermes-No-Path | Where-Object { $HermesAntes -notcontains $_ })
  Write-Host "        comando hermes novo no PATH: [$($hermesNovo -join '; ')]"
  Confere 'o motor nao publicou um comando hermes no PATH' { $hermesNovo.Count -eq 0 }

  Write-Host '-- 3. encerrar o processo a forca: nada sobra e a queda fica anotada'
  $pidBraia = Pid-Da-Braia
  Confere 'achei o processo da Braia' { $pidBraia -gt 0 -and (Get-Process -Id $pidBraia -ErrorAction SilentlyContinue) }
  if ($pidBraia -gt 0) { try { Stop-Process -Id $pidBraia -Force -ErrorAction Stop } catch { } }
  if (Esperar 60 { -not (Porta-Aberta) }) { Ok 'a porta fechou depois de encerrar o processo' } else { Nok 'a porta fechou depois de encerrar o processo' }
  if (Esperar 60 { @(Processos-Da-Braia).Count -eq 0 }) { Ok 'nao ficou processo da Braia nem do motor' }
  else { Nok 'nao ficou processo da Braia nem do motor' ((Processos-Da-Braia | ForEach-Object { "$($_.ProcessId) $($_.Name)" }) -join '; ') }
  $j = Estado
  Confere 'estado depois de encerrar: parada, motor instalado' { $j -and -not $j.emExecucao -and $j.motorInstalado }

  Write-Host '-- 4. o que o atalho executa inicia de novo, e braia parar encerra'
  $script:SAIDA = Join-Path $Telas '04-iniciar-de-novo.txt'
  $t0 = Get-Date
  $abrir = Executar $Bin 'abrir' 600
  [IO.File]::WriteAllText($script:SAIDA, $abrir.Saida + $abrir.Erro)
  # Sem o aplicativo de mesa (prova sem -ComApp) o `abrir` inicia o motor e avisa que falta a interface (codigo 11).
  Confere ("o comando do atalho terminou com o codigo esperado ({0} s)" -f [int]((Get-Date) - $t0).TotalSeconds) { if ($ComApp) { $abrir.Codigo -eq 0 } else { $abrir.Codigo -in 0, 11 } }
  if (Esperar 60 { Responde }) { Ok 'o motor voltou a responder pelo comando do atalho' } else { Nok 'o motor voltou a responder pelo comando do atalho' "veja $($script:SAIDA)" }
  Tem-Texto 'a segunda partida informa que o motor respondeu' 'motor respondendo ....... SIM'
  if ($ComApp) { Tem-Texto 'a interface abriu de novo pelo comando do atalho' 'interface ............... ABERTA' }
  Nega 'a segunda partida nao reinstala o motor' { Texto-Em $script:SAIDA 'instalando o motor' }
  $j = Estado
  Confere 'a queda brusca anterior ficou anotada no estado' { $j -and $j.ultimaQueda -and $j.ultimaQueda.detectadaEm }
  $rec = Executar $Bin 'recuperacao' 240
  Set-Content -LiteralPath (Join-Path $Telas '04a-recuperacao.txt') -Value ($rec.Saida + $rec.Erro) -Encoding utf8
  Confere "'braia recuperacao' termina com codigo 0 e explica a politica de retomada" { $rec.Codigo -eq 0 -and $rec.Saida -match 'NAO e repetida sozinha' }
  $tParar = Get-Date
  $parar = Executar $Bin 'parar' 120
  # A tela do parar fica guardada: na primeira prova ele saiu com codigo diferente de zero e nao havia o que ler.
  $telaParar = "codigo: {0} (0x{0:X8}) em {1} s`r`n--- saida`r`n{2}`r`n--- erro`r`n{3}" -f $parar.Codigo, [int]((Get-Date) - $tParar).TotalSeconds, $parar.Saida, $parar.Erro
  Set-Content -LiteralPath (Join-Path $Telas '04b-parar.txt') -Value $telaParar -Encoding utf8
  Write-Host ("        braia parar: codigo {0} (0x{0:X8}) em {1} s | saida: {2} | erro: {3}" -f $parar.Codigo, [int]((Get-Date) - $tParar).TotalSeconds, ($parar.Saida.Trim() -replace '\s+', ' '), (($parar.Erro.Trim() -replace '\s+', ' ') -replace '[^\x20-\x7E]', '?'))
  Confere 'braia parar terminou com codigo 0' { $parar.Codigo -eq 0 }
  if (Esperar 60 { -not (Porta-Aberta) }) { Ok 'a porta fechou depois do braia parar' } else { Nok 'a porta fechou depois do braia parar' }
  if (Esperar 30 { @(Processos-Da-Braia).Count -eq 0 }) { Ok 'nao ficou processo depois do braia parar' }
  else { Nok 'nao ficou processo depois do braia parar' ((Processos-Da-Braia | ForEach-Object { "$($_.ProcessId) $($_.Name)" }) -join '; ') }
  if ($ComApp) { foreach ($x in @(Get-Process -Name 'Braia' -ErrorAction SilentlyContinue)) { try { Stop-Process -Id $x.Id -Force -ErrorAction SilentlyContinue } catch { } } }

  Confere 'depois da segunda partida a pasta do motor continua fora do PATH do usuario' { Path-Limpo }

  Write-Host '-- 5. reinstalar sem iniciar e sem informar o modo preserva o modo, a configuracao e o motor'
  $script:SAIDA = Join-Path $Telas '05-reinstalar.txt'
  $p = Iniciar-Filho "& ([scriptblock]::Create($Obter)) -NaoIniciar" $script:SAIDA
  if (-not $p.WaitForExit(300000)) { try { $p.Kill() } catch { }; Nok 'a reinstalacao terminou em 5 minutos' } else { Confere 'a reinstalacao terminou com codigo 0' { $p.ExitCode -eq 0 } }
  Tem-Texto 'reconhece a instalacao existente' 'instalacao existente'
  Tem-Texto 'manteve o modo LOCAL sem perguntar' 'modo LOCAL | NAO iniciada'
  Confere 'a credencial de acesso nao mudou' { (Sha (Join-Path $Conf 'servidor.env')) -eq $HEnv }
  Confere 'a configuracao nao mudou' { (Sha-Se-Existe (Join-Path $Conf 'braia.json')) -eq $HConf }
  $j = Estado
  Confere 'o motor continua instalado e a Braia nao foi iniciada' { $j -and $j.motorInstalado -and -not $j.emExecucao }
  Confere 'o PATH do usuario nao ganhou entrada repetida' { @(Entradas-Do-Path ([string](Ambiente-Do-Usuario)['Path']) | Where-Object { $_ -ieq (Join-Path $Base 'bin') }).Count -eq 1 }

  # Copia dos registros para a varredura e para o artefato, antes de apagar a instalacao.
  if (Test-Path -LiteralPath $Registros) { Copy-Item -LiteralPath $Registros -Destination (Join-Path $Telas 'registros') -Recurse -Force -ErrorAction SilentlyContinue }
  $tamanho = [Math]::Round(((Get-ChildItem -LiteralPath $Base -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1GB), 2)
  Write-Host "        tamanho da instalacao: $tamanho GB em $Base"

  Write-Host '-- 6. desinstalar apagando os dados'
  $script:SAIDA = Join-Path $Telas '06-desinstalar.txt'
  $p = Iniciar-Filho "& ([scriptblock]::Create($Obter)) -Desinstalar -ApagarDados" $script:SAIDA
  if (-not $p.WaitForExit(600000)) { try { $p.Kill() } catch { }; Nok 'a desinstalacao terminou em 10 minutos' } else { Confere 'a desinstalacao terminou com codigo 0' { $p.ExitCode -eq 0 } }
  Confere 'a pasta da Braia foi removida' { -not (Test-Path -LiteralPath $Base) }
  Nega 'o atalho da area de trabalho saiu' { $Lnk -and (Test-Path -LiteralPath $Lnk) }
  if (Test-Path -LiteralPath $Base) {
    # O que sobrou, para achar a causa: quantos arquivos, quantos somente leitura e os maiores.
    $resto = @(Get-ChildItem -LiteralPath $Base -Recurse -File -Force -ErrorAction SilentlyContinue)
    $so = @($resto | Where-Object { $_.IsReadOnly })
    Write-Host ("        sobraram {0} arquivos ({1} MB); somente leitura: {2} ({3} MB)" -f $resto.Count, [int](($resto | Measure-Object Length -Sum).Sum / 1MB), $so.Count, [int](($so | Measure-Object Length -Sum).Sum / 1MB))
    foreach ($f in ($resto | Sort-Object Length -Descending | Select-Object -First 8)) {
      Write-Host ("          {0,5} MB  {1}{2}" -f [int]($f.Length / 1MB), $f.FullName.Substring($Base.Length + 1), $(if ($f.IsReadOnly) { '  [somente leitura]' } else { '' }))
    }
  }
  if (Esperar 30 { @(Get-ChildItem -LiteralPath (Split-Path -Parent $Base) -Force -Filter 'braia-testes.removendo-*' -ErrorAction SilentlyContinue).Count -eq 0 }) { Ok 'a pasta de descarte do executavel em uso sumiu' } else { Nok 'a pasta de descarte do executavel em uso sumiu' }
  $AmbFim = Ambiente-Do-Usuario
  Confere 'o PATH do usuario voltou exatamente ao que era' { ([string]$AmbFim['Path']) -ceq $PathAntes }
  Confere 'o ambiente do usuario voltou ao que era' { @($AmbFim.Keys | Where-Object { -not $AmbAntes.ContainsKey($_) }).Count -eq 0 -and @($AmbAntes.Keys | Where-Object { $AmbFim[$_] -cne $AmbAntes[$_] }).Count -eq 0 }
  Confere 'nada ficou registrado para iniciar sozinho' { @(Inicio-Automatico | Where-Object { $AutoAntes -notcontains $_ }).Count -eq 0 }
  $sobras = @(Pastas-Do-Perfil | Where-Object { $PastasAntes -notcontains $_ -and -not $_.StartsWith($T, [StringComparison]::OrdinalIgnoreCase) })
  Write-Host '        o que ficou no perfil do usuario fora da pasta da Braia (informativo):'
  if ($sobras.Count -eq 0) { Write-Host '          nada' }
  foreach ($s in $sobras) {
    $mb = [int](((Get-ChildItem -LiteralPath $s -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum) / 1MB)
    Write-Host "          $s ($mb MB)"
  }
} catch {
  Nok 'a prova foi ate o fim' ([string]$_.Exception.Message)
} finally {
  # Nunca deixar a Braia rodando nem a instalacao para tras, mesmo se a prova parou no meio.
  if (Test-Path -LiteralPath $Bin) { try { [void](Executar $Bin 'parar' 120) } catch { } }
  foreach ($x in Processos-Da-Braia) { try { Stop-Process -Id $x.ProcessId -Force -ErrorAction SilentlyContinue } catch { } }
  if ((Test-Path -LiteralPath $Registros) -and -not (Test-Path -LiteralPath (Join-Path $Telas 'registros'))) { Copy-Item -LiteralPath $Registros -Destination (Join-Path $Telas 'registros') -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host '-- 7. credenciais fora das telas e dos registros'
$arquivos = @(Get-ChildItem -LiteralPath $Telas -File -Recurse -ErrorAction SilentlyContinue)
$segredos = @($TokenSrv, $env:GH_TOKEN, $env:GITHUB_TOKEN, $env:BRAIA_GITHUB_TOKEN | Where-Object { $_ -and $_.Length -ge 20 })
if ($segredos.Count -eq 0) { Nok 'havia credencial para procurar nas telas' 'a Braia nao chegou a gerar a credencial de acesso' }
else {
  $vazou = @()
  foreach ($a in $arquivos) { foreach ($s in $segredos) { if (Select-String -LiteralPath $a.FullName -SimpleMatch -Pattern $s -Quiet -ErrorAction SilentlyContinue) { $vazou += $a.FullName } } }
  $vazou = @($vazou | Sort-Object -Unique)
  foreach ($a in $vazou) { Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue }      # nao vai para o artefato
  if ($vazou.Count -eq 0) { Ok "nenhuma credencial em $($arquivos.Count) arquivos de tela e de registro" }
  else { Nok 'nenhuma credencial nas telas e nos registros' ("achada em (arquivos apagados): " + (($vazou | ForEach-Object { Split-Path -Leaf $_ }) -join ', ')) }
}

Write-Host ''
Write-Host ("== resultado: {0} passaram, {1} falharam (windows, modo local, motor real, {2} s)" -f $script:Passou, $script:Falhou, [int]((Get-Date) - $Inicio).TotalSeconds)
foreach ($f in $script:Falhas) { Write-Host "   falhou: $f" }
Write-Host "   telas e registros: $Telas"
if ($script:Falhou -gt 0) { exit 1 }
exit 0
