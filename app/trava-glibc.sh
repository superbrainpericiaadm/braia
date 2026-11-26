#!/usr/bin/env bash
# Braia de testes - trava de compatibilidade do pacote Linux com a glibc.
#
# Percorre todos os binarios (ELF) de uma pasta de aplicativo montada e informa a maior versao
# da glibc que cada um exige. Falha (codigo 6) se algum exigir mais que o alvo.
# Pega, ANTES de entregar, o defeito B-01 de 25/11/2026: modulo nativo compilado numa maquina
# nova demais, e o aplicativo nao abre no Ubuntu 22.04/24.04. E chamada por
# app/linux/empacotar-linux.sh logo depois do empacotamento.
#
#   bash app/trava-glibc.sh PASTA_MONTADA [glibc alvo]      (alvo padrao: 2.35, Ubuntu 22.04)
#
# So le arquivos; nao altera nada.
set -euo pipefail

[ "$#" -ge 1 ] || { echo "uso: bash trava-glibc.sh PASTA_MONTADA [glibc alvo]" >&2; exit 2; }
PASTA="$1"
ALVO="${2:-${GLIBC_ALVO:-2.35}}"
[ -d "$PASTA" ] || { echo "Pasta nao encontrada: $PASTA"; exit 2; }
command -v objdump >/dev/null || { echo "Falta o objdump (pacote binutils)."; exit 2; }

TOTAL=0; ACIMA=0; MAIOR=0
while IFS= read -r -d '' f; do
  [ "$(head -c 4 "$f" | tr -d '\0' | cut -c2-4)" = "ELF" ] || continue
  TOTAL=$((TOTAL + 1))
  g="$(objdump -T "$f" 2>/dev/null | grep -o -E 'GLIBC_[0-9.]+' | sed 's/GLIBC_//' | sort -V | tail -1 || true)"
  [ -n "$g" ] || continue
  [ "$(printf '%s\n%s\n' "$g" "$MAIOR" | sort -V | tail -1)" = "$MAIOR" ] || MAIOR="$g"
  if [ "$(printf '%s\n%s\n' "$g" "$ALVO" | sort -V | tail -1)" != "$ALVO" ]; then
    ACIMA=$((ACIMA + 1))
    echo "ACIMA DO ALVO: glibc $g  ${f#"$PASTA"/}"
  fi
done < <(find "$PASTA" -type f -print0)

echo "pasta: $PASTA"
echo "binarios conferidos: $TOTAL | maior glibc exigida: $MAIOR | alvo: ate $ALVO | acima do alvo: $ACIMA"
if [ "$ACIMA" -gt 0 ]; then echo "RESULTADO: REPROVADO (o aplicativo nao abre em sistemas com glibc abaixo de $MAIOR)"; exit 6; fi
echo "RESULTADO: APROVADO"
