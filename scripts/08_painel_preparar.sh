#!/usr/bin/env bash
# Prepara o Painel do Operador: conta de serviço, chave de sessão e a URL
# que será usada no cliente OAuth.
set -euo pipefail
source "$(dirname "$0")/config.sh"

if gcloud iam service-accounts describe "$SA_PAINEL_EMAIL" >/dev/null 2>&1; then
  echo "Conta $SA_PAINEL_EMAIL já existe."
else
  gcloud iam service-accounts create "$SA_PAINEL" --display-name="Identidade do Painel do Operador"
  sleep 10
fi

for papel in roles/datastore.user roles/logging.logWriter; do
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:$SA_PAINEL_EMAIL" --role="$papel" --condition=None >/dev/null
  echo "$SA_PAINEL_EMAIL <- $papel"
done

# Chave aleatória que assina o cookie de sessão do Flask.
if gcloud secrets describe "$SEGREDO_PAINEL_FLASK" >/dev/null 2>&1; then
  echo "Segredo $SEGREDO_PAINEL_FLASK já existe."
else
  python3 -c 'import secrets; print(secrets.token_urlsafe(48), end="")' | \
    gcloud secrets create "$SEGREDO_PAINEL_FLASK" \
      --replication-policy=user-managed --locations="$REGION" --data-file=-
fi
gcloud secrets add-iam-policy-binding "$SEGREDO_PAINEL_FLASK" \
  --member="serviceAccount:$SA_PAINEL_EMAIL" --role=roles/secretmanager.secretAccessor >/dev/null

# A URL do Cloud Run é previsível: https://<serviço>-<número do projeto>.<região>.run.app
NUMERO_PROJETO="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
URL_PAINEL="https://${SERVICO_PAINEL}-${NUMERO_PROJETO}.${REGIAO_PAINEL}.run.app"

cat <<EOF

Próximo passo, no Console > Google Auth Platform > Clientes > Criar cliente:
  Tipo de aplicativo:              Aplicativo da Web
  Nome:                            Painel do Operador
  Origens JavaScript autorizadas:  https://$DOMINIO_PAINEL
                                   $URL_PAINEL
  URIs de redirecionamento:        https://$DOMINIO_PAINEL/auth/callback
                                   $URL_PAINEL/auth/callback
                                   http://localhost:8080/auth/callback   (opcional, para testar localmente)

Baixe o JSON do cliente e rode:
  bash scripts/09_painel_oauth.sh client_secret_web.json
EOF
