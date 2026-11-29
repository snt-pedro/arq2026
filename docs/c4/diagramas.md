# Diagramas C4

Todas as visões do modelo [`workspace.dsl`](workspace.dsl), exportadas como imagem. O nível 4 (Código) está em [`codigo.md`](codigo.md), em Mermaid.

As imagens são geradas a partir do `workspace.dsl` e não devem ser editadas à mão. Depois de mudar o modelo, rode:

```bash
bash scripts/gerar_diagramas.sh   # valida o DSL e regera docs/c4/img/ (precisa de Docker)
```

| Nível | Visões |
|---|---|
| Panorama | [Panorama](#panorama) |
| 1. Contexto | [C1-Contexto](#c1-contexto) |
| 2. Containers | [C2-Containers](#c2-containers), [C2-Notificacao](#c2-notificacao), [C2-Sensores](#c2-sensores) |
| 3. Componentes | [C3-Simulador](#c3-simulador), [C3-Data-Drift](#c3-data-drift), [C3-Notificador](#c3-notificador), [C3-Consulta](#c3-consulta), [C3-Painel](#c3-painel) |
| 4. Código | [`codigo.md`](codigo.md) |
| Implantação | [Implantacao](#implantacao) |
| Dinâmicas (fluxos) | [Fluxo-Alerta](#fluxo-alerta), [Fluxo-Notificacao](#fluxo-notificacao), [Fluxo-Sensor-Nao-Cadastrado](#fluxo-sensor-nao-cadastrado), [Fluxo-Consulta-Desvios](#fluxo-consulta-desvios) |

## Panorama

Visão geral da empresa e dos sistemas externos.

![Panorama](img/Panorama.png)

## Nível 1: Contexto

### C1-Contexto

O Sistema de Monitoramento e quem se relaciona com ele.

![C1-Contexto](img/C1-Contexto.png)

## Nível 2: Containers

Os diagramas de containers são estáticos e mostram um banco lógico por serviço (ADR 11).

### C2-Containers

Containers do Sistema de Monitoramento.

![C2-Containers](img/C2-Containers.png)

### C2-Notificacao

Containers do Serviço de Notificação por E-mail, um sistema à parte.

![C2-Notificacao](img/C2-Notificacao.png)

### C2-Sensores

Como os sensores são simulados.

![C2-Sensores](img/C2-Sensores.png)

## Nível 3: Componentes

### C3-Simulador

Componentes do Simulador de Sensores (`functions/simulador/main.py`).

![C3-Simulador](img/C3-Simulador.png)

### C3-Data-Drift

Componentes do Detector de Desvios (`functions/data_drift/main.py`).

![C3-Data-Drift](img/C3-Data-Drift.png)

### C3-Notificador

Componentes do Notificador (`functions/notificador/main.py`).

![C3-Notificador](img/C3-Notificador.png)

### C3-Consulta

Componentes da Consulta de Desvios (`functions/consulta/main.py`).

![C3-Consulta](img/C3-Consulta.png)

### C3-Painel

Componentes do Painel do Operador (`painel/app.py`).

![C3-Painel](img/C3-Painel.png)

## Implantação

### Implantacao

Onde cada container roda no GCP. Todos os nós são serviços gerenciados (serverless).

![Implantacao](img/Implantacao.png)

## Visões dinâmicas

### Fluxo-Alerta

Fluxo principal: caminho de uma leitura fora da faixa até o e-mail. As leituras seguintes do mesmo episódio só vão para o histórico (ADR 12).

![Fluxo-Alerta](img/Fluxo-Alerta.png)

### Fluxo-Notificacao

O que acontece dentro do Serviço de Notificação quando chega um alerta.

![Fluxo-Notificacao](img/Fluxo-Notificacao.png)

### Fluxo-Sensor-Nao-Cadastrado

Um sensor desconhecido envia dados, e o operador é avisado uma única vez (ADR 5).

![Fluxo-Sensor-Nao-Cadastrado](img/Fluxo-Sensor-Nao-Cadastrado.png)

### Fluxo-Consulta-Desvios

O operador consulta o histórico de desvios no painel.

![Fluxo-Consulta-Desvios](img/Fluxo-Consulta-Desvios.png)
