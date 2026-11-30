# O sistema pelas visões do modelo 4+1

| Visão | Pergunta | Onde ver |
|---|---|---|
| Lógica | Que partes compõem o sistema e quem usa cada dado? | [Containers e dados](c4/diagramas.md#containers-e-dados-c2) e [modelo de dados](c4/codigo.md#modelo-de-dados) |
| Desenvolvimento | Onde cada responsabilidade está implementada? | [Diagramas por módulo](c4/codigo.md) e organização do repositório abaixo |
| Processo | Como a leitura vira um alerta? | [Fluxos em execução](c4/diagramas.md#fluxos-em-execução) |
| Física | Onde rodam os serviços e onde ficam os dados? | [Implantação no GCP](c4/img/Implantacao-GCP.png) |
| Cenários (+1) | O que o operador consegue fazer? | [Casos de uso](#cenários-casos-de-uso) |

## Cenários (casos de uso)

```mermaid
flowchart LR
    operador(["Operador da Rede"])
    tempo(["Agendador (a cada 5 min)"])

    subgraph sistema["Monitoramento de saneamento — solução completa"]
        uc1(["UC1 Receber alerta de medida fora da faixa"])
        uc2(["UC2 Ser avisado de sensor sem cadastro"])
        uc3(["UC3 Entrar no painel com a conta Google"])
        uc4(["UC4 Ajustar a faixa de um tipo de medida"])
        uc5(["UC5 Cadastrar, editar ou descadastrar sensor"])
        uc6(["UC6 Gerenciar destinatários dos e-mails"])
        uc7(["UC7 Autorizar ou desativar operadores"])
        uc8(["UC8 Consultar o histórico de desvios"])
        uc9(["UC9 Simular leituras dos sensores"])
    end

    tempo --- uc9
    operador --- uc1
    operador --- uc2
    operador --- uc3
    operador --- uc4
    operador --- uc5
    operador --- uc6
    operador --- uc7
    operador --- uc8
```

| Caso de uso | Containers envolvidos | Diagrama relacionado |
|---|---|---|
| UC1 Receber alerta de medida fora da faixa | simulador → fila-leituras → data-drift → fila-alertas → notificador → Gmail | `Fluxo-1-Alerta-de-Desvio`, `Fluxo-2-Envio-do-Email` |
| UC2 Ser avisado de sensor sem cadastro (e cadastrá-lo) | data-drift → Banco de Pendências; Serviço de Notificação; painel | `Fluxo-3-Sensor-Sem-Cadastro` |
| UC3 Entrar no painel | painel → Login do Google; Banco de Acesso | `C3-Componentes-Painel` |
| UC4 a UC7 Cadastros | painel → Banco do Cadastro, Banco de Pendências, Banco de Acesso e Banco de Destinatários | `C3-Componentes-Painel` |
| UC8 Consultar desvios | painel → consulta → Banco de Desvios | `Fluxo-4-Consulta-de-Desvios` |
| UC9 Simular leituras | agendador → simulador → fila-leituras | `C2-Containers-Sensores`, `C3-Componentes-Simulador` |

### Cenário crítico: medida fora da faixa (UC1)

1. O Cloud Scheduler aciona o simulador, que enfileira uma leitura por sensor ativo.
2. A fila entrega cada leitura ao detector, que lê o sensor e a faixa do tipo no Firestore.
3. O detector grava cada leitura fora da faixa no histórico. Ao abrir um episódio, solicita um alerta com o ID da primeira leitura. Uma leitura normal encerra o episódio.
4. A fila de alertas (entrada do Serviço de Notificação) entrega o alerta ao notificador, que escolhe os destinatários e envia o e-mail pela Gmail API.
5. Se uma função acionada por fila devolver erro temporário, o Cloud Tasks tenta entregar a tarefa novamente, até o limite configurado.

## Desenvolvimento: organização do repositório

```
functions/              uma pasta por Cloud Run function (main.py + requirements.txt)
  simulador/            gera e enfileira leituras
  data_drift/           detecta desvios e sensores sem cadastro
  notificador/          envia e-mails
  consulta/             GET /desvios, somente leitura
painel/                 Flask: app.py, templates/ (Jinja2), Procfile
tests/                  pytest; fakes.py simula Firestore e Cloud Tasks em memória
scripts/                infraestrutura em ordem numérica (gcloud), idempotente
.github/workflows/      CI (ruff, pytest, shellcheck) e CD (deploy do que mudou)
docs/c4/                modelo C4 (workspace.dsl) e nível de código (codigo.md)
docs/                   decisões arquiteturais, visões e divisão de atividades
```

Dependências principais: `functions-framework`, `google-cloud-firestore`, `google-cloud-tasks`, `google-cloud-secret-manager`, `google-api-python-client` (Gmail), `Flask` e `Authlib` (painel).
