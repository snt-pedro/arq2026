# Monitoramento da Rede de Saneamento de Quixadá

Trabalho final de Arquitetura de Software (UFC Quixadá, 2026.2). Sistema serverless e orientado a eventos no GCP que simula sensores IoT da rede de saneamento, detecta medidas fora da faixa e avisa a equipe por e-mail.

```
Cloud Scheduler → simulador → [fila-leituras] → data-drift → [fila-alertas] → notificador → Gmail API
                      ↘──────────── Firestore (sensores e faixas) ←──────────↙
```

O modelo C4 está em `docs/c4/workspace.dsl`. Para ver os diagramas, cole o arquivo no [Structurizr Playground](https://playground.structurizr.com/).

## Estrutura

| Pasta | Conteúdo |
|---|---|
| `functions/simulador` | Gera uma leitura para cada sensor ativo e enfileira. |
| `functions/data_drift` | Confere o sensor e a faixa do tipo; se estiver fora, enfileira um alerta. |
| `functions/notificador` | Envia o e-mail de alerta pela Gmail API. |
| `scripts/` | Criação da infraestrutura, em ordem numérica. |
| `docs/c4/` | Modelo C4 (Structurizr DSL). |

## Implantação (no WSL)

```bash
gcloud auth login
gcloud auth application-default login
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt

bash scripts/00_projeto.sh            # projeto, região, APIs
bash scripts/01_firestore.sh          # banco Firestore
bash scripts/02_filas.sh              # filas e política de novas tentativas
bash scripts/03_contas_servico.sh     # contas de serviço e permissões

python scripts/gerar_token_gmail.py client_secret.json   # ver instruções no arquivo
bash scripts/04_segredo_gmail.sh token_gmail.json && rm token_gmail.json

python scripts/05_popular_firestore.py                   # carga inicial de tipos e sensores
EMAIL_DESTINO=voce@exemplo.com bash scripts/06_deploy_functions.sh
bash scripts/07_scheduler.sh
```

Os valores compartilhados (projeto, região, nomes) ficam em `scripts/config.sh`. Os scripts podem ser executados de novo sem problema: o que já existe não é recriado.

Para testar sem esperar o agendamento:

```bash
gcloud scheduler jobs run simular-sensores --location=southamerica-east1
gcloud functions logs read data-drift --region=southamerica-east1 --limit=20
```

## Garantia de entrega: ao menos uma vez

- O Cloud Tasks só apaga a tarefa quando a Function responde 2xx. Se a resposta for outra, ele tenta de novo, até 20 vezes, com espera crescente.
- Erros temporários geram 500, e a fila tenta de novo. Erros permanentes (sensor não cadastrado, leitura inválida) geram 200 e um registro no log, porque tentar de novo não resolveria.
- O `data-drift` dá ao alerta um nome derivado da leitura. Assim, uma leitura reprocessada não gera um segundo alerta.
- Sensor não cadastrado: a leitura é descartada, o sensor vai para a coleção `sensores_pendentes` e o operador recebe **um** aviso por sensor, não um por leitura.
- O `notificador` ainda pode enviar um e-mail repetido, se cair entre o envio e a resposta. Esse é o custo aceito dessa garantia.
