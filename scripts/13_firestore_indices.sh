#!/usr/bin/env bash
# Índices compostos do Firestore para a Function `consulta`.
#
# A consulta ordena por detectado_em (mais recente primeiro) e pode filtrar por
# igualdade em sensor, tipo e situacao. O Firestore só atende "filtro de
# igualdade + ordenação em OUTRO campo" se existir um índice composto com esses
# campos; sem ele, a consulta falha com FAILED_PRECONDITION.
#
# Criamos um índice para cada combinação de filtros (7 no total). O filtro
# `desde` usa o mesmo campo da ordenação, então esses índices o cobrem.
#
# Os índices levam alguns minutos para ficar prontos:
#   gcloud firestore indexes composite list
set -euo pipefail
source "$(dirname "$0")/config.sh"

CAMPOS=(sensor tipo situacao)

criar_indice() {
  local args=() saida
  for campo in "$@"; do
    args+=("--field-config=field-path=$campo,order=ascending")
  done
  args+=("--field-config=field-path=detectado_em,order=descending")

  if saida="$(gcloud firestore indexes composite create \
        --collection-group=desvios --async "${args[@]}" 2>&1)"; then
    echo "+ índice: $*"
  elif grep -qi "already exists" <<<"$saida"; then
    echo "= índice já existe: $*"
  else
    echo "$saida" >&2
    exit 1
  fi
}

# Cada número de 1 a 7 representa um subconjunto dos três filtros (em binário).
for mascara in 1 2 3 4 5 6 7; do
  escolhidos=()
  for i in 0 1 2; do
    if (( mascara & (1 << i) )); then escolhidos+=("${CAMPOS[$i]}"); fi
  done
  criar_indice "${escolhidos[@]}"
done

echo
gcloud firestore indexes composite list