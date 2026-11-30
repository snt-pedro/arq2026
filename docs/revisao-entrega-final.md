# Revisão da entrega final · 30/11/2026

**Os quatro níveis do C4 têm diagramas.** O fluxo de IoT usa eventos nas filas e funções serverless no Google Cloud. O ponto a confirmar com o professor é o uso de sensores de saneamento para o tema Monitoramento Climático / IoT.

## Conferência pelo calendário

| Entrega | O que está no repositório | O que falta conferir |
|---|---|---|
| **16 e 17/11** · equipe, domínio, funcionalidades, estilos, repositório, contexto e containers | [README e funcionalidades](../README.md), [C1 e C2](c4/diagramas.md), [equipe e commits](divisao-atividades.md), [decisões 1 e 2](decisoes-arquiteturais.md) | Confirmar o acesso dos cinco integrantes no GitHub e se o professor aceita aplicar o tema climático à rede de água. |
| **23 e 24/11** · componentes e código | [C3 estático dos quatro serviços Python e do painel](c4/diagramas.md#componentes-por-serviço-c3-e-código-c4) e [C4 com funções e testes](c4/codigo.md) | C1 a C3 estão no Structurizr. O nível de código está em Mermaid e pode ser aberto no GitHub. Se o professor exigir também esse nível dentro do Structurizr, confirmar o formato com ele. |
| **01, 07 e 08/12** · implementação parcial, conformidade e apresentação | [Código das funções](../functions), [painel](../painel) e [fluxos em execução](c4/diagramas.md#fluxos-em-execução). Os 64 testes passaram localmente. | Publicar a revisão e abrir os diagramas pelo GitHub. Na demonstração, mostrar a mesma leitura no histórico e no e-mail recebido. |

As justificativas das escolhas e o mapa das cinco visões da aula de 4+1 também estão documentados. [Decisões arquiteturais](decisoes-arquiteturais.md) · [Visões lógica, desenvolvimento, processo, física e cenários](visoes-4+1.md)

## Ajustes e motivos

| Assunto | O que explicar | Onde conferir |
|---|---|---|
| Tema sorteado | O enunciado cita temperatura, umidade e pressão. A carga inicial usa pressão, vazão, pH, cloro e turbidez. Se o professor exigir as grandezas climáticas, o painel já permite cadastrar tipos, faixas, unidades e sensores para a demonstração. | [Carga inicial](../scripts/05_popular_firestore.py) e [README](../README.md) |
| Planos das cinco pessoas | Os planos previam Pub/Sub, ingestão HTTP e histórico em função separada. Na versão entregue, o simulador enfileira a leitura, o detector também grava o histórico e a consulta apenas lê. As duas filas do Cloud Tasks entregam tarefas por HTTPS. O painel consulta o histórico por HTTPS, de forma síncrona. | [Modelo C4](c4/workspace.dsl), [contratos das mensagens](c4/codigo.md) e [ADRs 2 e 10](decisoes-arquiteturais.md) |
| Nomes e setas | Cada figura tem um título de apresentação, como “Detector de desvios”. O C2 mostra serviços e dados. Cada C3 mostra as dependências internas de um serviço. Para narrar a ordem das chamadas, abrir “Da leitura fora da faixa ao alerta”. | [Índice com as imagens atualizadas](c4/diagramas.md) |
| Banco e e-mail | Os cilindros agrupam coleções de um único Firestore. O detector grava desvios e a consulta os lê. A equipe mantém o notificador no Cloud Run. O Gmail é o provedor externo que recebe a mensagem pronta. | [C2 do monitoramento](c4/img/C2-Containers-Monitoramento.png), [C2 da notificação](c4/img/C2-Containers-Notificacao.png) e [implantação](c4/img/Implantacao-GCP.png) |

## Um exemplo para os cinco explicarem

Na conferência local, uma leitura de **pH 10,2**, com faixa de **6 a 9,5**, gerou um registro no histórico e uma chamada simulada de envio. O teste de episódio verifica também que três leituras seguidas fora da faixa geram três registros e uma única tarefa de alerta. Uma falha depois do envio pelo Gmail pode repetir o e-mail. [Teste do episódio](../tests/test_functions.py) · [ADR 3](decisoes-arquiteturais.md#adr-3-entrega-ao-menos-uma-vez-e-idempotência)

| Quem apresenta | O que mostrar |
|---|---|
| Wendel | Abrir o contexto. Identificar o operador, os serviços da equipe e o Gmail. Na implantação, indicar o que o Google executa para a equipe. |
| Pedro | No simulador, mostrar de onde vêm sensor, medida e unidade e para qual fila segue a leitura. |
| Luiz Eduardo Borges | No detector, comparar 10,2 com 9,5 e apontar as duas saídas, o registro no histórico e a tarefa de alerta. |
| Luis Eduardo | No notificador, mostrar como o tipo de evento seleciona os destinatários. Na demonstração, abrir a mensagem recebida. |
| Guilherme | Na aba **Desvios**, filtrar o sensor e conferir a medida e o horário da leitura com os do e-mail. |

Para o ensaio na nuvem, usar um operador autorizado e um destinatário inscrito em desvios. O comando do Scheduler está no README. Como as medidas são sorteadas, disparar o agendador pode produzir apenas leituras normais. Os dados de exemplo do histórico servem apenas para mostrar a consulta. [Comandos de execução](../README.md#implantação-no-wsl)
