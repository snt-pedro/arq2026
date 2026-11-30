# Decisões arquiteturais (ADRs)

Cada decisão segue o formato: **contexto** (o problema), **decisão** (o que fizemos) e **consequências** (o que ganhamos e o que aceitamos perder).

| # | Decisão | Situação |
|---|---|---|
| 1 | [Estilos: Serverless + Orientado a Eventos](#adr-1-estilos-serverless--orientado-a-eventos) | Aceita |
| 2 | [Cloud Tasks como canal dos eventos](#adr-2-cloud-tasks-como-canal-dos-eventos) | Aceita |
| 3 | [Entrega "ao menos uma vez" e idempotência](#adr-3-entrega-ao-menos-uma-vez-e-idempotência) | Aceita |
| 4 | [Faixas, sensores e destinatários no Firestore](#adr-4-faixas-sensores-e-destinatários-no-firestore) | Aceita |
| 5 | [Sensor sem cadastro: descarta e avisa uma vez](#adr-5-sensor-sem-cadastro-descarta-e-avisa-uma-vez) | Aceita |
| 6 | [E-mail pela Gmail API](#adr-6-e-mail-pela-gmail-api) | Aceita |
| 7 | [Segurança: tudo privado e permissões mínimas](#adr-7-segurança-tudo-privado-e-permissões-mínimas) | Aceita |
| 8 | [Painel em us-central1](#adr-8-painel-em-us-central1) | Aceita |
| 9 | [CI/CD sem chave JSON](#adr-9-cicd-sem-chave-json) | Aceita |
| 10 | [O Detector grava o histórico de desvios](#adr-10-o-detector-grava-o-histórico-de-desvios) | Aceita (era a Q1) |
| 11 | [Diagramas C2/C3 estáticos, banco por serviço e Notificação à parte](#adr-11-diagramas-c2c3-estáticos-banco-por-serviço-e-notificação-à-parte) | Aceita |
| 12 | [Um e-mail por episódio de desvio](#adr-12-um-e-mail-por-episódio-de-desvio) | Aceita (era a Q2) |

---

## ADR 1: Estilos: Serverless + Orientado a Eventos

**Contexto.** O domínio sorteado foi *Monitoramento Climático / IoT*, indicado para Event-Driven e Serverless. Aplicamos ao saneamento de Quixadá: sensores na rede de água medem pH, cloro, turbidez, pressão e vazão. As leituras chegam em rajadas (a cada 5 min) e ficam paradas no resto do tempo.

**Decisão.** Usar os dois estilos juntos:

- **Orientado a eventos:** cada leitura e cada alerta é um evento. Processadores independentes (simulador → detector → notificador) se comunicam só por filas persistentes, de forma assíncrona.
- **Serverless:** cada processador é uma Cloud Run function (FaaS). Filas, banco, agendador e cofre são serviços gerenciados (BaaS). A equipe não cria nem mantém nenhum servidor.

**Consequências.**

- (+) Paga só pelo uso. Sem leituras, nenhuma instância fica ligada (escala a zero).
- (+) Cada Function escala sozinha e pode ser publicada separadamente.
- (+) Uma falha no notificador não para a detecção: os alertas esperam na fila.
- (-) **Cold start:** a primeira chamada após um tempo parado demora alguns segundos. Aceitável: um alerta de saneamento não precisa chegar em milissegundos.
- (-) **Dependência de provedor:** Cloud Tasks, Firestore e Secret Manager são do Google. A regra de negócio, porém, é Python comum, e o `functions-framework` é aberto.
- (-) Depurar é mais difícil, porque o caminho de uma leitura passa por várias Functions. Mitigação: logs estruturados em JSON com o campo `severity`.

## ADR 2: Cloud Tasks como canal dos eventos

**Contexto.** Precisávamos de um canal que (a) guardasse o evento até ele ser processado, (b) tentasse de novo em caso de erro, (c) chamasse Functions **privadas** com autenticação e (d) ajudasse a evitar alertas duplicados. As opções no GCP eram Pub/Sub e Cloud Tasks.

**Decisão.** Duas filas do Cloud Tasks: `fila-leituras` (simulador → detector) e `fila-alertas` (detector → notificador).

- A política de novas tentativas é configurada por fila: até 20 tentativas, espera de 10 s a 5 min.
- A entrega é por HTTP *push* com token OIDC da conta `sa-invocador`.
- Uma tarefa pode ter **nome**. Um nome repetido é recusado, e usamos isso para não duplicar alertas (ADR 3).

**Consequências.**

- (+) Fila persistente: o evento só sai da fila quando o consumidor responde 2xx. É a técnica de "filas persistentes" contra perda de dados vista em aula.
- (-) **Canal ponto a ponto:** o produtor conhece o endereço do consumidor (`URL_DATA_DRIFT`, `URL_NOTIFICADOR`). Por isso a topologia é uma **cadeia de processadores ligados por filas**, e não um *broker* de publicação e assinatura. Para um segundo consumidor do mesmo evento, o produtor precisaria criar uma segunda tarefa. Com Pub/Sub, bastaria uma nova assinatura (ver ADR 10).
- (-) Não há *dead-letter queue*. Depois de 20 tentativas (cerca de 1h15), a tarefa é descartada e só sobra o registro no log.

## ADR 3: Entrega "ao menos uma vez" e idempotência

**Contexto.** Com novas tentativas, o mesmo evento pode chegar mais de uma vez. Algumas falhas são temporárias (Firestore fora do ar), outras são permanentes (leitura malformada).

**Decisão.**

- **Erro temporário:** a exceção vira resposta 5xx e a fila tenta de novo.
- **Erro permanente** (leitura inválida, sensor sem cadastro, sensor inativo): responde 200 e registra no log. Tentar de novo não resolveria.
- **Alerta sem duplicar:** o nome da tarefa de alerta é um hash de `sensor|tipo|timestamp`. Se a mesma leitura for reprocessada, o Cloud Tasks recusa o nome repetido.
- **Sem destinatário cadastrado:** o notificador responde 503, para o alerta não se perder enquanto ninguém é cadastrado.

**Consequências.**

- (+) A fila repete a entrega durante a política de tentativas configurada.
- (-) Se o notificador cair **depois** de enviar e **antes** de responder, o e-mail sai duas vezes. É o custo aceito dessa garantia.
- (-) A proteção por nome de tarefa vale só durante a janela de deduplicação do Cloud Tasks, não para sempre.

## ADR 4: Faixas, sensores e destinatários no Firestore

**Contexto.** As faixas aceitáveis mudam (norma nova, ajuste de operação) e os sensores são instalados e retirados. Valores fixos no código exigiriam um novo deploy a cada mudança.

**Decisão.** Tudo fica no Firestore e é editado pelo Painel do Operador: `tipos_medida` (faixa por tipo), `sensores`, `destinatarios` e `operadores`. O script `05_popular_firestore.py` faz só a carga inicial. As faixas iniciais seguem a Portaria GM/MS 888/2021 (água tratada) e a NBR 12218 (pressão na rede).

**Consequências.**

- (+) Uma nova faixa vale já na próxima leitura, sem deploy.
- (-) O detector faz duas leituras no Firestore por evento (sensor e tipo). O volume é baixo, então o custo é aceitável.
- (-) Um banco compartilhado entre as Functions as torna um único **quantum** de implantação: uma mudança de esquema afeta várias delas.

## ADR 5: Sensor sem cadastro: descarta e avisa uma vez

**Contexto.** Um sensor recém-instalado pode começar a enviar dados antes de ser cadastrado. Sem faixa conhecida, a leitura não pode ser avaliada. Um e-mail por leitura lotaria a caixa do operador.

**Decisão.** A leitura é descartada. O sensor é registrado em `sensores_pendentes` numa **transação** do Firestore, e o operador recebe **um** aviso por episódio. O episódio termina quando o painel cadastra o sensor (a pendência vira `resolvido`). Se o sensor for descadastrado e voltar a enviar, começa um novo episódio e o aviso é enviado de novo.

**Consequências.**

- (+) O operador é avisado sem ser inundado e vê as pendências no painel.
- (-) As leituras desse sensor antes do cadastro são perdidas de propósito.

## ADR 6: E-mail pela Gmail API

**Contexto.** O alerta precisa chegar por e-mail. As opções eram SMTP com senha de app ou a Gmail API.

**Decisão.** Usar a Gmail API com OAuth e o escopo mínimo `gmail.send`. O *refresh token* da conta `saneamento.quixada@gmail.com` fica no Secret Manager (`gmail-oauth`). O app OAuth está publicado, então o token não expira por tempo.

**Consequências.**

- (+) Nenhuma senha no código nem em variável de ambiente. O acesso pode ser revogado na conta Google.
- (+) Comunicação por HTTPS, igual ao resto do sistema.
- (-) Depende de uma conta Gmail e das cotas de envio dela.

## ADR 7: Segurança: tudo privado e permissões mínimas

**Decisão.**

- Todas as Functions são privadas (`--no-allow-unauthenticated`). Só `sa-invocador` (Scheduler e Cloud Tasks) as chama; a consulta é chamada só por `sa-painel`.
- Contas de serviço com o mínimo: `sa-funcoes` (enfileira, lê e grava Firestore, lê o segredo); `sa-consulta` (apenas `datastore.viewer`: nem um erro no código consegue gravar).
- Painel: login com Google (OIDC). O e-mail precisa estar ativo em `operadores`, e isso é conferido **a cada requisição**: um operador desativado perde o acesso na hora. Todo POST exige token CSRF.

**Consequências.** (+) Um invasor não consegue injetar leituras nem disparar e-mails chamando as URLs. (-) Para testar uma Function à mão, é preciso um token de identidade.

## ADR 8: Painel em us-central1

**Contexto.** Queríamos o painel num domínio próprio (`painel.pedrosantana.com.br`). O mapeamento de domínio do Cloud Run não existe em `southamerica-east1`.

**Decisão.** O painel roda em `us-central1`. O resto continua em São Paulo.

**Consequências.** (-) Cada acesso do painel ao Firestore cruza regiões e fica um pouco mais lento. Para uma tela de administração, é imperceptível.

## ADR 9: CI/CD sem chave JSON

**Decisão.** O GitHub Actions roda ruff, pytest e shellcheck em todo push e pull request. Em push na `main`, publica só o que mudou (Functions e/ou painel). A autenticação no GCP usa Workload Identity Federation, restrita a `snt-pedro/arq2026` na `main`. Filas, contas, segredos, Scheduler e domínio continuam nos scripts manuais (`scripts/00` a `14`), todos idempotentes.

**Consequências.** (+) Nenhuma credencial no repositório. (-) Mudança de infraestrutura exige rodar o script à mão.

---

## ADR 10: O Detector grava o histórico de desvios

**Contexto.** A Function `consulta` e a aba *Desvios* do painel liam a coleção `desvios`, mas nenhuma parte do fluxo gravava nela: só havia dados de exemplo (`scripts/14_desvios_exemplo.py`). Na demonstração, um desvio chegava por e-mail mas não aparecia na aba. As opções eram: (A) o detector grava; (B) uma nova Function `historico` atrás de uma terceira fila; (C) trocar a `fila-alertas` por um tópico Pub/Sub com duas assinaturas.

**Decisão.** Opção A. Ao achar uma medida fora da faixa, `data_drift` grava `desvios/{id_alerta}` (função `registrar_desvio()`) e **depois** enfileira o alerta.

- Cada documento usa o ID da sua leitura (`id_tarefa("alerta", sensor, tipo, timestamp)`). A tarefa usa o ID da leitura que abriu o episódio (ADR 12).
- A gravação usa `create()`: se o documento já existe (entrega repetida), segue sem sobrescrever o `detectado_em` original.
- O documento guarda os dados da medição, seus limites, o instante da detecção e `situacao` (`acima` ou `abaixo`), o formato que a `consulta` e o script 14 já usavam.
- A conta `sa-funcoes` já tinha `roles/datastore.user`, e os índices do `scripts/13_firestore_indices.sh` já cobrem as consultas. Não foi preciso mudar infraestrutura.

**Consequências.**

- (+) O C2 fica coerente: o Banco de Desvios tem um dono (o Detector), e a Consulta só lê.
- (+) Gravar antes de enfileirar: se a fila falhar, a nova tentativa acha o desvio gravado e só enfileira o alerta. A nova tentativa preserva o registro original.
- (-) O detector passa a ter duas responsabilidades de saída (histórico e alerta). Para um terceiro consumidor do desvio, a opção C (Pub/Sub) volta a ser a melhor.
- (-) Se o alerta nunca for enfileirado (20 tentativas esgotadas), o desvio aparece na aba, mas o e-mail não sai. Aceitável: a aba passa a ser a fonte de verdade.

## ADR 11: Diagramas C2/C3 estáticos, banco por serviço e Notificação à parte

**Contexto.** Orientações do professor para os diagramas: (1) diagramas de container e de componentes devem ser **estáticos**; (2) o diagrama de containers deve mostrar o **banco de dados por serviço**; (3) o envio de e-mail deve aparecer como **serviço externo** ao sistema principal. O modelo tinha um único "Banco de Dados" compartilhado, rótulos de componentes com condições ("primeira vez no episódio...") e um diagrama dinâmico de componentes.

**Decisão.**

- **Estático:** nas visões C2 e C3, cada seta diz só quem depende de quem e para quê ("Usa para publicar alertas", "Lê sensores e faixas"). Ordem e condições ficam nas visões dinâmicas `Fluxo-*`, só no nível de containers. A visão `Fluxo-Alerta-Componentes` foi removida.
- **Banco por serviço (lógico):** o Firestore aparece como seis bancos, cada um com um dono: Cadastro da Rede (`tipos_medida`, `sensores`; Painel), Pendências (`sensores_pendentes`; Detector), Acesso (`operadores`; Painel), Desvios (`desvios`; Detector), Estado dos Sensores (`estado_sensores`; Detector, ver ADR 12) e Destinatários (`destinatarios`; Notificador). **Fisicamente, continuam no mesmo banco `(default)`**, como mostra a visão de Implantação.
- **Notificação à parte:** a fila de alertas, o Notificador, o Banco de Destinatários e o Cofre formam o sistema **Serviço de Notificação por E-mail**. O Detector conhece a fila de entrada e a URL de destino. O Painel também acessa os destinatários no Firestore. O Gmail continua como sistema externo.

**Consequências.**

- (+) O C2 mostra quem é dono de cada dado, e o acoplamento pelo banco fica visível.
- (-) Duas exceções ficam visíveis de propósito: o Painel grava no Banco de Destinatários (de outro sistema), e o Painel marca pendências como resolvidas no banco do Detector. Corrigir isso exigiria APIs entre os serviços.
- (-) Bancos lógicos não isolam de verdade: qualquer conta com acesso ao Firestore lê todas as coleções. Separar em bancos nomeados do Firestore seria o próximo passo.

## ADR 12: Um e-mail por episódio de desvio

**Contexto.** Cada leitura fora da faixa gerava um e-mail. Um sensor que ficasse fora da faixa gerava um e-mail a cada 5 minutos, até voltar ao normal. As opções eram: (a) o detector só alerta na **mudança** de normal para fora da faixa, guardando o último estado do sensor; (b) o notificador manda no máximo um e-mail por sensor a cada X minutos.

**Decisão.** Opção (a). O Detector guarda o estado de cada sensor em `estado_sensores/{sensor}` (Banco de Estado dos Sensores, dono: Detector), numa transação:

- **Episódio:** começa quando o sensor sai da faixa e termina quando uma leitura volta para dentro dela. O Detector solicita um alerta por episódio. O envio pelo Gmail tem a limitação descrita no ADR 3.
- Toda leitura fora da faixa continua indo para o histórico (`desvios`). Só o e-mail deixa de se repetir.
- A tarefa do alerta tem o nome da **primeira** leitura do episódio (`id_alerta` guardado no estado). O episódio só é marcado como avisado (`operador_avisado`) **depois** de enfileirado, como em `sensores_pendentes` (ADR 5). Se a fila falhar, a próxima leitura ou a nova tentativa enfileira de novo, e a fila reconhece o nome da tarefa.
- A fila não garante ordem: uma leitura mais antiga que a última vista (`ultimo_timestamp`) não muda o estado.

**Consequências.**

- (+) Fim da enxurrada: um sensor fora da faixa por horas mantém o mesmo episódio e a mesma tarefa de alerta.
- (+) A regra fica no domínio (Detector), e o Notificador continua simples.
- (-) Uma gravação a mais no Firestore por leitura válida. Na escala do projeto (poucos sensores a cada 5 min), o custo é desprezível.
- (-) Se o sensor oscilar em torno do limite (fora, dentro, fora...), cada saída é um novo episódio. Uma margem de tolerância (histerese) resolveria, se for preciso.
