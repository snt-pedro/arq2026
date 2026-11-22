#!/usr/bin/env bash
# Guarda as credenciais OAuth do Gmail no Secret Manager e libera a leitura
# apenas para a conta das Functions.
# Uso: bash scripts/04_segredo_gmail.sh token_gmail.json
set -euo pipefail
source "$(dirname "$0")/config.sh"

ARQUIVO="${1:-token_gmail.json}"
if [[ ! -f "$ARQUIVO" ]]; then
  echo "ERRO: $ARQUIVO não encontrado. Gere com: python scripts/gerar_token_gmail.py client_secret.json" >&2
  exit 1
fi

if gcloud secrets describe "$SEGREDO_GMAIL" >/dev/null 2>&1; then
  gcloud secrets versions add "$SEGREDO_GMAIL" --data-file="$ARQUIVO"
else
  gcloud secrets create "$SEGREDO_GMAIL" \
    --replication-policy=user-managed --locations="$REGION" \
    --data-file="$ARQUIVO"
fi

gcloud secrets add-iam-policy-binding "$SEGREDO_GMAIL" \
  --member="serviceAccount:$SA_FUNCOES_EMAIL" \
  --role=roles/secretmanager.secretAccessor >/dev/null

echo "Segredo $SEGREDO_GMAIL atualizado."
echo "Agora apague a cópia local: rm $ARQUIVO"
