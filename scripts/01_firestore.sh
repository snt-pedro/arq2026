#!/usr/bin/env bash
# Cria o banco Firestore (modo nativo) se ainda não existir.
set -euo pipefail
source "$(dirname "$0")/config.sh"

if gcloud firestore databases describe --database="(default)" >/dev/null 2>&1; then
  echo "Firestore já existe."
else
  gcloud firestore databases create --location="$REGION" --type=firestore-native
fi
