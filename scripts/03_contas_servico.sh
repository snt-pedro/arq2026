#!/usr/bin/env bash
# Cria as contas de serviço e dá a cada uma só as permissões de que precisa.
#
#   sa-funcoes   -> identidade das Functions: enfileira tarefas, lê o Firestore,
#                   lê o segredo do Gmail (permissão dada no script 04).
#   sa-invocador -> só pode CHAMAR as Functions. É usada pelo Cloud Scheduler e
#                   pelo Cloud Tasks (token OIDC). Permissão dada no script 06.
set -euo pipefail
source "$(dirname "$0")/config.sh"

criar_sa() {
  local nome="$1" email="$2" descricao="$3"
  if gcloud iam service-accounts describe "$email" >/dev/null 2>&1; then
    echo "Conta $email já existe."
  else
    gcloud iam service-accounts create "$nome" --display-name="$descricao"
  fi
}

criar_sa "$SA_FUNCOES"   "$SA_FUNCOES_EMAIL"   "Identidade das Cloud Functions"
criar_sa "$SA_INVOCADOR" "$SA_INVOCADOR_EMAIL" "Invoca as Functions (Scheduler e Cloud Tasks)"
criar_sa "$SA_CONSULTA"  "$SA_CONSULTA_EMAIL"  "Function de consulta (somente leitura)"

# A conta recém-criada leva alguns segundos para ficar visível ao IAM.
sleep 10

for papel in roles/cloudtasks.enqueuer roles/datastore.user roles/logging.logWriter; do
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:$SA_FUNCOES_EMAIL" --role="$papel" --condition=None >/dev/null
  echo "$SA_FUNCOES_EMAIL <- $papel"
done

# A consulta só LÊ. Com o papel viewer, nem um erro no código consegue gravar.
for papel in roles/datastore.viewer roles/logging.logWriter; do
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:$SA_CONSULTA_EMAIL" --role="$papel" --condition=None >/dev/null
  echo "$SA_CONSULTA_EMAIL <- $papel"
done

# Ao criar uma tarefa com token OIDC do sa-invocador, a Function precisa
# poder "agir como" essa conta.
gcloud iam service-accounts add-iam-policy-binding "$SA_INVOCADOR_EMAIL" \
  --member="serviceAccount:$SA_FUNCOES_EMAIL" --role=roles/iam.serviceAccountUser >/dev/null
echo "$SA_FUNCOES_EMAIL pode agir como $SA_INVOCADOR_EMAIL"

# O deploy das Functions roda um build no Cloud Build usando a conta padrão do
# Compute Engine. Em projetos novos ela não tem mais essas permissões por padrão.
NUMERO_PROJETO="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
SA_BUILD="${NUMERO_PROJETO}-compute@developer.gserviceaccount.com"
gcloud projects add-iam-policy-binding "$PROJECT_ID" \
  --member="serviceAccount:$SA_BUILD" --role=roles/cloudbuild.builds.builder --condition=None >/dev/null
echo "$SA_BUILD <- roles/cloudbuild.builds.builder"
