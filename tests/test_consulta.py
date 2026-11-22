import copy

import pytest

BASE = {
    "sensor": "ph-eta-01", "tipo": "ph", "nome_tipo": "pH", "medida": 10.2, "unidade": "pH",
    "min": 6.0, "max": 9.5, "local": "ETA", "situacao": "acima",
    "timestamp": "2026-11-22T09:59:59+00:00", "detectado_em": "2026-11-22T10:00:00+00:00",
}


@pytest.fixture
def desvios(banco):
    banco.dados["desvios"] = {
        "d1": {**BASE},
        "d2": {**BASE, "sensor": "pressao-centro-01", "tipo": "pressao", "situacao": "abaixo",
               "detectado_em": "2026-11-22T12:00:00+00:00"},
        "d3": {**BASE, "detectado_em": "2026-11-22T14:00:00+00:00"},
    }


def consultar(consulta, requisicao, **args):
    return consulta.consultar(requisicao(None, metodo="GET", args=args))


def ids(resposta):
    return [d["id"] for d in resposta["desvios"]]


def test_lista_do_mais_recente_para_o_mais_antigo(consulta, requisicao, desvios):
    resposta, status = consultar(consulta, requisicao)
    assert status == 200 and resposta["total"] == 3
    assert ids(resposta) == ["d3", "d2", "d1"]
    assert resposta["desvios"][0]["sensor"] == "ph-eta-01"


@pytest.mark.parametrize(
    ("filtro", "esperado"),
    [
        ({"sensor": "ph-eta-01"}, ["d3", "d1"]),
        ({"tipo": "pressao"}, ["d2"]),
        ({"situacao": "abaixo"}, ["d2"]),
        ({"sensor": "ph-eta-01", "situacao": "acima"}, ["d3", "d1"]),
        ({"sensor": "ph-eta-01", "situacao": "abaixo"}, []),
        ({"desde": "2026-11-22T12:00:00Z"}, ["d3", "d2"]),       # o limite é inclusivo
        ({"desde": "2026-11-22T09:00:00-03:00"}, ["d3", "d2"]),  # mesmo instante, outro fuso
        ({"limite": "1"}, ["d3"]),
    ],
)
def test_filtros(consulta, requisicao, desvios, filtro, esperado):
    resposta, status = consultar(consulta, requisicao, **filtro)
    assert status == 200 and ids(resposta) == esperado


@pytest.mark.parametrize(
    "args",
    [{"limite": "abc"}, {"limite": "0"}, {"limite": "101"}, {"situacao": "critica"},
     {"desde": "ontem"}, {"sensorId": "ph-eta-01"}],
)
def test_parametro_invalido_responde_400(consulta, requisicao, desvios, args):
    resposta, status = consultar(consulta, requisicao, **args)
    assert status == 400 and "erro" in resposta


def test_so_aceita_get(consulta, requisicao):
    _, status = consulta.consultar(requisicao(None, metodo="POST"))
    assert status == 405


def test_rota_desconhecida_responde_404(consulta, requisicao):
    _, status = consulta.consultar(requisicao(None, metodo="GET", caminho="/outra"))
    assert status == 404


def test_sem_desvios_devolve_lista_vazia(consulta, requisicao):
    assert consultar(consulta, requisicao) == ({"total": 0, "desvios": []}, 200)


def test_consulta_nao_escreve_no_banco(consulta, requisicao, banco, desvios):
    antes = copy.deepcopy(banco.dados)
    consultar(consulta, requisicao, sensor="ph-eta-01", desde="2026-11-22T00:00:00Z")
    assert banco.dados == antes
