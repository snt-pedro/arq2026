#!/usr/bin/env bash
# Cria (ou atualiza) o job do Cloud Scheduler que aciona o simulador.
set -euo pipefail
source "$(dirname "$0")/config.sh"

URL_SIMULADOR="$(gcloud functions describe simulador --region="$REGION" --format='value(serviceConfig.uri)')"

if gcloud scheduler jobs describe "$JOB_SIMULACAO" --location="$REGION" >/dev/null 2>&1; then
  ACAO=update
else
  ACAO=create
fi

gcloud scheduler jobs "$ACAO" http "$JOB_SIMULACAO" \
  --location="$REGION" \
  --schedule="$AGENDA_SIMULACAO" \
  --time-zone="$FUSO" \
  --uri="$URL_SIMULADOR" \
  --http-method=POST \
  --oidc-service-account-email="$SA_INVOCADOR_EMAIL" \
  --oidc-token-audience="$URL_SIMULADOR" \
  --attempt-deadline=120s

echo "Job $JOB_SIMULACAO: '$AGENDA_SIMULACAO' ($FUSO)."
echo "Para disparar agora: gcloud scheduler jobs run $JOB_SIMULACAO --location=$REGION"
