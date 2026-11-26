# Braia de testes - compila o braia.exe com o PyInstaller oficial (Windows x64 ou ARM64 NATIVO).
# O PyInstaller nao faz compilacao cruzada: rode num Windows da MESMA arquitetura do alvo.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File build\compilar-windows.ps1 [-Python C:\...\python.exe]
#
# Ambiente isolado em %LOCALAPPDATA%\BRAIA-Build (fora do repositorio; nunca distribuido).
# Dependencias so do lock com hashes. Saida: saida\windows-<arq>\braia-<versao>-windows-<arq>.exe
param([string]$Python = (Get-Command python -ErrorAction Stop).Source)
$ErrorActionPreference = 'Stop'
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
$Raiz = Split-Path -Parent $Aqui
$Arq = if ((& $Python -c "import platform;print(platform.machine())") -eq 'ARM64') { 'arm64' } else { 'x64' }
$Lock = Join-Path $Aqui "requirements-build-windows-$Arq.lock"
if (-not (Test-Path $Lock)) { throw "Falta $Lock." }
$Base = Join-Path $env:LOCALAPPDATA 'BRAIA-Build'
$V = Join-Path $Base "braia-venv-$Arq"; $W = Join-Path $Base "braia-wheels-win-$Arq"; $Trab = Join-Path $Base "braia-trabalho-$Arq"
$Versao = (Get-Content (Join-Path $Raiz 'versao.json') -Raw -Encoding UTF8 | ConvertFrom-Json).braia
$Saida = Join-Path $Raiz "saida\windows-$Arq"
# Bancada de testes: BRAIA_VERSAO_DE_TESTE compila o mesmo codigo com outro numero, em pasta separada.
if ($env:BRAIA_VERSAO_DE_TESTE) { $Versao = $env:BRAIA_VERSAO_DE_TESTE; $Saida = Join-Path $Raiz "saida\teste-$Versao-windows-$Arq" }
$Nome = "braia-$Versao-windows-$Arq.exe"

if (-not (Test-Path "$V\Scripts\python.exe")) { & $Python -m venv $V; if ($LASTEXITCODE) { throw 'falha ao criar o ambiente isolado' } }
$py = "$V\Scripts\python.exe"
New-Item -ItemType Directory -Force $W | Out-Null
& $py -m pip download --disable-pip-version-check -q --require-hashes -d $W -r $Lock
if ($LASTEXITCODE) { throw 'falha ao baixar as dependencias de compilacao (hash nao confere ou sem rede)' }
& $py -m pip install --disable-pip-version-check -q --require-hashes --no-index --find-links $W -r $Lock
if ($LASTEXITCODE) { throw 'falha ao instalar as dependencias de compilacao' }

& $py (Join-Path $Aqui 'sincronizar-versao.py'); if ($LASTEXITCODE) { throw 'sincronizar-versao.py falhou' }
if (Test-Path $Trab) { Remove-Item -Recurse -Force $Trab }
if (Test-Path $Saida) { Remove-Item -Recurse -Force $Saida }
& $py -m PyInstaller --clean --noconfirm --log-level WARN --distpath $Saida --workpath $Trab (Join-Path $Aqui 'braia.spec')
if ($LASTEXITCODE) { throw 'PyInstaller falhou' }

Rename-Item (Join-Path $Saida 'braia.exe') $Nome
$exe = Join-Path $Saida $Nome
$info = & $exe versao --json | ConvertFrom-Json
if ($LASTEXITCODE -or $info.versao -ne $Versao -or $info.sistema -ne 'windows' -or $info.arquitetura -ne $Arq -or -not $info.congelado) {
  throw "o executavel gerado nao se identificou como esperado: $($info | ConvertTo-Json -Compress)"
}
$hash = (Get-FileHash $exe -Algorithm SHA256).Hash.ToLower()
"$hash  $Nome" | Set-Content (Join-Path $Saida 'SHA256SUMS.txt') -Encoding ascii
[ordered]@{
  componente = 'braia'; versao = $Versao; sistema = 'windows'; arquitetura = $Arq; arquivo = $Nome
  python = (& $py -c "import platform;print(platform.python_version())")
  pyinstaller = (& $py -m PyInstaller --version); modo = 'onefile'; upx = $false
  sha256 = $hash; tamanho = (Get-Item $exe).Length; compilado_utc = (Get-Date).ToUniversalTime().ToString('s') + 'Z'
  commit = $info.compilacao.commit; lock = Split-Path -Leaf $Lock
  assinatura = 'nao assinado (sem certificado de assinatura de codigo)'
} | ConvertTo-Json | Set-Content (Join-Path $Saida 'build-info.json') -Encoding ascii
"pronto: $exe ($hash)"
