#!/usr/bin/env bash
# Guarda o client_id e o client_secret do login Google do painel no Secret Manager.
# Uso: bash scripts/09_painel_oauth.sh client_secret_web.json
set -euo pipefail
source "$(dirname "$0")/config.sh"

ARQUIVO="${1:-client_secret_web.json}"
if [[ ! -f "$ARQUIVO" ]]; then
  echo "ERRO: $ARQUIVO não encontrado. Rode antes o 08_painel_preparar.sh e siga as instruções." >&2
  exit 1
fi

# O JSON baixado do Console tem o formato {"web": {"client_id": ..., "client_secret": ...}}
CONTEUDO="$(python3 -c '
import json, sys
web = json.load(open(sys.argv[1]))["web"]
print(json.dumps({"client_id": web["client_id"], "client_secret": web["client_secret"]}), end="")
' "$ARQUIVO")"

if gcloud secrets describe "$SEGREDO_PAINEL_OAUTH" >/dev/null 2>&1; then
  printf '%s' "$CONTEUDO" | gcloud secrets versions add "$SEGREDO_PAINEL_OAUTH" --data-file=-
else
  printf '%s' "$CONTEUDO" | gcloud secrets create "$SEGREDO_PAINEL_OAUTH" \
    --replication-policy=user-managed --locations="$REGION" --data-file=-
fi

gcloud secrets add-iam-policy-binding "$SEGREDO_PAINEL_OAUTH" \
  --member="serviceAccount:$SA_PAINEL_EMAIL" --role=roles/secretmanager.secretAccessor >/dev/null

echo "Segredo $SEGREDO_PAINEL_OAUTH atualizado."
echo "Agora apague a cópia local: rm $ARQUIVO"
