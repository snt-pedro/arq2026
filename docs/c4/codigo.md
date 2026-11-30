# C4 nível 4: Código

O Structurizr desenha os níveis 1 a 3 (`workspace.dsl`). O nível 4 fica aqui, em Mermaid, que o GitHub mostra como diagrama.

O código é Python organizado em funções, sem classes de domínio. Por isso cada diagrama de classes abaixo representa um **módulo** (`main.py` ou `app.py`) e as funções dele. Os nomes são os do código: dá para conferir um a um.

- `+` função de entrada (chamada pela fila, pelo Scheduler ou pelo navegador)
- `-` função interna do módulo

## 1. Formato dos eventos e dos dados

### Eventos que passam pelas filas

| Evento | Fila | Produtor → Consumidor | Campos |
|---|---|---|---|
| Leitura | `fila-leituras` | simulador → data-drift | `sensor`, `tipo`, `medida`, `unidade`, `timestamp` |
| Alerta de desvio | `fila-alertas` | data-drift → notificador | os da leitura + `evento: "desvio"`, `nome_tipo`, `min`, `max`, `local`, `detectado_em` |
| Aviso de sensor sem cadastro | `fila-alertas` | data-drift → notificador | `evento: "sensor_nao_cadastrado"`, `sensor`, `tipo`, `medida`, `unidade`, `timestamp`, `visto_primeiro_em` |

Exemplo de alerta de desvio:

```json
{
  "evento": "desvio",
  "sensor": "ph-eta-01",
  "tipo": "ph",
  "nome_tipo": "pH",
  "medida": 10.2,
  "unidade": "pH",
  "min": 6.0,
  "max": 9.5,
  "local": "ETA Quixadá - saída do tratamento",
  "timestamp": "2026-11-22T14:03:00+00:00",
  "detectado_em": "2026-11-22T14:03:01+00:00"
}
```

Todos os instantes são texto ISO 8601 em UTC. Assim, comparar os textos equivale a comparar as datas, e a consulta usa isso no filtro `desde`.

### Modelo de dados

```mermaid
classDiagram
    direction LR

    class Leitura {
        <<evento: fila-leituras>>
        +str sensor
        +str tipo
        +float medida
        +str unidade
        +str timestamp
    }
    class Alerta {
        <<evento: fila-alertas>>
        +str evento = desvio
        +str nome_tipo
        +float min
        +float max
        +str local
        +str detectado_em
    }
    class AvisoCadastro {
        <<evento: fila-alertas>>
        +str evento = sensor_nao_cadastrado
        +str visto_primeiro_em
    }
    class TipoMedida {
        <<Firestore: tipos_medida/id>>
        +str nome
        +str unidade
        +float min
        +float max
    }
    class Sensor {
        <<Firestore: sensores/id>>
        +str tipo
        +str local
        +bool ativo
    }
    class SensorPendente {
        <<Firestore: sensores_pendentes/id>>
        +str situacao  pendente ou resolvido
        +bool operador_avisado
        +int quantidade_leituras
        +int vezes_reaberto
        +str visto_primeiro_em
        +dict ultima_leitura
    }
    class Destinatario {
        <<Firestore: destinatarios/email>>
        +str nome
        +bool ativo
        +list eventos
    }
    class Operador {
        <<Firestore: operadores/email>>
        +str nome
        +bool ativo
    }
    class EstadoSensor {
        <<Firestore: estado_sensores/sensor>>
        +bool fora_da_faixa
        +str inicio_episodio
        +str id_alerta
        +bool operador_avisado
        +int episodios
        +str ultimo_timestamp
    }
    class Desvio {
        <<Firestore: desvios/id>>
        +str sensor
        +str tipo
        +str nome_tipo
        +float medida
        +str unidade
        +float min
        +float max
        +str local
        +str situacao  acima ou abaixo
        +str timestamp
        +str detectado_em
    }

    Alerta ..> Leitura : copia os campos
    Desvio ..> Alerta : registra medida e limites da leitura
    EstadoSensor ..> Sensor : um por sensor
    EstadoSensor ..> Alerta : um por episódio
    AvisoCadastro ..> Leitura : copia os campos
    Sensor --> TipoMedida : tipo
    Leitura ..> Sensor : sensor
    SensorPendente ..> Leitura : sensor sem cadastro
    Destinatario ..> Alerta : recebe se evento estiver na lista
```

Os campos de auditoria (`atualizado_por`, `atualizado_em`, `cadastrado_por`...) que o painel grava foram omitidos.

> A coleção `desvios` é gravada pelo Detector (`registrar_desvio()`) e lida pela Function `consulta`. Cada leitura fora da faixa tem um ID derivado de sensor, tipo e instante. A tarefa de alerta usa o ID da primeira leitura do episódio. Ver o ADR 10 em [`../decisoes-arquiteturais.md`](../decisoes-arquiteturais.md).

## 2. Simulador (`functions/simulador/main.py`)

```mermaid
classDiagram
    direction LR
    class simulador["simulador/main.py"] {
        <<módulo>>
        +simular(request) dict, int
        -gerar_medida(minimo, maximo) float
        -enfileirar(leitura) None
        -log(severidade, mensagem, campos) None
    }
    class CloudTasksClient {
        <<google-cloud-tasks>>
        +create_task(parent, task)
    }
    class FirestoreClient {
        <<google-cloud-firestore>>
        +collection(nome)
    }
    simulador ..> FirestoreClient : lê tipos_medida e sensores ativos
    simulador ..> CloudTasksClient : cria tarefa em fila-leituras
```

`simular()` chama `gerar_medida()` uma vez por sensor ativo e `enfileirar()` para cada leitura. Com probabilidade `PROB_SENSOR_NOVO`, envia também a leitura de um sensor `novo-<tipo>-1..3`, que não tem cadastro.

## 3. Detector de Desvios (`functions/data_drift/main.py`)

```mermaid
classDiagram
    direction LR
    class data_drift["data_drift/main.py"] {
        <<módulo>>
        +detectar(request) str, int
        -descartar(motivo, campos) str, int
        -registrar_sensor_pendente(leitura) None
        -_atualizar_pendente(transacao, ref, leitura, agora) dict
        -registrar_desvio(id_alerta, alerta) bool
        -atualizar_estado(leitura, fora, id_alerta) dict
        -_atualizar_estado(transacao, ref, leitura, fora, id_alerta) dict
        -marcar_avisado(sensor) None
        -enfileirar_alerta(alerta, id_alerta) bool
        -id_tarefa(prefixo, partes) str
        -log(severidade, mensagem, campos) None
    }
    class CloudTasksClient {
        <<google-cloud-tasks>>
        +create_task(parent, task)
    }
    class FirestoreClient {
        <<google-cloud-firestore>>
        +collection(nome)
        +transaction()
    }
    data_drift ..> FirestoreClient : lê sensores e tipos_medida, grava sensores_pendentes, desvios e estado_sensores
    data_drift ..> CloudTasksClient : cria tarefa nomeada em fila-alertas
```

Decisões dentro de `detectar()`, na ordem:

1. Corpo sem os 5 campos ou medida não numérica → `descartar()` (200).
2. Sensor não existe → `registrar_sensor_pendente()` e `descartar()` (200).
3. Sensor inativo, tipo diferente do cadastrado ou tipo sem faixa → `descartar()` (200).
4. Atualiza o estado do sensor com `atualizar_estado()` (transação em `estado_sensores`). Leitura mais antiga que a última vista não muda nada. Sensor normal que sai da faixa abre um episódio; sensor fora que volta fecha o episódio.
5. `min <= medida <= max` → só log (200).
6. Fora da faixa → `registrar_desvio()` grava `desvios/{id_alerta}` com `create()` (se já existe, segue). Toda leitura fora da faixa entra no histórico.
7. Se o episódio já foi avisado → "desvio registrado", sem e-mail (200). Senão → `enfileirar_alerta()` com o `id_alerta` da **primeira** leitura do episódio e, depois, `marcar_avisado()` (200). O detector solicita um alerta por episódio (ADR 12).

Em uma nova tentativa, o ID da leitura evita duplicar o histórico e o nome da tarefa protege o enfileiramento. O e-mail pode se repetir se o Gmail aceitar o envio e a função falhar antes de responder à fila (ADR 3).

Qualquer exceção do Firestore ou do Cloud Tasks não é tratada de propósito: vira 500 e a fila tenta de novo.

## 4. Notificador (`functions/notificador/main.py`)

```mermaid
classDiagram
    direction LR
    class notificador["notificador/main.py"] {
        <<módulo>>
        +notificar(request) str, int
        -destinatarios(evento) list
        -montar_email_desvio(alerta, para) EmailMessage
        -montar_email_cadastro(aviso, para) EmailMessage
        -novo_email(para, assunto) EmailMessage
        -hora_local(iso) str
        -gmail() Resource
        -log(severidade, mensagem, campos) None
    }
    class SecretManagerClient {
        <<google-cloud-secret-manager>>
        +access_secret_version(name)
    }
    class GmailAPI {
        <<google-api-python-client>>
        +messages.send(userId, body)
    }
    class FirestoreClient {
        <<google-cloud-firestore>>
        +collection(nome)
    }
    notificador ..> FirestoreClient : lê destinatarios
    notificador ..> SecretManagerClient : lê gmail-oauth (1 vez por instância)
    notificador ..> GmailAPI : envia a mensagem
```

## 5. Consulta de Desvios (`functions/consulta/main.py`)

```mermaid
classDiagram
    direction LR
    class consulta["consulta/main.py"] {
        <<módulo>>
        +consultar(request) dict, int
        -montar_consulta(args) Query
        -ler_limite(texto) int
        -ler_desde(texto) str
        -log(severidade, mensagem, campos) None
    }
    class ParametroInvalido {
        <<exceção>>
    }
    class FirestoreClient {
        <<google-cloud-firestore>>
        +collection(nome)
    }
    ParametroInvalido --|> ValueError
    consulta ..> ParametroInvalido : lança (vira 400)
    consulta ..> FirestoreClient : só lê desvios
```

## 6. Painel do Operador (`painel/app.py`)

```mermaid
classDiagram
    direction TB
    class Seguranca["Segurança"] {
        <<seção de app.py>>
        +login()
        +callback()
        +logout()
        -operador_ativo(email) bool
        -sessao_valida() bool
        -login_obrigatorio(rota) decorador
        -verificar_csrf() before_request
    }
    class GestaoRede["Faixas e Sensores"] {
        <<seção de app.py>>
        +painel()
        +salvar_tipo()
        +excluir_tipo(id_tipo)
        +salvar_sensor()
        +excluir_sensor(id_sensor)
        -resolver_pendente(id_sensor) bool
    }
    class GestaoPessoas["Destinatários e Operadores"] {
        <<seção de app.py>>
        +salvar_destinatario()
        +excluir_destinatario(email)
        +adicionar_operador()
        +alternar_operador(email)
    }
    class PaginasPublicas["Páginas Públicas"] {
        <<seção de app.py>>
        +inicio()
        +privacidade()
        +termos()
    }
    class AbaDesvios["Aba Desvios"] {
        <<seção de app.py>>
        +desvios()
        -buscar_desvios(filtros) list
    }
    class ConsultaIndisponivel {
        <<exceção>>
    }
    class FiltroInvalido {
        <<exceção>>
    }
    GestaoRede ..> Seguranca : @login_obrigatorio
    GestaoPessoas ..> Seguranca : @login_obrigatorio
    AbaDesvios ..> Seguranca : @login_obrigatorio
    AbaDesvios ..> ConsultaIndisponivel : lança
    AbaDesvios ..> FiltroInvalido : lança
```

`+` aqui é uma rota HTTP do Flask. As Páginas Públicas não usam `@login_obrigatorio`. `painel()` é a tela principal, que lista tudo o que as seções editam. As telas ficam em `painel/templates/` (Jinja2).

## 7. Sequência do fluxo principal (leitura fora da faixa até o e-mail)

```mermaid
sequenceDiagram
    autonumber
    participant SCH as Cloud Scheduler
    participant SIM as simulador.simular()
    participant FL as fila-leituras
    participant DD as data_drift.detectar()
    participant FS as Firestore
    participant FA as fila-alertas
    participant NT as notificador.notificar()
    participant SM as Secret Manager
    participant GM as Gmail API

    SCH->>SIM: POST a cada 5 min (token OIDC)
    SIM->>FS: tipos_medida e sensores ativos
    loop cada sensor ativo
        SIM->>FL: create_task(leitura)
    end
    SIM-->>SCH: 200 {leituras_enfileiradas}

    FL->>DD: POST leitura (token OIDC)
    DD->>FS: sensores/{id} e tipos_medida/{tipo}
    DD->>FS: estado_sensores/{sensor} (transação: abre ou fecha o episódio)
    alt dentro da faixa
        DD-->>FL: 200 ok
    else fora da faixa
        DD->>FS: desvios/{id_alerta}.create(desvio)
        Note over DD,FS: já existe (entrega repetida): segue sem sobrescrever
        alt episódio já avisado
            DD-->>FL: 200 desvio registrado (sem e-mail)
        else sensor acabou de sair da faixa
            DD->>FA: create_task(nome = id_alerta do episódio)
            Note over DD,FA: nome repetido gera AlreadyExists: o alerta não duplica
            DD->>FS: estado_sensores/{sensor}.operador_avisado = true
            DD-->>FL: 200 alerta enfileirado
        end
    end

    FA->>NT: POST alerta (token OIDC)
    NT->>FS: destinatarios ativos do evento
    NT->>SM: gmail-oauth (só na 1ª chamada da instância)
    NT->>GM: messages.send
    NT-->>FA: 200 enviado
    Note over FL,NT: Falhas temporárias geram nova tentativa (até 20 tentativas no total)
```

## Como conferir no código

| Serviço | Exemplo que pode ser repetido com pytest |
|---|---|
| Simulador | Gera uma leitura por sensor ativo · [test_simulador_enfileira_uma_leitura_por_sensor_ativo](../../tests/test_functions.py) |
| Detector | Três leituras fora da faixa geram três registros e uma tarefa de alerta · [test_sensor_que_fica_fora_da_faixa_gera_um_email_por_episodio](../../tests/test_functions.py) |
| Notificador | Seleciona os destinatários inscritos no evento · [test_notificador_envia_so_para_destinatarios_do_evento](../../tests/test_functions.py) |
| Consulta | Devolve primeiro os desvios mais recentes · [test_lista_do_mais_recente_para_o_mais_antigo](../../tests/test_consulta.py) |
| Painel | A aba exibe o resultado da consulta · [test_desvios_mostra_o_que_a_consulta_devolve](../../tests/test_painel.py) |

Para repetir o exemplo do detector, execute `pytest -q tests/test_functions.py -k sensor_que_fica_fora_da_faixa`. Na demonstração com GCP, procure o mesmo sensor nas mensagens “Desvio detectado” do detector e “E-mail enviado” do notificador. Os comandos para ler os logs estão no [README](../../README.md).
