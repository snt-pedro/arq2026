import pytest

EU = "op@ex.com"


@pytest.fixture
def cliente(painel, banco):
    banco.dados["operadores"] = {EU: {"ativo": True, "nome": "Operador"}}
    cliente = painel.app.test_client()
    with cliente.session_transaction() as sessao:
        sessao["operador"] = {"email": EU, "nome": "Operador"}
        sessao["csrf"] = "T"
    return cliente


def post(cliente, url, **dados):
    return cliente.post(url, data={"csrf": "T", **dados}, follow_redirects=True)


@pytest.mark.parametrize("rota", ["/", "/privacidade", "/termos"])
def test_paginas_publicas(painel, rota):
    assert painel.app.test_client().get(rota).status_code == 200


def test_post_sem_csrf_e_recusado(cliente):
    assert cliente.post("/sensores", data={"id": "x"}).status_code == 400


def test_operador_desativado_perde_acesso_na_hora(cliente, banco):
    banco.dados["operadores"][EU]["ativo"] = False
    pagina = cliente.get("/").get_data(as_text=True)
    assert "Entrar com Google" in pagina


def test_cadastrar_sensor_resolve_pendencia(cliente, banco):
    banco.dados["sensores_pendentes"] = {"novo-ph-1": {"situacao": "pendente", "tipo_informado": "ph"}}
    resposta = post(cliente, "/sensores", modo="criar", id="novo-ph-1", tipo="ph", local="Centro", ativo="on")

    assert "pendência foi resolvida" in resposta.get_data(as_text=True)
    assert banco.dados["sensores_pendentes"]["novo-ph-1"]["situacao"] == "resolvido"
    assert banco.dados["sensores"]["novo-ph-1"]["cadastrado_por"] == EU


def test_faixa_aceita_virgula_e_exige_minimo_menor(cliente, banco):
    post(cliente, "/tipos", modo="editar", id="ph", nome="pH", unidade="pH", min="6,5", max="9")
    assert banco.dados["tipos_medida"]["ph"]["min"] == 6.5

    resposta = post(cliente, "/tipos", modo="criar", id="temp", nome="T", unidade="C", min="9", max="1")
    assert "menor que" in resposta.get_data(as_text=True)
    assert "temp" not in banco.dados["tipos_medida"]


def test_tipo_em_uso_nao_pode_ser_excluido(cliente, banco):
    post(cliente, "/tipos/ph/excluir")
    assert "ph" in banco.dados["tipos_medida"]


def test_destinatario_com_eventos_escolhidos(cliente, banco):
    post(cliente, "/destinatarios", modo="criar", email="Equipe@Ex.com", nome="Equipe", ativo="on", evento_desvio="on")
    assert banco.dados["destinatarios"]["equipe@ex.com"]["eventos"] == ["desvio"]

    resposta = post(cliente, "/destinatarios", modo="criar", email="x@ex.com", ativo="on")
    assert "ao menos um" in resposta.get_data(as_text=True)


def test_autorizar_e_desativar_operador(cliente, banco):
    post(cliente, "/operadores", email="colega@ex.com", nome="Colega")
    assert banco.dados["operadores"]["colega@ex.com"]["ativo"] is True

    post(cliente, "/operadores/colega@ex.com/alternar")
    assert banco.dados["operadores"]["colega@ex.com"]["ativo"] is False


def test_operador_nao_desativa_a_si_mesmo(cliente, banco):
    resposta = post(cliente, f"/operadores/{EU}/alternar")
    assert "próprio acesso" in resposta.get_data(as_text=True)
    assert banco.dados["operadores"][EU]["ativo"] is True
