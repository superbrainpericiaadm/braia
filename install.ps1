# Braia - instalacao em uma linha (Windows).
#
#   irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1 | iex
#
# Este arquivo so chama o instalador ORIGINAL do Hermes Agent, sem alteracao, a partir da copia
# da Super Brain (braia-motor), travada no commit abaixo. O processo e o do Hermes; a unica
# diferenca e a identidade da Braia, que ja vem no motor. Nada e baixado do repositorio oficial
# do Hermes: versao nova so chega quando a Super Brain troca o commit, depois de testar.
#
# O comando instalado e o mesmo do Hermes: hermes. Para o aplicativo de mesa (janela e motor
# juntos), baixe o instalador em https://github.com/superbrainpericiaadm/braia/releases
#
# As opcoes do instalador original valem aqui e sao repassadas como vierem, por exemplo:
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.ps1))) -NonInteractive
#
# Escrito so com ASCII para rodar igual no Windows PowerShell 5.1 e no PowerShell 7.

# --- BEGIN GERADO por build/sincronizar-versao.py a partir do versao.json (nao editar a mao)
$BraiaMotor = 'https://github.com/superbrainpericiaadm/braia-motor.git'
$BraiaRamo = 'braia-0.21.4'
$BraiaCommit = 'd14ee09faa0765fd51aee7647a3f5aee1ca5038e'
# --- END GERADO

& {
  $ErrorActionPreference = 'Stop'
  $caminho = ($BraiaMotor -replace '^https://github\.com/', '') -replace '\.git$', ''
  $origem = "https://raw.githubusercontent.com/$caminho/$BraiaCommit/scripts/install.ps1"
  try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}

  Write-Host "Braia: baixando o instalador (Hermes Agent, copia da Super Brain, commit $($BraiaCommit.Substring(0, 12)))"
  try {
    $texto = [string](Invoke-RestMethod -Uri $origem -UseBasicParsing)
  } catch {
    Write-Host "Braia: nao foi possivel baixar o instalador de $origem" -ForegroundColor Red
    Write-Host "       motivo: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host '       Confira a internet desta maquina e cole o comando de novo.' -ForegroundColor Red
    return
  }
  if ($texto.Length -lt 1000 -or $texto -notmatch 'HERMES_REPO_URL') {
    Write-Host "Braia: o arquivo baixado de $origem nao e o instalador esperado. Nada foi instalado." -ForegroundColor Red
    return
  }

  # O instalador original le o endereco do repositorio desta variavel. Sem ela, ele buscaria o
  # Hermes oficial. O valor anterior da sessao volta ao final.
  $anterior = $env:HERMES_REPO_URL
  $env:HERMES_REPO_URL = $BraiaMotor
  try {
    & ([scriptblock]::Create($texto)) -Branch $BraiaRamo -Commit $BraiaCommit @args
  } finally {
    $env:HERMES_REPO_URL = $anterior
  }
} @args
