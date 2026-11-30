# Arquitetura do monitoramento de saneamento

Comece pelo contexto. O operador acompanha a rede no painel. A equipe mantém o simulador, o monitoramento e a notificação. O notificador roda no Cloud Run e chama a Gmail API para enviar o e-mail. O Login do Google autentica quem entra no painel.

![C1 · Contexto do monitoramento da rede de saneamento](img/C1-Contexto-Monitoramento.png)

## Containers e dados (C2)

| Abrir diagrama | O que observar |
|---|---|
| [Rede de sensores simulados](img/C2-Containers-Sensores.png) | O Scheduler aciona o simulador a cada cinco minutos. Ele lê o cadastro e coloca as medidas na fila de leituras. |
| [Serviços e dados do monitoramento](img/C2-Containers-Monitoramento.png) | O detector grava estado, pendências e histórico. A consulta lê o histórico. O painel mantém o cadastro, controla o acesso e resolve pendências. |
| [Serviço de notificação por e-mail](img/C2-Containers-Notificacao.png) | A fila de alertas aciona o notificador. Ele consulta os destinatários, obtém a credencial e envia a mensagem pelo Gmail. O painel edita os destinatários. |

Os cilindros do Firestore agrupam coleções por responsabilidade. A implantação usa **um único banco físico**. O cofre de credenciais é o Secret Manager.

## Componentes por serviço (C3) e código (C4)

Cada C3 abre um serviço e mostra suas partes e dependências. As setas indicam quem usa quem. No nível de código, as mesmas responsabilidades aparecem como funções Python.

| Abrir diagrama estático | Pergunta que ele responde | Código |
|---|---|---|
| [Simulador de sensores](img/C3-Componentes-Simulador.png) | Quem gera a medida e quem publica a leitura? | [simulador/main.py](../../functions/simulador/main.py) |
| [Detector de desvios](img/C3-Componentes-Detector-Desvios.png) | Quem compara a faixa, guarda o desvio e solicita o alerta? | [data_drift/main.py](../../functions/data_drift/main.py) |
| [Notificador por e-mail](img/C3-Componentes-Notificador.png) | Quem escolhe os destinatários e monta a mensagem? | [notificador/main.py](../../functions/notificador/main.py) |
| [Consulta do histórico](img/C3-Componentes-Consulta-Desvios.png) | Quem valida os filtros e busca os desvios? | [consulta/main.py](../../functions/consulta/main.py) |
| [Painel do operador](img/C3-Componentes-Painel.png) | Como se ligam login, cadastros e consulta? | [painel/app.py](../../painel/app.py) |

O nível C4 reúne os diagramas dos cinco módulos, os campos das mensagens e os testes correspondentes. [Abrir diagramas de código](codigo.md)

## Fluxos em execução

| Abrir diagrama | O que acompanhar |
|---|---|
| [Da leitura fora da faixa ao alerta](img/Fluxo-1-Alerta-de-Desvio.png) | A primeira pressão fora da faixa abre um episódio. As leituras seguintes também entram no histórico. |
| [Entrega do alerta por e-mail](img/Fluxo-2-Envio-do-Email.png) | A tarefa chega ao notificador, que seleciona os destinatários e chama a Gmail API. |
| [Aviso e cadastro de um sensor desconhecido](img/Fluxo-3-Sensor-Sem-Cadastro.png) | O detector abre uma pendência e o operador a resolve no painel. |
| [Consulta de desvios pelo painel](img/Fluxo-4-Consulta-de-Desvios.png) | O painel envia os filtros à API privada, que lê o histórico. |

## Implantação

A visão física localiza as funções, filas, banco e painel nas regiões do Google Cloud. O panorama mostra as fronteiras entre os sistemas. [Implantação no GCP](img/Implantacao-GCP.png) · [Panorama do saneamento](img/Panorama-Saneamento.png)

Para atualizar as imagens após editar o modelo, execute `bash scripts/gerar_diagramas.sh` com o Docker ativo. [Modelo Structurizr](workspace.dsl)
