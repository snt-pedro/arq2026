# Visões da arquitetura (C4 e Modelo 4+1)

O sistema está documentado com o **modelo C4** no Structurizr (`docs/c4/workspace.dsl`). Todas as visões estão exportadas como imagem em [`c4/diagramas.md`](c4/diagramas.md).

A tabela abaixo mostra onde cada visão do **Modelo 4+1** (Kruchten) aparece.

| Visão 4+1 | Pergunta | Onde está | Diagramas |
|---|---|---|---|
| **Cenários (+1)** | O que o sistema precisa fazer? | Este arquivo, seção [Casos de uso](#cenários-casos-de-uso) | Casos de uso; visões dinâmicas `Fluxo-*` |
| **Lógica** | Quais são as partes e como se relacionam? | [`c4/diagramas.md`](c4/diagramas.md) | `C1-Contexto`, `C2-Containers`, `C2-Notificacao`, `C2-Sensores`, `C3-*` (C2 e C3 são estáticos; um banco lógico por serviço); modelo de dados em [`c4/codigo.md`](c4/codigo.md#1-formato-dos-eventos-e-dos-dados) |
| **Processo** | Como as partes conversam em tempo de execução? | [`c4/diagramas.md`](c4/diagramas.md#visões-dinâmicas) e [`c4/codigo.md`](c4/codigo.md#7-sequência-do-fluxo-principal-leitura-fora-da-faixa-até-o-e-mail) | `Fluxo-Alerta`, `Fluxo-Notificacao`, `Fluxo-Sensor-Nao-Cadastrado`, `Fluxo-Consulta-Desvios`; diagrama de sequência |
| **Desenvolvimento** | Como o código está organizado? | [`c4/codigo.md`](c4/codigo.md) e a seção abaixo | Nível 4 (Código): um diagrama por módulo |
| **Física** | Onde cada parte roda? | [`c4/diagramas.md`](c4/diagramas.md#implantação) | `Implantacao` |

## Cenários (casos de uso)

```mermaid
flowchart LR
    operador(["Operador da Rede"])
    tempo(["Agendador (a cada 5 min)"])

    subgraph sistema["Sistema de Monitoramento da Rede"]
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

| Caso de uso | Containers envolvidos | Visão dinâmica |
|---|---|---|
| UC1 Receber alerta de medida fora da faixa | simulador → fila-leituras → data-drift → fila-alertas → notificador → Gmail | `Fluxo-Alerta`, `Fluxo-Notificacao` |
| UC2 Ser avisado de sensor sem cadastro (e cadastrá-lo) | data-drift → Banco de Pendências; Serviço de Notificação; painel | `Fluxo-Sensor-Nao-Cadastrado` |
| UC3 Entrar no painel | painel → Login do Google; Banco de Acesso | `C3-Painel` |
| UC4 a UC7 Cadastros | painel → Banco do Cadastro, Banco de Pendências, Banco de Acesso e Banco de Destinatários | `C3-Painel` |
| UC8 Consultar desvios | painel → consulta → Banco de Desvios | `Fluxo-Consulta-Desvios` |
| UC9 Simular leituras | agendador → simulador → fila-leituras | `C2-Sensores`, `C3-Simulador` |

### Cenário crítico: medida fora da faixa (UC1)

1. O Cloud Scheduler aciona o simulador, que enfileira uma leitura por sensor ativo.
2. A fila entrega cada leitura ao detector, que lê o sensor e a faixa do tipo no Firestore.
3. A medida está fora da faixa: o detector enfileira um alerta com nome derivado da leitura.
4. A fila de alertas (entrada do Serviço de Notificação) entrega o alerta ao notificador, que escolhe os destinatários e envia o e-mail pela Gmail API.
5. Se qualquer passo falhar por erro temporário, a fila tenta de novo (até 20 vezes).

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
