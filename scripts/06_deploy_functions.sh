#!/usr/bin/env bash
# Publica as quatro Functions. As três primeiras formam o fluxo e a ordem
# importa: cada uma precisa da URL da próxima (notificador -> data-drift -> simulador).
# A consulta é independente do fluxo (só lê o Firestore) e vai por último.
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
  local conta="${5:-$SA_FUNCOES_EMAIL}" invocador="${6:-serviceAccount:$SA_INVOCADOR_EMAIL}"
  gcloud functions deploy "$nome" \
    --gen2 \
    --runtime="$RUNTIME" \
    --region="$REGION" \
    --source="$RAIZ/functions/$pasta" \
    --entry-point="$entrada" \
    --trigger-http \
    --no-allow-unauthenticated \
    --service-account="$conta" \
    --memory=256Mi \
    --timeout=60s \
    --max-instances=3 \
    --update-env-vars="$variaveis"

  # Só quem for listado como invocador pode chamar a Function.
  gcloud functions add-invoker-policy-binding "$nome" --region="$REGION" \
    --member="$invocador" >/dev/null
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

# A consulta roda com a conta SOMENTE LEITURA e é privada. O painel é seu
# cliente previsto (futura aba "Desvios"). Pessoas da equipe entram pela variável:
# CONSULTA_INVOCADORES="ana@gmail.com bia@gmail.com" bash scripts/06_deploy_functions.sh
publicar consulta consulta consultar "PROJECT_ID=$PROJECT_ID" \
  "$SA_CONSULTA_EMAIL" "serviceAccount:$SA_PAINEL_EMAIL"

for pessoa in ${CONSULTA_INVOCADORES:-}; do
  gcloud functions add-invoker-policy-binding consulta --region="$REGION" \
    --member="user:$pessoa" >/dev/null
  echo "consulta: $pessoa pode consultar"
done

echo
echo "notificador: $URL_NOTIFICADOR"
echo "data-drift:  $URL_DATA_DRIFT"
echo "simulador:   $(url_de simulador)"
echo "consulta:    $(url_de consulta)"
