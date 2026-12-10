#!/usr/bin/env bash
# Braia - instalacao em uma linha (Linux e macOS).
#
#   curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh | bash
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
#   curl -fsSL https://raw.githubusercontent.com/superbrainpericiaadm/braia/main/install.sh | bash -s -- --skip-setup
set -euo pipefail

# --- BEGIN GERADO por build/sincronizar-versao.py a partir do versao.json (nao editar a mao)
BRAIA_MOTOR="https://github.com/superbrainpericiaadm/braia-motor.git"
BRAIA_RAMO="grokbot/plano-unico-20261210"
BRAIA_COMMIT="27c0d2b8389b2d360017edf01a420db7f5e31f16"
# --- END GERADO

BRAIA_TMP=""
braia_limpar() { [ -z "$BRAIA_TMP" ] || rm -f "$BRAIA_TMP"; }

# Tudo dentro de uma funcao: no "curl | bash" o roteiro inteiro e lido antes de qualquer passo
# rodar, e uma queda de conexao no meio do download nao executa um roteiro pela metade.
braia_instalar() {
  local caminho origem
  caminho="${BRAIA_MOTOR#https://github.com/}"
  caminho="${caminho%.git}"
  origem="https://raw.githubusercontent.com/$caminho/$BRAIA_COMMIT/scripts/install.sh"

  command -v curl >/dev/null 2>&1 || { echo "Braia: falta o programa curl nesta maquina. Instale o curl e cole o comando de novo." >&2; exit 1; }
  BRAIA_TMP="$(mktemp "${TMPDIR:-/tmp}/braia-instalador.XXXXXX")"
  trap braia_limpar EXIT

  echo "Braia: baixando o instalador (Hermes Agent, copia da Super Brain, commit ${BRAIA_COMMIT:0:12})"
  if ! curl -fsSL "$origem" -o "$BRAIA_TMP"; then
    echo "Braia: nao foi possivel baixar o instalador de $origem" >&2
    echo "       Confira a internet desta maquina e cole o comando de novo." >&2
    exit 1
  fi
  if ! grep -q 'HERMES_REPO_URL' "$BRAIA_TMP"; then
    echo "Braia: o arquivo baixado de $origem nao e o instalador esperado. Nada foi instalado." >&2
    exit 1
  fi

  # O instalador original le o endereco do repositorio desta variavel. Sem ela, ele buscaria o
  # Hermes oficial.
  HERMES_REPO_URL="$BRAIA_MOTOR" bash "$BRAIA_TMP" --branch "$BRAIA_RAMO" --commit "$BRAIA_COMMIT" "$@"

  braia_travar "$@"
}

# Trava de atualizacao (Fase 7: A1, A5, A7 / C4): install-stamp.json commit-build, checkout so com o ramo
# da SuperBrain e updates.check: false. Quem atualiza a Braia e a SuperBrain, nunca o cliente.
braia_travar() {
  local home="${HERMES_HOME:-$HOME/.hermes}" dir="${HERMES_INSTALL_DIR:-}" py=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --dir) dir="${2:-}"; shift ;;
      --hermes-home|-HermesHome) home="${2:-}"; shift ;;
    esac
    shift
  done
  dir="${dir:-$home/hermes-agent}"
  for c in "$dir/venv/bin/python" "$dir/.venv/bin/python"; do [ -x "$c" ] && { py="$c"; break; }; done
  [ -n "$py" ] || py="$(command -v python3 || true)"
  if [ -z "$py" ] || [ ! -f "$dir/scripts/braia_travar_instalacao.py" ]; then
    echo "Braia: AVISO - trava de atualizacao nao aplicada (motor em $dir sem o roteiro da trava)." >&2
    return 0
  fi
  "$py" "$dir/scripts/braia_travar_instalacao.py" "$dir" "$home" "$BRAIA_RAMO" "$BRAIA_COMMIT"
}

braia_instalar "$@"
