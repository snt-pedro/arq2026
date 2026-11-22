#!/usr/bin/env bash
# Publica as três Functions. A ordem importa: cada Function precisa da URL
# da próxima no fluxo (notificador -> data-drift -> simulador).
#
# Os destinatários dos e-mails são cadastrados no Painel do Operador.
# EMAIL_DESTINO é opcional: um e-mail reserva, usado só se ninguém estiver
# cadastrado. Se não for informado, mantém o valor que já estava publicado.
# Uso: bash scripts/06_deploy_functions.sh
#      EMAIL_DESTINO=voce@exemplo.com bash scripts/06_deploy_functions.sh
set -euo pipefail
source "$(dirname "$0")/config.sh"
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"

url_de() {
  gcloud functions describe "$1" --region="$REGION" --format='value(serviceConfig.uri)'
}

publicar() {
  local nome="$1" pasta="$2" entrada="$3" variaveis="$4"
  gcloud functions deploy "$nome" \
    --gen2 \
    --runtime="$RUNTIME" \
    --region="$REGION" \
    --source="$RAIZ/functions/$pasta" \
    --entry-point="$entrada" \
    --trigger-http \
    --no-allow-unauthenticated \
    --service-account="$SA_FUNCOES_EMAIL" \
    --memory=256Mi \
    --timeout=60s \
    --max-instances=3 \
    --update-env-vars="$variaveis"

  # Só o sa-invocador (Scheduler e Cloud Tasks) pode chamar a Function.
  gcloud functions add-invoker-policy-binding "$nome" --region="$REGION" \
    --member="serviceAccount:$SA_INVOCADOR_EMAIL" >/dev/null
}

COMUM="PROJECT_ID=$PROJECT_ID,REGIAO=$REGION,SA_INVOCADOR=$SA_INVOCADOR_EMAIL"

publicar notificador notificador notificar \
  "$COMUM,SEGREDO_GMAIL=$SEGREDO_GMAIL,FUSO=$FUSO,REMETENTE_EMAIL=$REMETENTE_EMAIL,REMETENTE_NOME=$REMETENTE_NOME${EMAIL_DESTINO:+,EMAIL_DESTINO=$EMAIL_DESTINO}"
URL_NOTIFICADOR="$(url_de notificador)"

publicar data-drift data_drift detectar \
  "$COMUM,FILA_ALERTAS=$FILA_ALERTAS,URL_NOTIFICADOR=$URL_NOTIFICADOR"
URL_DATA_DRIFT="$(url_de data-drift)"

publicar simulador simulador simular \
  "$COMUM,FILA_LEITURAS=$FILA_LEITURAS,URL_DATA_DRIFT=$URL_DATA_DRIFT,PROB_DESVIO=$PROB_DESVIO,PROB_SENSOR_NOVO=$PROB_SENSOR_NOVO"

echo
echo "notificador: $URL_NOTIFICADOR"
echo "data-drift:  $URL_DATA_DRIFT"
echo "simulador:   $(url_de simulador)"
