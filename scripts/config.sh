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
export SA_FUNCOES_EMAIL="${SA_FUNCOES}@${PROJECT_ID}.iam.gserviceaccount.com"
export SA_INVOCADOR_EMAIL="${SA_INVOCADOR}@${PROJECT_ID}.iam.gserviceaccount.com"

# Segredo com as credenciais OAuth do Gmail
export SEGREDO_GMAIL="gmail-oauth"

# Agendamento da simulação (formato cron)
export JOB_SIMULACAO="simular-sensores"
export AGENDA_SIMULACAO="${AGENDA_SIMULACAO:-*/5 * * * *}"

# Probabilidade de o simulador gerar uma medida fora da faixa
export PROB_DESVIO="${PROB_DESVIO:-0.1}"

# Probabilidade de, a cada execução, o simulador enviar também a leitura de um
# sensor que ainda não foi cadastrado (simula um sensor recém-instalado)
export PROB_SENSOR_NOVO="${PROB_SENSOR_NOVO:-0.2}"
