#!/usr/bin/env bash
# Seleciona o projeto, define a região padrão e habilita as APIs usadas.
set -euo pipefail
source "$(dirname "$0")/config.sh"

gcloud config set project "$PROJECT_ID"
gcloud config set functions/region "$REGION"
gcloud config set run/region "$REGION"

# A API de faturamento às vezes responde "quota exceeded" (a cota é dividida
# entre todos os usuários do gcloud). Por isso: até 3 tentativas, e só para
# o script se a resposta for, de fato, "faturamento desativado".
FATURAMENTO=""
for tentativa in 1 2 3; do
  if FATURAMENTO="$(gcloud billing projects describe "$PROJECT_ID" --format='value(billingEnabled)' 2>/dev/null)"; then
    break
  fi
  echo "Não consegui consultar o faturamento (tentativa $tentativa/3). Aguardando..." >&2
  sleep 15
done

case "$FATURAMENTO" in
  True)  echo "Faturamento ativo." ;;
  False) echo "ERRO: o projeto $PROJECT_ID não tem faturamento ativo." >&2; exit 1 ;;
  *)     echo "AVISO: não foi possível confirmar o faturamento. Seguindo mesmo assim." >&2 ;;
esac

gcloud services enable \
  cloudscheduler.googleapis.com \
  cloudtasks.googleapis.com \
  cloudfunctions.googleapis.com \
  run.googleapis.com \
  cloudbuild.googleapis.com \
  artifactregistry.googleapis.com \
  secretmanager.googleapis.com \
  firestore.googleapis.com \
  gmail.googleapis.com \
  iam.googleapis.com \
  cloudresourcemanager.googleapis.com \
  logging.googleapis.com

# Os scripts Python usam as Application Default Credentials (ADC). Sem isto,
# as chamadas deles contam na cota de outro projeto.
if gcloud auth application-default print-access-token >/dev/null 2>&1; then
  gcloud auth application-default set-quota-project "$PROJECT_ID"
else
  echo "AVISO: rode 'gcloud auth application-default login' antes dos scripts Python." >&2
fi

echo "Projeto $PROJECT_ID pronto (região $REGION)."
