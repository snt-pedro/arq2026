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


DESVIO = {
    "id": "d1", "sensor": "ph-eta-01", "nome_tipo": "pH", "medida": 10.2, "unidade": "pH",
    "min": 6.0, "max": 9.5, "situacao": "acima", "local": "ETA",
    "detectado_em": "2026-11-22T10:00:00+00:00",
}


def test_desvios_exige_login(painel):
    assert painel.app.test_client().get("/desvios").status_code == 302


def test_desvios_mostra_o_que_a_consulta_devolve(cliente, painel, monkeypatch):
    monkeypatch.setattr(painel, "buscar_desvios", lambda filtros: [DESVIO])
    pagina = cliente.get("/desvios").get_data(as_text=True)
    assert "10.2 pH" in pagina and "Acima da faixa" in pagina


def test_desvios_repassa_so_filtros_conhecidos_e_preenchidos(cliente, painel, monkeypatch):
    recebidos = []

    def falsa(filtros):
        recebidos.append(filtros)
        return []

    monkeypatch.setattr(painel, "buscar_desvios", falsa)
    cliente.get("/desvios?sensor=ph-eta-01&tipo=&situacao=%20acima%20&limite=999&x=1")
    assert recebidos == [{"sensor": "ph-eta-01", "situacao": "acima"}]


def test_desvios_com_a_consulta_fora_do_ar(cliente, painel, monkeypatch):
    def fora(filtros):
        raise painel.ConsultaIndisponivel("HTTP 503")

    monkeypatch.setattr(painel, "buscar_desvios", fora)
    resposta = cliente.get("/desvios")
    pagina = resposta.get_data(as_text=True)
    assert resposta.status_code == 200
    assert "Não foi possível consultar" in pagina
    assert "Nenhum desvio" not in pagina  # não finge que está vazio


def test_desvios_mostra_o_filtro_recusado_pela_consulta(cliente, painel, monkeypatch):
    def recusa(filtros):
        raise painel.FiltroInvalido("desde deve ser uma data ISO 8601")

    monkeypatch.setattr(painel, "buscar_desvios", recusa)
    assert "Filtro inválido: desde deve ser" in cliente.get("/desvios?desde=ontem").get_data(as_text=True)


class RespostaFalsa:
    def __init__(self, status, corpo=None):
        self.status_code, self.ok, self._corpo = status, status < 400, corpo or {}

    def json(self):
        return self._corpo


@pytest.fixture
def chamada(painel, monkeypatch):
    """Troca o token e o HTTP por falsos e guarda o que o painel enviou."""
    enviado = {}

    def token(requisicao, audiencia):
        enviado["audiencia"] = audiencia
        return "TOKEN"

    def get(url, **kwargs):
        enviado.update(url=url, **kwargs)
        return enviado["resposta"]

    monkeypatch.setattr(painel.id_token, "fetch_id_token", token)
    monkeypatch.setattr(painel.requests, "get", get)
    return enviado


def test_buscar_desvios_autentica_com_token_de_identidade(painel, chamada):
    chamada["resposta"] = RespostaFalsa(200, {"total": 1, "desvios": [DESVIO]})
    assert painel.buscar_desvios({"sensor": "ph-eta-01"}) == [DESVIO]
    assert chamada["audiencia"] == "https://consulta.example"
    assert chamada["url"] == "https://consulta.example/desvios"
    assert chamada["headers"] == {"Authorization": "Bearer TOKEN"}
    assert chamada["params"] == {"sensor": "ph-eta-01"}


def test_buscar_desvios_400_vira_filtro_invalido(painel, chamada):
    chamada["resposta"] = RespostaFalsa(400, {"erro": "limite inválido"})
    with pytest.raises(painel.FiltroInvalido, match="limite inválido"):
        painel.buscar_desvios({})


@pytest.mark.parametrize("status", [403, 500, 503])
def test_buscar_desvios_outros_erros_viram_indisponivel(painel, chamada, status):
    chamada["resposta"] = RespostaFalsa(status)
    with pytest.raises(painel.ConsultaIndisponivel):
        painel.buscar_desvios({})


def test_buscar_desvios_sem_token_vira_indisponivel(painel, monkeypatch):
    def sem_token(requisicao, audiencia):
        raise painel.GoogleAuthError("sem servidor de metadados")

    monkeypatch.setattr(painel.id_token, "fetch_id_token", sem_token)
    with pytest.raises(painel.ConsultaIndisponivel):
        painel.buscar_desvios({})


def test_buscar_desvios_sem_url_configurada(painel, monkeypatch):
    monkeypatch.setattr(painel, "URL_CONSULTA", "")
    with pytest.raises(painel.ConsultaIndisponivel):
        painel.buscar_desvios({})
