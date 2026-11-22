#!/usr/bin/env bash
# Permite que o GitHub Actions publique no GCP SEM chave JSON, usando
# Workload Identity Federation: o GitHub apresenta um token OIDC dizendo
# "sou o repositório snt-pedro/arq2026", e o GCP troca esse token por uma
# credencial temporária da conta sa-deploy.
#
# Uso: bash scripts/12_github_cicd.sh
set -euo pipefail
source "$(dirname "$0")/config.sh"

REPO="${REPO_GITHUB:-snt-pedro/arq2026}"
POOL="github"
PROVEDOR="github-actions"
SA_DEPLOY="sa-deploy"
SA_DEPLOY_EMAIL="${SA_DEPLOY}@${PROJECT_ID}.iam.gserviceaccount.com"
NUMERO_PROJETO="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
SA_BUILD="${NUMERO_PROJETO}-compute@developer.gserviceaccount.com"

# cloudresourcemanager: o gcloud no pipeline consulta o projeto (ex.: projects describe)
# e, diferente do seu terminal, conta essas chamadas na cota do próprio arq2026.
gcloud services enable iamcredentials.googleapis.com sts.googleapis.com cloudresourcemanager.googleapis.com

# 1. Conta de serviço usada pelo pipeline
if gcloud iam service-accounts describe "$SA_DEPLOY_EMAIL" >/dev/null 2>&1; then
  echo "Conta $SA_DEPLOY_EMAIL já existe."
else
  gcloud iam service-accounts create "$SA_DEPLOY" --display-name="Deploy pelo GitHub Actions"
  sleep 10
fi

# 2. Só o necessário para publicar Functions e Cloud Run a partir do código-fonte
for papel in \
  roles/cloudfunctions.developer \
  roles/run.admin \
  roles/cloudbuild.builds.editor \
  roles/artifactregistry.writer \
  roles/storage.admin \
  roles/logging.viewer \
  roles/secretmanager.viewer \
  roles/serviceusage.serviceUsageConsumer \
  roles/browser; do
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:$SA_DEPLOY_EMAIL" --role="$papel" --condition=None >/dev/null
  echo "$SA_DEPLOY_EMAIL <- $papel"
done

# Publicar um serviço "como" outra conta exige poder agir como ela.
for sa in "$SA_FUNCOES_EMAIL" "$SA_PAINEL_EMAIL" "$SA_CONSULTA_EMAIL" "$SA_BUILD"; do
  gcloud iam service-accounts add-iam-policy-binding "$sa" \
    --member="serviceAccount:$SA_DEPLOY_EMAIL" --role=roles/iam.serviceAccountUser >/dev/null
  echo "$SA_DEPLOY_EMAIL pode agir como $sa"
done


# 3. Pool e provedor de identidade do GitHub, restritos a ESTE repositório
if ! gcloud iam workload-identity-pools describe "$POOL" --location=global >/dev/null 2>&1; then
  gcloud iam workload-identity-pools create "$POOL" --location=global --display-name="GitHub Actions"
fi

if ! gcloud iam workload-identity-pools providers describe "$PROVEDOR" \
      --workload-identity-pool="$POOL" --location=global >/dev/null 2>&1; then
  gcloud iam workload-identity-pools providers create-oidc "$PROVEDOR" \
    --workload-identity-pool="$POOL" --location=global \
    --display-name="GitHub ($REPO)" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.ref=assertion.ref" \
    --attribute-condition="assertion.repository == '$REPO'"
fi

# 4. Só workflows da branch main do repositório podem usar a sa-deploy
MEMBRO="principalSet://iam.googleapis.com/projects/${NUMERO_PROJETO}/locations/global/workloadIdentityPools/${POOL}/attribute.ref/refs/heads/main"
gcloud iam service-accounts add-iam-policy-binding "$SA_DEPLOY_EMAIL" \
  --member="$MEMBRO" --role=roles/iam.workloadIdentityUser >/dev/null

PROVEDOR_COMPLETO="projects/${NUMERO_PROJETO}/locations/global/workloadIdentityPools/${POOL}/providers/${PROVEDOR}"

cat <<EOF

Pronto. No GitHub (Settings > Secrets and variables > Actions > Variables), crie:
  GCP_WIF_PROVIDER = $PROVEDOR_COMPLETO
  GCP_SA_DEPLOY    = $SA_DEPLOY_EMAIL

Ou, com o GitHub CLI:
  gh variable set GCP_WIF_PROVIDER --repo $REPO --body "$PROVEDOR_COMPLETO"
  gh variable set GCP_SA_DEPLOY    --repo $REPO --body "$SA_DEPLOY_EMAIL"

Crie também o ambiente "producao" (Settings > Environments). Se quiser,
ative "Required reviewers" nele para aprovar cada deploy manualmente.
EOF
