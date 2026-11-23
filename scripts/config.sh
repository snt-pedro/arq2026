#!/usr/bin/env bash
# Configuração compartilhada por todos os scripts.
# Os scripts carregam este arquivo sozinhos; para usar no terminal: source scripts/config.sh


export PROJECT_ID="${PROJECT_ID:-arq2026}"
export REGION="${REGION:-southamerica-east1}"
export FUSO="America/Fortaleza"
export RUNTIME="python312"

# Filas (Cloud Tasks)
export FILA_LEITURAS="fila-leituras"
export FILA_ALERTAS="fila-alertas"

# Contas de serviço
export SA_FUNCOES="sa-funcoes"        # identidade com que as Functions rodam
export SA_INVOCADOR="sa-invocador"    # identidade usada pelo Scheduler e pelo Cloud Tasks para chamar as Functions
#   sa-consulta  -> identidade da Function de consulta: só LÊ o Firestore
#                   (papel viewer: não grava nem se o código tiver um erro).
export SA_FUNCOES_EMAIL="${SA_FUNCOES}@${PROJECT_ID}.iam.gserviceaccount.com"
export SA_INVOCADOR_EMAIL="${SA_INVOCADOR}@${PROJECT_ID}.iam.gserviceaccount.com"
export SA_CONSULTA="sa-consulta"     # identidade da Function de consulta: só LÊ o Firestore
export SA_CONSULTA_EMAIL="${SA_CONSULTA}@${PROJECT_ID}.iam.gserviceaccount.com"

# Segredo com as credenciais OAuth do Gmail
export SEGREDO_GMAIL="gmail-oauth"

# Remetente dos alertas: a conta que autorizou o token do Gmail
export REMETENTE_EMAIL="${REMETENTE_EMAIL:-saneamento.quixada@gmail.com}"
export REMETENTE_NOME="${REMETENTE_NOME:-Monitoramento Saneamento Quixadá}"

# Agendamento da simulação (formato cron)
export JOB_SIMULACAO="simular-sensores"
export AGENDA_SIMULACAO="${AGENDA_SIMULACAO:-*/5 * * * *}"

# Probabilidade de o simulador gerar uma medida fora da faixa
export PROB_DESVIO="${PROB_DESVIO:-0.1}"

# Probabilidade de, a cada execução, o simulador enviar também a leitura de um
# sensor que ainda não foi cadastrado (simula um sensor recém-instalado)
export PROB_SENSOR_NOVO="${PROB_SENSOR_NOVO:-0.2}"

# Painel do Operador (Cloud Run)
export SERVICO_PAINEL="painel"
# O mapeamento de domínio do Cloud Run não existe em southamerica-east1, então o
# painel roda em us-central1. Ele continua acessando o Firestore de São Paulo.
export REGIAO_PAINEL="${REGIAO_PAINEL:-us-central1}"
export DOMINIO_PAINEL="${DOMINIO_PAINEL:-painel.pedrosantana.com.br}"
export SA_PAINEL="sa-painel"
export SA_PAINEL_EMAIL="${SA_PAINEL}@${PROJECT_ID}.iam.gserviceaccount.com"
export SEGREDO_PAINEL_OAUTH="painel-oauth"          # client_id e client_secret do login Google
export SEGREDO_PAINEL_FLASK="painel-flask-secret"   # chave que assina o cookie de sessão
