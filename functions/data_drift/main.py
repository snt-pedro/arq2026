"""Detector de Desvios (Data Drift).

Recebe uma leitura da fila de leituras (Cloud Tasks), confere se o sensor está
cadastrado e se a medida está dentro da faixa do seu tipo. Se estiver fora,
coloca um alerta na fila de alertas.

Como a entrega é "ao menos uma vez", a mesma leitura pode chegar mais de uma
vez. Por isso:
  - Erros TEMPORÁRIOS (Firestore ou Cloud Tasks fora do ar) geram exceção ->
    resposta 500 -> a fila tenta de novo.
  - Erros PERMANENTES (leitura inválida, sensor não cadastrado) respondem 200
    e são registrados no log: tentar de novo não resolveria.
  - O alerta recebe um nome derivado da leitura. Se a leitura for reprocessada,
    o Cloud Tasks recusa o nome repetido e o alerta não é duplicado.

Histórico: cada desvio também é gravado em `desvios/{id do alerta}`, a coleção
que a Function `consulta` e a aba Desvios do painel leem (ADR 10). O ID é o
mesmo nome da tarefa do alerta, então reprocessar a leitura não duplica nada.

Episódios (ADR 12): um sensor que fica fora da faixa gera UM e-mail, não um a
cada leitura. O estado de cada sensor fica em `estado_sensores/{sensor}`. O
e-mail sai quando o sensor passa de normal para fora da faixa; as leituras
seguintes ainda fora vão só para o histórico. Ao voltar para a faixa, o
episódio termina, e a próxima saída gera um novo e-mail.

Sensor não cadastrado: a leitura é descartada, mas o sensor é registrado em
`sensores_pendentes` e o operador recebe UM aviso por sensor (não um por
leitura). Se o sensor for cadastrado e depois descadastrado, avisa de novo.
O Painel do Operador usa essa coleção para mostrar o que falta cadastrar.
"""
import hashlib
import json
import os
from datetime import UTC, datetime

import functions_framework
from google.api_core.exceptions import AlreadyExists
from google.cloud import firestore, tasks_v2

PROJECT_ID = os.environ["PROJECT_ID"]
REGIAO = os.environ["REGIAO"]
FILA_ALERTAS = os.environ.get("FILA_ALERTAS", "fila-alertas")
URL_NOTIFICADOR = os.environ["URL_NOTIFICADOR"]
SA_INVOCADOR = os.environ["SA_INVOCADOR"]

CAMPOS_OBRIGATORIOS = ("sensor", "tipo", "medida", "unidade", "timestamp")
CAMPOS_DESVIO = (
    "sensor", "tipo", "nome_tipo", "medida", "unidade", "min", "max", "local", "timestamp", "detectado_em",
)

db = firestore.Client(project=PROJECT_ID)
tasks = tasks_v2.CloudTasksClient()
CAMINHO_FILA = tasks.queue_path(PROJECT_ID, REGIAO, FILA_ALERTAS)


def log(severidade: str, mensagem: str, **campos) -> None:
    print(json.dumps({"severity": severidade, "message": mensagem, **campos}, ensure_ascii=False, default=str))


def descartar(motivo: str, **campos):
    log("WARNING", f"Leitura descartada: {motivo}", **campos)
    return f"descartada: {motivo}", 200


def id_tarefa(prefixo: str, *partes) -> str:
    chave = "|".join(str(p) for p in partes)
    return f"{prefixo}-" + hashlib.sha256(chave.encode("utf-8")).hexdigest()[:32]


def enfileirar_alerta(alerta: dict, id_alerta: str) -> bool:
    """Retorna False se uma tarefa com esse nome já tinha sido enfileirada."""
    tarefa = tasks_v2.Task(
        name=tasks.task_path(PROJECT_ID, REGIAO, FILA_ALERTAS, id_alerta),
        http_request=tasks_v2.HttpRequest(
            http_method=tasks_v2.HttpMethod.POST,
            url=URL_NOTIFICADOR,
            headers={"Content-Type": "application/json"},
            body=json.dumps(alerta).encode("utf-8"),
            oidc_token=tasks_v2.OidcToken(
                service_account_email=SA_INVOCADOR,
                audience=URL_NOTIFICADOR,
            ),
        ),
    )
    try:
        tasks.create_task(parent=CAMINHO_FILA, task=tarefa)
        return True
    except AlreadyExists:
        return False


def registrar_desvio(id_alerta: str, alerta: dict) -> bool:
    """Grava o desvio no histórico. Retorna False se ele já estava gravado.

    Usa create() (e não set()) para que uma entrega repetida não sobrescreva o
    `detectado_em` original. Qualquer outro erro sobe e vira 500.
    """
    desvio = {campo: alerta[campo] for campo in CAMPOS_DESVIO}
    desvio["situacao"] = "abaixo" if alerta["medida"] < alerta["min"] else "acima"
    try:
        db.collection("desvios").document(id_alerta).create(desvio)
        return True
    except AlreadyExists:
        return False


@firestore.transactional
def _atualizar_estado(transacao, ref, leitura: dict, fora: bool, id_alerta: str) -> dict:
    """Atualiza o estado do sensor com a leitura, de forma atômica.

    Leitura mais antiga que a última vista (a fila não garante ordem) não muda
    nada. A mesma leitura reprocessada também não abre um novo episódio.
    """
    snap = ref.get(transaction=transacao)
    atual = snap.to_dict() if snap.exists else {"fora_da_faixa": False}
    momento = leitura["timestamp"]
    ultimo = atual.get("ultimo_timestamp")
    if ultimo is not None and momento <= ultimo:
        return atual

    if fora and not atual.get("fora_da_faixa"):
        novo = {
            "fora_da_faixa": True,
            "inicio_episodio": momento,
            "id_alerta": id_alerta,
            "operador_avisado": False,
            "episodios": atual.get("episodios", 0) + 1,
        }
    elif not fora and atual.get("fora_da_faixa"):
        novo = {"fora_da_faixa": False, "fim_episodio": momento}
    else:
        novo = {}
    estado = {**atual, **novo, "ultimo_timestamp": momento}
    transacao.set(ref, estado)
    return estado


def atualizar_estado(leitura: dict, fora: bool, id_alerta: str) -> dict:
    ref = db.collection("estado_sensores").document(str(leitura["sensor"]))
    return _atualizar_estado(db.transaction(), ref, leitura, fora, id_alerta)


def marcar_avisado(sensor: str) -> None:
    db.collection("estado_sensores").document(sensor).update({"operador_avisado": True})


@firestore.transactional
def _atualizar_pendente(transacao, ref, leitura: dict, agora: str) -> dict:
    """Cria, reabre ou atualiza o registro do sensor pendente, de forma atômica."""
    snap = ref.get(transaction=transacao)
    atual = snap.to_dict() if snap.exists else None

    # Primeira vez, ou o sensor já tinha sido resolvido (cadastrado) e depois
    # foi descadastrado: começa um novo episódio, e o operador será avisado.
    if atual is None or atual.get("situacao") == "resolvido":
        dados = {
            "tipo_informado": leitura["tipo"],
            "primeira_leitura": leitura,
            "ultima_leitura": leitura,
            "visto_primeiro_em": agora,
            "visto_por_ultimo_em": agora,
            "quantidade_leituras": 1,
            "situacao": "pendente",
            "operador_avisado": False,
            "vezes_reaberto": (atual or {}).get("vezes_reaberto", -1) + 1,
        }
        transacao.set(ref, dados)
        return dados

    mudancas = {
        "ultima_leitura": leitura,
        "visto_por_ultimo_em": agora,
        "quantidade_leituras": atual.get("quantidade_leituras", 0) + 1,
        # Registros criados pela primeira versão não tinham "situacao".
        "situacao": atual.get("situacao", "pendente"),
    }
    transacao.update(ref, mudancas)
    return {**atual, **mudancas}


def registrar_sensor_pendente(leitura: dict) -> None:
    """Registra o sensor desconhecido e avisa o operador uma vez por episódio.

    Um episódio começa quando o sensor aparece sem cadastro e termina quando o
    painel marca o registro como "resolvido" (sensor cadastrado). Se o sensor
    for descadastrado e voltar a enviar dados, começa um novo episódio.

    Pensado para a entrega "ao menos uma vez": o aviso só é marcado como
    enviado DEPOIS de enfileirado. Se a Function cair no meio, a nova
    tentativa enfileira de novo, e o nome fixo da tarefa evita duplicar o aviso.
    """
    agora = datetime.now(UTC).isoformat()
    ref = db.collection("sensores_pendentes").document(str(leitura["sensor"]))
    pendente = _atualizar_pendente(db.transaction(), ref, leitura, agora)

    if pendente.get("operador_avisado"):
        return

    aviso = {
        "evento": "sensor_nao_cadastrado",
        "sensor": leitura["sensor"],
        "tipo": leitura["tipo"],
        "medida": leitura["medida"],
        "unidade": leitura["unidade"],
        "timestamp": leitura["timestamp"],
        "visto_primeiro_em": pendente["visto_primeiro_em"],
    }
    novo = enfileirar_alerta(aviso, id_tarefa("cadastro", leitura["sensor"], pendente["visto_primeiro_em"]))
    ref.update({"operador_avisado": True})
    log("WARNING", "Sensor não cadastrado: aviso enfileirado" if novo else "Sensor não cadastrado: aviso já existia",
        sensor=leitura["sensor"])


@functions_framework.http
def detectar(request):
    tentativa = request.headers.get("X-CloudTasks-TaskRetryCount", "0")
    leitura = request.get_json(silent=True)

    if not isinstance(leitura, dict) or any(c not in leitura for c in CAMPOS_OBRIGATORIOS):
        return descartar("formato inválido", corpo=leitura)
    try:
        medida = float(leitura["medida"])
    except (TypeError, ValueError):
        return descartar("medida não numérica", leitura=leitura)

    sensor_doc = db.collection("sensores").document(str(leitura["sensor"])).get()
    if not sensor_doc.exists:
        registrar_sensor_pendente(leitura)
        return descartar("sensor não cadastrado", leitura=leitura)
    sensor = sensor_doc.to_dict()
    if not sensor.get("ativo", False):
        return descartar("sensor inativo", leitura=leitura)
    if sensor.get("tipo") != leitura["tipo"]:
        return descartar("tipo diferente do cadastrado", leitura=leitura, tipo_cadastrado=sensor.get("tipo"))

    tipo_doc = db.collection("tipos_medida").document(leitura["tipo"]).get()
    if not tipo_doc.exists:
        return descartar("tipo de medida sem faixa cadastrada", leitura=leitura)
    faixa = tipo_doc.to_dict()
    minimo, maximo = float(faixa["min"]), float(faixa["max"])

    fora = not minimo <= medida <= maximo
    id_alerta = id_tarefa("alerta", leitura["sensor"], leitura["tipo"], leitura["timestamp"])
    estado = atualizar_estado(leitura, fora, id_alerta)

    if not fora:
        log("INFO", "Leitura dentro da faixa", leitura=leitura, tentativa=tentativa)
        return "ok", 200

    alerta = {
        **leitura,
        "medida": medida,
        "nome_tipo": faixa.get("nome", leitura["tipo"]),
        "min": minimo,
        "max": maximo,
        "local": sensor.get("local", ""),
        "detectado_em": datetime.now(UTC).isoformat(),
        "evento": "desvio",
    }
    # Grava antes de enfileirar: se a fila falhar, a nova tentativa acha o
    # desvio já gravado (sem duplicar) e só enfileira o alerta.
    registrar_desvio(id_alerta, alerta)

    # Um e-mail por episódio: só avisa se o episódio aberto ainda não foi avisado.
    if not estado.get("fora_da_faixa") or estado.get("operador_avisado"):
        log("INFO", "Desvio registrado sem novo e-mail (episódio já avisado ou leitura antiga)",
            alerta=alerta, id_alerta=id_alerta, tentativa=tentativa)
        return "desvio registrado", 200

    # O nome da tarefa é o do episódio, não o desta leitura: se o aviso falhou
    # e outra leitura chegar antes da nova tentativa, o e-mail ainda sai uma vez.
    id_alerta = estado["id_alerta"]
    novo = enfileirar_alerta(alerta, id_alerta)
    marcar_avisado(str(leitura["sensor"]))
    log(
        "WARNING",
        "Desvio detectado" if novo else "Desvio já tinha sido enfileirado (leitura repetida)",
        alerta=alerta,
        id_alerta=id_alerta,
        tentativa=tentativa,
    )
    return "alerta enfileirado", 200
