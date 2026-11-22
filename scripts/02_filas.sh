#!/usr/bin/env bash
# Cria as filas do Cloud Tasks e configura as novas tentativas.
#
# Entrega "ao menos uma vez": a fila só remove a tarefa quando a Function
# responde 2xx. Qualquer outra resposta gera nova tentativa, com espera
# crescente (10s, 20s, 40s... até 5 min), no máximo 20 vezes.
set -euo pipefail
source "$(dirname "$0")/config.sh"

configurar_fila() {
  local nome="$1"
  if gcloud tasks queues describe "$nome" --location="$REGION" >/dev/null 2>&1; then
    echo "Fila $nome já existe."
  else
    gcloud tasks queues create "$nome" --location="$REGION"
  fi

  gcloud tasks queues update "$nome" --location="$REGION" \
    --max-attempts=20 \
    --min-backoff=10s \
    --max-backoff=300s \
    --max-doublings=5 \
    --max-dispatches-per-second=10
}

configurar_fila "$FILA_LEITURAS"
configurar_fila "$FILA_ALERTAS"

gcloud tasks queues list --location="$REGION"
