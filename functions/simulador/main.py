"""Simulador de Sensores.

Acionado pelo Cloud Scheduler. Para cada sensor ATIVO cadastrado no Firestore,
gera uma leitura {sensor, tipo, medida, unidade, timestamp} e a coloca na
fila de leituras. Às vezes (PROB_DESVIO) gera uma medida fora da faixa, para
exercitar o fluxo de alerta.
"""
import json
import os
import random
from datetime import datetime, timezone

import functions_framework
from google.cloud import firestore, tasks_v2
from google.cloud.firestore_v1.base_query import FieldFilter

PROJECT_ID = os.environ["PROJECT_ID"]
REGIAO = os.environ["REGIAO"]
FILA_LEITURAS = os.environ.get("FILA_LEITURAS", "fila-leituras")
URL_DATA_DRIFT = os.environ["URL_DATA_DRIFT"]
SA_INVOCADOR = os.environ["SA_INVOCADOR"]
PROB_DESVIO = float(os.environ.get("PROB_DESVIO", "0.1"))
PROB_SENSOR_NOVO = float(os.environ.get("PROB_SENSOR_NOVO", "0.2"))

db = firestore.Client(project=PROJECT_ID)
tasks = tasks_v2.CloudTasksClient()
CAMINHO_FILA = tasks.queue_path(PROJECT_ID, REGIAO, FILA_LEITURAS)


def log(severidade: str, mensagem: str, **campos) -> None:
    """Log estruturado: o Cloud Logging entende o campo 'severity'."""
    print(json.dumps({"severity": severidade, "message": mensagem, **campos}, ensure_ascii=False))


def gerar_medida(minimo: float, maximo: float) -> float:
    amplitude = maximo - minimo
    if random.random() >= PROB_DESVIO:
        return round(random.uniform(minimo, maximo), 2)

    # Fora da faixa: abaixo ou acima, em até 50% da amplitude.
    excesso = random.uniform(0.05, 0.5) * amplitude
    abaixo = minimo - excesso
    # Grandezas que começam em zero (ex.: turbidez) não ficam negativas.
    if random.random() < 0.5 and not (minimo >= 0 > abaixo):
        return round(abaixo, 2)
    return round(maximo + excesso, 2)


def enfileirar(leitura: dict) -> None:
    tarefa = tasks_v2.Task(
        http_request=tasks_v2.HttpRequest(
            http_method=tasks_v2.HttpMethod.POST,
            url=URL_DATA_DRIFT,
            headers={"Content-Type": "application/json"},
            body=json.dumps(leitura).encode("utf-8"),
            oidc_token=tasks_v2.OidcToken(
                service_account_email=SA_INVOCADOR,
                audience=URL_DATA_DRIFT,
            ),
        )
    )
    tasks.create_task(parent=CAMINHO_FILA, task=tarefa)


@functions_framework.http
def simular(request):
    tipos = {doc.id: doc.to_dict() for doc in db.collection("tipos_medida").stream()}
    sensores = db.collection("sensores").where(filter=FieldFilter("ativo", "==", True)).stream()

    enfileiradas = 0
    for doc in sensores:
        sensor = doc.to_dict()
        tipo = tipos.get(sensor.get("tipo"))
        if tipo is None:
            log("WARNING", "Sensor com tipo de medida não cadastrado", sensor=doc.id, tipo=sensor.get("tipo"))
            continue

        leitura = {
            "sensor": doc.id,
            "tipo": sensor["tipo"],
            "medida": gerar_medida(float(tipo["min"]), float(tipo["max"])),
            "unidade": tipo["unidade"],
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }
        enfileirar(leitura)
        enfileiradas += 1

    # Às vezes, um sensor recém-instalado (sem cadastro) também envia dados.
    # Os IDs se repetem (novo-<tipo>-1..3) para exercitar a regra de
    # "avisar o operador uma única vez por sensor".
    if tipos and random.random() < PROB_SENSOR_NOVO:
        id_tipo, tipo = random.choice(list(tipos.items()))
        leitura = {
            "sensor": f"novo-{id_tipo}-{random.randint(1, 3)}",
            "tipo": id_tipo,
            "medida": gerar_medida(float(tipo["min"]), float(tipo["max"])),
            "unidade": tipo["unidade"],
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }
        enfileirar(leitura)
        enfileiradas += 1
        log("INFO", "Leitura de sensor não cadastrado simulada", sensor=leitura["sensor"])

    log("INFO", "Simulação concluída", leituras_enfileiradas=enfileiradas)
    return {"leituras_enfileiradas": enfileiradas}, 200
