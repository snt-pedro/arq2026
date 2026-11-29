import json

import pytest

LEITURA = {
    "sensor": "ph-eta-01", "tipo": "ph", "medida": 7.0, "unidade": "pH", "timestamp": "2026-11-22T21:00:00+00:00",
}


def corpo(tarefa):
    return json.loads(tarefa.http_request.body)


# ---------------------------------------------------------------- simulador

def test_simulador_enfileira_uma_leitura_por_sensor_ativo(simulador, banco, tarefas, requisicao):
    banco.dados["sensores"]["ph-inativo"] = {"tipo": "ph", "local": "X", "ativo": False}
    simulador.PROB_SENSOR_NOVO = 0.0

    resposta, status = simulador.simular(requisicao(None))

    assert status == 200 and resposta["leituras_enfileiradas"] == 1
    leitura = corpo(tarefas.criadas[0])
    assert leitura["sensor"] == "ph-eta-01"
    assert set(leitura) == {"sensor", "tipo", "medida", "unidade", "timestamp"}


def test_simulador_gera_medidas_fora_da_faixa_sem_valores_negativos(simulador):
    simulador.PROB_DESVIO = 1.0
    medidas = [simulador.gerar_medida(0.0, 5.0) for _ in range(300)]
    assert all(m >= 0 for m in medidas)
    assert all(m > 5.0 for m in medidas)


# ---------------------------------------------------------------- data drift

def test_leitura_dentro_da_faixa_nao_gera_alerta(data_drift, tarefas, requisicao):
    assert data_drift.detectar(requisicao(LEITURA)) == ("ok", 200)
    assert tarefas.criadas == []


def test_leitura_fora_da_faixa_gera_um_alerta_mesmo_se_reprocessada(data_drift, tarefas, requisicao):
    leitura = {**LEITURA, "medida": 10.2}
    data_drift.detectar(requisicao(leitura))
    data_drift.detectar(requisicao(leitura))  # entrega repetida ("ao menos uma vez")

    assert len(tarefas.criadas) == 1
    alerta = corpo(tarefas.criadas[0])
    assert alerta["evento"] == "desvio" and alerta["max"] == 9.5


def test_desvio_vai_para_o_historico_uma_vez_com_o_id_do_alerta(data_drift, banco, tarefas, requisicao):
    leitura = {**LEITURA, "medida": 10.2}
    data_drift.detectar(requisicao(leitura))
    primeiro = dict(banco.dados["desvios"])
    data_drift.detectar(requisicao(leitura))  # entrega repetida não sobrescreve nem duplica

    assert banco.dados["desvios"] == primeiro
    (id_desvio, desvio), = primeiro.items()
    assert tarefas.criadas[0].name.endswith(id_desvio)
    assert desvio["situacao"] == "acima" and desvio["min"] == 6.0 and desvio["max"] == 9.5
    assert set(desvio) == {*data_drift.CAMPOS_DESVIO, "situacao"}


def test_desvio_abaixo_da_faixa_e_leitura_normal(data_drift, banco, requisicao):
    data_drift.detectar(requisicao(LEITURA))
    assert not banco.dados.get("desvios")

    data_drift.detectar(requisicao({**LEITURA, "medida": 5.4}))
    (desvio,) = banco.dados["desvios"].values()
    assert desvio["situacao"] == "abaixo"


def test_desvio_gravado_e_alerta_enfileirado_mesmo_se_a_fila_falhar(data_drift, banco, tarefas, requisicao):
    leitura = {**LEITURA, "medida": 10.2}
    tarefas.falhar_proxima = True
    with pytest.raises(RuntimeError):
        data_drift.detectar(requisicao(leitura))  # vira 500: a fila tenta de novo
    assert len(banco.dados["desvios"]) == 1

    assert data_drift.detectar(requisicao(leitura)) == ("alerta enfileirado", 200)
    assert len(banco.dados["desvios"]) == 1 and len(tarefas.criadas) == 1


def em(minuto):
    """Leitura do ph-eta-01 no minuto indicado (texto ISO em UTC, como o simulador gera)."""
    return f"2026-11-22T21:{minuto:02d}:00+00:00"


def test_sensor_que_fica_fora_da_faixa_gera_um_email_por_episodio(data_drift, banco, tarefas, requisicao):
    for minuto in (0, 5, 10):
        data_drift.detectar(requisicao({**LEITURA, "medida": 10.2, "timestamp": em(minuto)}))

    assert len(tarefas.criadas) == 1  # um e-mail só
    assert len(banco.dados["desvios"]) == 3  # mas o histórico tem as três leituras
    estado = banco.dados["estado_sensores"]["ph-eta-01"]
    assert estado["fora_da_faixa"] and estado["operador_avisado"] and estado["inicio_episodio"] == em(0)


def test_sensor_que_volta_ao_normal_e_sai_de_novo_gera_novo_email(data_drift, banco, tarefas, requisicao):
    for minuto, medida in ((0, 10.2), (5, 7.0), (10, 5.4)):
        data_drift.detectar(requisicao({**LEITURA, "medida": medida, "timestamp": em(minuto)}))

    assert [corpo(t)["medida"] for t in tarefas.criadas] == [10.2, 5.4]
    assert banco.dados["estado_sensores"]["ph-eta-01"]["episodios"] == 2


def test_leitura_antiga_fora_de_ordem_nao_abre_episodio(data_drift, banco, tarefas, requisicao):
    data_drift.detectar(requisicao({**LEITURA, "medida": 10.2, "timestamp": em(5)}))
    data_drift.detectar(requisicao({**LEITURA, "medida": 7.0, "timestamp": em(10)}))
    data_drift.detectar(requisicao({**LEITURA, "medida": 10.2, "timestamp": em(0)}))  # chegou atrasada

    assert len(tarefas.criadas) == 1
    assert not banco.dados["estado_sensores"]["ph-eta-01"]["fora_da_faixa"]


def test_email_do_episodio_sai_mesmo_se_a_fila_falhar_no_primeiro_desvio(data_drift, banco, tarefas, requisicao):
    tarefas.falhar_proxima = True
    with pytest.raises(RuntimeError):
        data_drift.detectar(requisicao({**LEITURA, "medida": 10.2, "timestamp": em(0)}))
    assert not banco.dados["estado_sensores"]["ph-eta-01"]["operador_avisado"]

    # Antes da nova tentativa, chega a leitura seguinte, ainda fora da faixa.
    data_drift.detectar(requisicao({**LEITURA, "medida": 10.4, "timestamp": em(5)}))
    data_drift.detectar(requisicao({**LEITURA, "medida": 10.2, "timestamp": em(0)}))  # a nova tentativa

    assert len(tarefas.criadas) == 1


@pytest.mark.parametrize("leitura", [None, {"sensor": "x"}, {**LEITURA, "medida": "abc"}])
def test_leitura_invalida_e_descartada_sem_nova_tentativa(data_drift, requisicao, leitura):
    _, status = data_drift.detectar(requisicao(leitura))
    assert status == 200


def test_sensor_nao_cadastrado_avisa_uma_vez_e_conta_leituras(data_drift, banco, tarefas, requisicao):
    leitura = {**LEITURA, "sensor": "novo-ph-1"}
    for i in range(3):
        data_drift.detectar(requisicao({**leitura, "timestamp": f"t{i}"}))

    pendente = banco.dados["sensores_pendentes"]["novo-ph-1"]
    assert pendente["quantidade_leituras"] == 3 and pendente["operador_avisado"]
    assert [corpo(t)["evento"] for t in tarefas.criadas] == ["sensor_nao_cadastrado"]


def test_aviso_nao_se_perde_se_a_fila_falhar(data_drift, banco, tarefas, requisicao):
    leitura = {**LEITURA, "sensor": "novo-ph-1"}
    tarefas.falhar_proxima = True
    with pytest.raises(RuntimeError):
        data_drift.detectar(requisicao(leitura))  # vira 500: a fila tenta de novo
    assert not banco.dados["sensores_pendentes"]["novo-ph-1"]["operador_avisado"]

    data_drift.detectar(requisicao(leitura))
    assert len(tarefas.criadas) == 1


def test_sensor_descadastrado_gera_novo_aviso(data_drift, banco, tarefas, requisicao):
    leitura = {**LEITURA, "sensor": "novo-ph-1"}
    data_drift.detectar(requisicao(leitura))
    banco.dados["sensores_pendentes"]["novo-ph-1"]["situacao"] = "resolvido"  # o painel cadastrou

    data_drift.detectar(requisicao({**leitura, "timestamp": "depois"}))  # ...e depois descadastrou

    assert len(tarefas.criadas) == 2
    assert banco.dados["sensores_pendentes"]["novo-ph-1"]["vezes_reaberto"] == 1


# ---------------------------------------------------------------- notificador

class GmailFalso:
    def __init__(self):
        self.enviados = []

    def users(self):
        return self

    def messages(self):
        return self

    def send(self, userId, body):
        self.enviados.append(body)
        return self

    def execute(self):
        return {"id": "id-gmail"}


ALERTA = {**LEITURA, "medida": 10.2, "min": 6.0, "max": 9.5, "nome_tipo": "pH", "evento": "desvio"}


def test_notificador_envia_so_para_destinatarios_do_evento(notificador, banco, requisicao):
    banco.dados["destinatarios"] = {
        "a@ex.com": {"ativo": True, "eventos": ["desvio"]},
        "b@ex.com": {"ativo": True, "eventos": ["sensor_nao_cadastrado"]},
        "c@ex.com": {"ativo": False, "eventos": ["desvio"]},
    }
    assert notificador.destinatarios("desvio") == ["a@ex.com"]
    assert notificador.destinatarios("sensor_nao_cadastrado") == ["b@ex.com"]

    notificador._gmail = GmailFalso()
    assert notificador.notificar(requisicao(ALERTA)) == ("enviado", 200)
    assert len(notificador._gmail.enviados) == 1


def test_notificador_sem_destinatarios_pede_nova_tentativa(notificador, requisicao):
    notificador._gmail = GmailFalso()
    _, status = notificador.notificar(requisicao(ALERTA))
    assert status == 503
    assert notificador._gmail.enviados == []


def test_email_de_desvio_diz_se_esta_acima_ou_abaixo(notificador):
    email = notificador.montar_email_desvio(ALERTA, ["a@ex.com", "b@ex.com"])
    assert email["To"] == "a@ex.com, b@ex.com"
    assert "acima da faixa" in email["Subject"]


def test_registro_antigo_sem_situacao_passa_a_aparecer_como_pendente(data_drift, banco, requisicao):
    banco.dados["sensores_pendentes"] = {
        "novo-ph-1": {"quantidade_leituras": 5, "operador_avisado": True, "visto_primeiro_em": "t0"},
    }
    data_drift.detectar(requisicao({**LEITURA, "sensor": "novo-ph-1"}))
    pendente = banco.dados["sensores_pendentes"]["novo-ph-1"]
    assert pendente["situacao"] == "pendente" and pendente["quantidade_leituras"] == 6


def test_remetente_aparece_com_nome_amigavel(notificador):
    notificador.REMETENTE_EMAIL = "saneamento.quixada@gmail.com"
    email = notificador.montar_email_desvio(ALERTA, ["a@ex.com"])
    assert email["From"].addresses[0].display_name == "Monitoramento Saneamento Quixadá"
    assert email["From"].addresses[0].addr_spec == "saneamento.quixada@gmail.com"
    assert b"=?utf-8?" in email.as_bytes()  # nome com acento codificado corretamente
