#!/usr/bin/env bash
# Liga o domínio próprio (ex.: painel.pedrosantana.com.br) ao painel no Cloud Run.
#
# Pré-requisito: o domínio raiz (pedrosantana.com.br) verificado no Google
# Search Console com a MESMA conta do gcloud. Para iniciar a verificação:
#   gcloud domains verify pedrosantana.com.br
set -euo pipefail
source "$(dirname "$0")/config.sh"

DOMINIO_RAIZ="${DOMINIO_PAINEL#*.}"
if ! gcloud domains list-user-verified --format='value(id)' | grep -qx "$DOMINIO_RAIZ"; then
  echo "ERRO: $DOMINIO_RAIZ ainda não está verificado para esta conta." >&2
  echo "Rode: gcloud domains verify $DOMINIO_RAIZ   (e siga as instruções do Search Console)" >&2
  exit 1
fi

if gcloud beta run domain-mappings describe --domain="$DOMINIO_PAINEL" --region="$REGIAO_PAINEL" >/dev/null 2>&1; then
  echo "Mapeamento para $DOMINIO_PAINEL já existe."
else
  gcloud beta run domain-mappings create \
    --service="$SERVICO_PAINEL" --domain="$DOMINIO_PAINEL" --region="$REGIAO_PAINEL"
fi

echo
echo "Registro DNS a criar no registro.br:"
gcloud beta run domain-mappings describe --domain="$DOMINIO_PAINEL" --region="$REGIAO_PAINEL" \
  --format='table(status.resourceRecords[].name, status.resourceRecords[].type, status.resourceRecords[].rrdata)'
echo
echo "Depois do DNS propagar, o certificado HTTPS leva de 15 min a algumas horas."
echo "Acompanhe com: gcloud beta run domain-mappings describe --domain=$DOMINIO_PAINEL --region=$REGIAO_PAINEL"
