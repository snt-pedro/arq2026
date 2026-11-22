"""Consulta de Desvios.

Endpoint HTTP SOMENTE LEITURA: lista os desvios gravados na coleção `desvios`
do Firestore, do mais recente para o mais antigo.

  GET /desvios?sensor=ph-eta-01&tipo=ph&situacao=acima&desde=2026-11-22T10:00:00Z&limite=20

Todos os parâmetros são opcionais. `situacao` é `acima` ou `abaixo` da faixa.
`desde` é uma data ISO 8601; sem fuso, assume UTC. Na URL, o "+" vira espaço:
use "Z" (UTC) ou escreva %2B. `limite` vai de 1 a 100 (padrão 50).

Parâmetro desconhecido ou inválido responde 400 em vez de ser ignorado: um
filtro com nome errado (ex.: `sensorId`) devolveria TUDO, e isso enganaria
quem consulta.

Combinar filtros de igualdade com a ordenação por `detectado_em` exige
índices compostos no Firestore (veja scripts/13_firestore_indices.sh).
"""
import json
import os
from datetime import UTC, datetime

import functions_framework
from google.cloud import firestore
from google.cloud.firestore_v1.base_query import FieldFilter

PROJECT_ID = os.environ["PROJECT_ID"]

LIMITE_PADRAO = 50
LIMITE_MAXIMO = 100
SITUACOES = ("acima", "abaixo")
FILTROS_IGUALDADE = ("sensor", "tipo", "situacao")
PARAMETROS = {*FILTROS_IGUALDADE, "desde", "limite"}
CAMINHOS = ("/", "/desvios")

db = firestore.Client(project=PROJECT_ID)


class ParametroInvalido(ValueError):
    pass


def log(severidade: str, mensagem: str, **campos) -> None:
    print(json.dumps({"severity": severidade, "message": mensagem, **campos}, ensure_ascii=False, default=str))


def ler_limite(texto: str | None) -> int:
    if texto is None:
        return LIMITE_PADRAO
    try:
        valor = int(texto)
    except ValueError:
        raise ParametroInvalido("limite deve ser um número inteiro") from None
    if not 1 <= valor <= LIMITE_MAXIMO:
        raise ParametroInvalido(f"limite deve estar entre 1 e {LIMITE_MAXIMO}")
    return valor


def ler_desde(texto: str) -> str:
    """Devolve o instante em UTC, no mesmo formato que o data_drift grava.

    Os instantes são guardados como texto ISO 8601 em UTC; assim, comparar
    textos equivale a comparar datas.
    """
    try:
        momento = datetime.fromisoformat(texto)
    except ValueError:
        raise ParametroInvalido("desde deve ser uma data ISO 8601, ex.: 2026-11-22T10:00:00Z") from None
    if momento.tzinfo is None:
        momento = momento.replace(tzinfo=UTC)
    return momento.astimezone(UTC).isoformat()


def montar_consulta(args):
    desconhecidos = sorted(set(args) - PARAMETROS)
    if desconhecidos:
        raise ParametroInvalido(
            f"parâmetro desconhecido: {', '.join(desconhecidos)}. Aceitos: {', '.join(sorted(PARAMETROS))}"
        )
    situacao = args.get("situacao")
    if situacao and situacao not in SITUACOES:
        raise ParametroInvalido("situacao deve ser 'acima' ou 'abaixo'")
    limite = ler_limite(args.get("limite"))

    consulta = db.collection("desvios")
    for campo in FILTROS_IGUALDADE:
        valor = args.get(campo)
        if valor:
            consulta = consulta.where(filter=FieldFilter(campo, "==", valor))
    if "desde" in args:
        consulta = consulta.where(filter=FieldFilter("detectado_em", ">=", ler_desde(args["desde"])))

    return consulta.order_by("detectado_em", direction=firestore.Query.DESCENDING).limit(limite)


@functions_framework.http
def consultar(request):
    if request.method != "GET":
        return {"erro": "use GET"}, 405
    if request.path not in CAMINHOS:
        return {"erro": "rota não encontrada; use GET /desvios"}, 404
    try:
        consulta = montar_consulta(request.args)
    except ParametroInvalido as erro:
        return {"erro": str(erro)}, 400

    desvios = [{"id": doc.id, **doc.to_dict()} for doc in consulta.stream()]
    log("INFO", "Consulta de desvios", filtros=dict(request.args), total=len(desvios))
    return {"total": len(desvios), "desvios": desvios}, 200
