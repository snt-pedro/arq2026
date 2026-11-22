#!/usr/bin/env bash
# Publica o Painel do Operador no Cloud Run.
#
# --allow-unauthenticated: qualquer pessoa ALCANÇA o painel (precisa, para
# as páginas públicas e o login). Quem pode USAR é decidido pelo próprio
# painel: login Google + e-mail cadastrado em `operadores`.
set -euo pipefail
source "$(dirname "$0")/config.sh"
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"

gcloud run deploy "$SERVICO_PAINEL" \
  --source="$RAIZ/painel" \
  --region="$REGIAO_PAINEL" \
  --service-account="$SA_PAINEL_EMAIL" \
  --allow-unauthenticated \
  --set-env-vars="PROJECT_ID=$PROJECT_ID" \
  --set-secrets="FLASK_SECRET_KEY=${SEGREDO_PAINEL_FLASK}:latest,OAUTH_PAINEL=${SEGREDO_PAINEL_OAUTH}:latest" \
  --memory=512Mi \
  --max-instances=2 \
  --quiet

# O Cloud Run responde em duas URLs: a antiga (com hash, ...a.run.app) e a
# previsível (<serviço>-<número do projeto>.<região>.run.app). O cliente
# OAuth está configurado com a previsível, então é ela que mostramos.
NUMERO_PROJETO="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
URL="https://${SERVICO_PAINEL}-${NUMERO_PROJETO}.${REGIAO_PAINEL}.run.app"
echo
echo "Painel no ar: $URL"
echo "Se ainda não fez: python scripts/adicionar_operador.py seu-email@gmail.com"
