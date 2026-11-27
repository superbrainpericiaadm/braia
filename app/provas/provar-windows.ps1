# Braia - prova de ABERTURA do aplicativo de mesa no Windows.
#
#   powershell -File app\provas\provar-windows.ps1 -Pacotes PASTA -Versao 0.3.0 -Arquitetura x64 -Saida PASTA
#
# Feita para o executor Windows do GitHub Actions (maquina descartavel). Instala com o
# instalador em modo silencioso (/S), confere que o aplicativo NAO abre sozinho nesse modo,
# confere o executavel, os atalhos e o registro de desinstalacao, abre o aplicativo, espera,
# confere que o processo continua vivo, guarda a imagem da tela e a pasta de dados criada, e
# por fim desinstala em modo silencioso.
#
# Confere tambem o NUCLEO da Braia: depois de aberto, a pasta do motor (%LOCALAPPDATA%\hermes-braia)
# precisa ter o SOUL.md que se apresenta como Braia e os cinco agentes de fabrica (Juliana,
# Fernanda, Paulo, Angelica e Davi) em skills\braia-base.
#
# E prova de ABERTURA, nao de uso: nenhum provedor de IA e configurado, entao nao ha conversa.
# Resultado em SAIDA\prova-windows-<arquitetura>.json. Termina com 1 se o aplicativo nao abrir
# ou se o nucleo da Braia nao estiver la.
# Escrito so com ASCII para rodar igual no Windows PowerShell 5.1 e no PowerShell 7.
param(
  [Parameter(Mandatory = $true)][string]$Pacotes,
  [Parameter(Mandatory = $true)][string]$Versao,
  [Parameter(Mandatory = $true)][string]$Arquitetura,
  [Parameter(Mandatory = $true)][string]$Saida,
  [int]$Espera = 25
)
$ErrorActionPreference = 'Stop'

New-Item -ItemType Directory -Force -Path $Saida | Out-Null
$Saida = (Resolve-Path $Saida).Path
$nomeInstalador = "Braia-$Versao-windows-$Arquitetura-instalador.exe"
$instalador = Join-Path (Resolve-Path $Pacotes).Path $nomeInstalador
if (-not (Test-Path $instalador)) { throw "Falta o instalador $instalador" }

$pastaApp = Join-Path $env:LOCALAPPDATA 'Programs\Braia'
$exe = Join-Path $pastaApp 'Braia.exe'
$so = (Get-CimInstance Win32_OperatingSystem)
$sistema = "$($so.Caption) $($so.Version) ($env:PROCESSOR_ARCHITECTURE)"
Write-Host "sistema: $sistema"

function Get-ProcessosBraia {
  @(Get-Process -Name 'Braia' -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path -like "$pastaApp\*" })
}

function Save-Tela([string]$arquivo) {
  try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $area = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $imagem = New-Object System.Drawing.Bitmap $area.Width, $area.Height
    $grafico = [System.Drawing.Graphics]::FromImage($imagem)
    $grafico.CopyFromScreen($area.Left, $area.Top, 0, 0, $imagem.Size)
    $imagem.Save($arquivo, [System.Drawing.Imaging.ImageFormat]::Png)
    $grafico.Dispose(); $imagem.Dispose()
    return "$($area.Width)x$($area.Height)"
  } catch {
    return "erro: $($_.Exception.Message)"
  }
}

function Get-Atalho([string]$caminho) {
  if (-not (Test-Path $caminho)) { return $null }
  $shell = New-Object -ComObject WScript.Shell
  $a = $shell.CreateShortcut($caminho)
  return [ordered]@{ arquivo = $caminho; alvo = $a.TargetPath; pasta_de_trabalho = $a.WorkingDirectory; icone = $a.IconLocation; descricao = $a.Description }
}

$r = [ordered]@{}
$r.assinatura_authenticode = [string](Get-AuthenticodeSignature $instalador).Status
$r.instalacao_anterior = (Test-Path $exe)
$dadosAntes = @(Get-ChildItem $env:APPDATA -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })

# ---- instalacao silenciosa -----------------------------------------------------------
Write-Host "== instalacao silenciosa: $nomeInstalador /S =="
$inicio = Get-Date
$p = Start-Process -FilePath $instalador -ArgumentList '/S' -PassThru
$null = $p.Handle
# O aplicativo completo leva o motor dentro (varios GB, dezenas de milhares de arquivos): a
# instalacao demora minutos. A cada minuto mostra o que ja foi gravado, para distinguir
# "demorado" de "travado" e para medir o tempo real que o cliente vai esperar.
$limiteSegundos = 2400
while (-not $p.WaitForExit(60000)) {
  $seg = [int]((Get-Date) - $inicio).TotalSeconds
  $n = 0; $mb = 0; $cpu = 0
  try {
    $itens = @(Get-ChildItem $pastaApp -Recurse -File -Force -ErrorAction SilentlyContinue)
    $n = $itens.Count
    if ($n -gt 0) { $mb = [int](($itens | Measure-Object Length -Sum).Sum / 1MB) }
    $cpu = [int](Get-Process -Id $p.Id -ErrorAction SilentlyContinue).TotalProcessorTime.TotalSeconds
  } catch {}
  Write-Host "  instalando ha ${seg}s | $n arquivos | $mb MB em $pastaApp | CPU do instalador: ${cpu}s"
  if ($seg -ge $limiteSegundos) { try { $p.Kill() } catch {}; throw 'O instalador nao terminou em 40 minutos' }
}
$r.instalador_codigo = $p.ExitCode
$r.instalador_segundos = [int]((Get-Date) - $inicio).TotalSeconds
Start-Sleep -Seconds 12
$r.abriu_sozinho_apos_S = ((Get-ProcessosBraia).Count -gt 0)
$r.executavel = $exe
$r.executavel_existe = (Test-Path $exe)
if ($r.executavel_existe) {
  $v = (Get-Item $exe).VersionInfo
  $r.executavel_versao = [ordered]@{ ProductName = $v.ProductName; FileDescription = $v.FileDescription; CompanyName = $v.CompanyName; ProductVersion = $v.ProductVersion; FileVersion = $v.FileVersion; LegalCopyright = $v.LegalCopyright }
  $r.executavel_assinatura = [string](Get-AuthenticodeSignature $exe).Status
}
$r.licenca_hermes = (Test-Path (Join-Path $pastaApp 'LICENSE.hermes-agent.txt'))
$r.atalho_area_de_trabalho = Get-Atalho (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Braia.lnk')
$r.atalho_menu_iniciar = Get-Atalho (Join-Path ([Environment]::GetFolderPath('Programs')) 'Braia.lnk')
$desinst = @(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like 'Braia*' })
if ($desinst.Count -gt 0) {
  $d = $desinst[0]
  $r.registro_de_desinstalacao = [ordered]@{ DisplayName = $d.DisplayName; DisplayVersion = $d.DisplayVersion; Publisher = $d.Publisher; InstallLocation = $d.InstallLocation; UninstallString = $d.UninstallString; QuietUninstallString = $d.QuietUninstallString }
}
Get-ChildItem $pastaApp -ErrorAction SilentlyContinue | Select-Object Name, Length | Format-Table -AutoSize | Out-String | Set-Content -Encoding ASCII (Join-Path $Saida 'pasta-de-instalacao.txt')
Write-Host "instalador terminou com codigo $($r.instalador_codigo) em $($r.instalador_segundos)s | abriu sozinho: $($r.abriu_sozinho_apos_S) | executavel: $($r.executavel_existe)"
Write-Host "atalho na area de trabalho: $($null -ne $r.atalho_area_de_trabalho) | atalho no menu Iniciar: $($null -ne $r.atalho_menu_iniciar)"

# ---- abertura ------------------------------------------------------------------------
$vivo = $false
$titulos = @()
$casaMotor = Join-Path $env:LOCALAPPDATA 'hermes-braia'
$agentes = @('agente-juliana-ops', 'agente-fernanda', 'agente-paulo-dev', 'agente-angelica', 'agente-davi-sdr')
$faltam = $agentes
$identidade = $false
$r.pasta_do_motor_ja_existia = (Test-Path $casaMotor)
if ($r.executavel_existe) {
  Write-Host "== abertura: $exe =="
  Start-Process -FilePath $exe
  Start-Sleep -Seconds $Espera
  $procs = Get-ProcessosBraia
  $vivo = ($procs.Count -gt 0)
  $titulos = @($procs | Where-Object { $_.MainWindowTitle } | ForEach-Object { $_.MainWindowTitle })
  $r.processos = $procs.Count
  # Aplicativo completo: o motor (Python) roda de dentro da pasta de instalacao. Registra o que
  # esta vivo ali, para saber se o motor subiu junto com a janela.
  $daPasta = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path -like "$pastaApp\*" })
  $r.processos_da_instalacao = (@($daPasta | Group-Object Name | ForEach-Object { "$($_.Name) x$($_.Count)" }) -join '; ')
  $r.motor_em_execucao = (@($daPasta | Where-Object { $_.Path -like '*agent-payload*' }).Count -gt 0)
  Write-Host "processos da instalacao: $($r.processos_da_instalacao) | motor em execucao: $($r.motor_em_execucao)"
  $r.tela = Save-Tela (Join-Path $Saida 'tela.png')

  # Nucleo da Braia: na primeira abertura o motor cria a pasta dele com o SOUL.md (quem ela e)
  # e copia as skills de fabrica (a equipe). A primeira partida do motor e lenta, por isso
  # espera ate 5 minutos; registra o que achou e guarda uma copia do SOUL.md.
  $arquivoSoul = Join-Path $casaMotor 'SOUL.md'
  $soul = ''
  for ($i = 0; $i -lt 60; $i++) {
    if (Test-Path $arquivoSoul) { try { $soul = [System.IO.File]::ReadAllText($arquivoSoul, [System.Text.Encoding]::UTF8) } catch { $soul = '' } }
    $faltam = @($agentes | Where-Object { -not (Test-Path (Join-Path $casaMotor "skills\braia-base\$_\SKILL.md")) })
    if (($soul -match 'Sou a Braia') -and ($faltam.Count -eq 0)) { break }
    Start-Sleep -Seconds 5
  }
  $r.pasta_do_motor = $casaMotor
  $r.soul_primeira_linha = ([string](($soul -split "`n")[0])).Trim()
  $identidade = (($soul -match 'Sou a Braia') -and ($soul -notmatch 'You are Hermes'))
  $r.agentes_de_fabrica = (@($agentes | Where-Object { $faltam -notcontains $_ }) -join '; ')
  $r.agentes_faltando = ($faltam -join '; ')
  if (Test-Path $arquivoSoul) { Copy-Item $arquivoSoul (Join-Path $Saida 'nucleo-SOUL.md') -Force }
  $nucleo = @("== $casaMotor")
  $nucleo += @(Get-ChildItem $casaMotor -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
  $nucleo += "== $casaMotor\skills\braia-base"
  $nucleo += @(Get-ChildItem (Join-Path $casaMotor 'skills\braia-base') -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
  $nucleo | Out-String | Set-Content -Encoding ASCII (Join-Path $Saida 'nucleo-braia.txt')
  Write-Host "nucleo: SOUL.md comeca com '$($r.soul_primeira_linha)' | identidade Braia: $identidade | agentes de fabrica: $($r.agentes_de_fabrica) | faltando: $($r.agentes_faltando)"
}
$r.identidade_braia = $identidade
$nucleoOk = ($identidade -and ($faltam.Count -eq 0))
$r.processo_vivo = $vivo
$r.janelas = ($titulos -join '; ')
$dadosDepois = @(Get-ChildItem $env:APPDATA -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
$novas = @($dadosDepois | Where-Object { $dadosAntes -notcontains $_ })
$r.pasta_de_dados_em_appdata = ($novas -join '; ')
$listagem = foreach ($n in $novas) { "== $env:APPDATA\$n"; Get-ChildItem (Join-Path $env:APPDATA $n) -ErrorAction SilentlyContinue | ForEach-Object { $_.Name } }
$listagem | Out-String | Set-Content -Encoding ASCII (Join-Path $Saida 'pasta-de-dados.txt')
Write-Host "processo vivo apos ${Espera}s: $vivo | janelas: $($r.janelas) | pasta de dados nova: $($r.pasta_de_dados_em_appdata) | tela: $($r.tela)"

# ---- encerramento e desinstalacao silenciosa -----------------------------------------
Get-ProcessosBraia | ForEach-Object { try { $_ | Stop-Process -Force } catch {} }
Start-Sleep -Seconds 3
$desinstalador = Join-Path $pastaApp 'Uninstall Braia.exe'
$r.desinstalador = $desinstalador
$r.desinstalador_existe = (Test-Path $desinstalador)
if ($r.desinstalador_existe) {
  Write-Host '== desinstalacao silenciosa =='
  $u = Start-Process -FilePath $desinstalador -ArgumentList '/S' -PassThru
  $null = $u.Handle
  $null = $u.WaitForExit(120000)
  # O desinstalador continua trabalhando depois de devolver o controle: apaga os arquivos e,
  # por ultimo, os atalhos. Espera os dois antes de registrar o resultado.
  $atalhoArea = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Braia.lnk'
  for ($i = 0; $i -lt 90 -and ((Test-Path $exe) -or (Test-Path $atalhoArea)); $i++) { Start-Sleep -Seconds 2 }
  $r.desinstalou = (-not (Test-Path $exe))
  $r.atalho_removido = (-not (Test-Path $atalhoArea))
  $r.pasta_de_instalacao_removida = (-not (Test-Path $pastaApp))
  $r.dados_preservados = (@($novas | Where-Object { Test-Path (Join-Path $env:APPDATA $_) }).Count -eq $novas.Count)
  Write-Host "desinstalou: $($r.desinstalou) | atalho removido: $($r.atalho_removido) | dados preservados: $($r.dados_preservados)"
}

# ---- resultado -----------------------------------------------------------------------
$ok = ($r.instalador_codigo -eq 0) -and $r.executavel_existe -and ($null -ne $r.atalho_area_de_trabalho) -and $vivo -and $nucleoOk
$resultado = 'falhou'
if ($ok) { $resultado = 'aprovado' }
$texto = "instalado com /S no $sistema (codigo $($r.instalador_codigo)); nao abriu sozinho apos a instalacao silenciosa: $(-not $r.abriu_sozinho_apos_S); executavel e atalho da area de trabalho presentes: $($r.executavel_existe -and ($null -ne $r.atalho_area_de_trabalho)); aberto pelo executavel; processo vivo apos ${Espera}s: $vivo; janelas: $($r.janelas); SOUL.md de fabrica se apresenta como Braia: $identidade; agentes de fabrica instalados: $($r.agentes_de_fabrica); faltando: $($r.agentes_faltando)"
$prova = [ordered]@{
  sistema = 'windows'
  arquitetura = $Arquitetura
  executor = $sistema
  provas = @([ordered]@{ arquivo = $nomeInstalador; resultado = $resultado; conferido = $texto; detalhes = $r })
}
$json = $prova | ConvertTo-Json -Depth 8
[System.IO.File]::WriteAllText((Join-Path $Saida "prova-windows-$Arquitetura.json"), $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Host $json

if (-not $ok) { Write-Host 'REPROVADO: o aplicativo nao passou na prova de abertura (ou veio sem o nucleo da Braia)'; exit 1 }
Write-Host 'APROVADO (abertura e nucleo da Braia): instalador'
