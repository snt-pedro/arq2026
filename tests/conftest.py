"""Carrega cada Function e o painel com Firestore e Cloud Tasks falsos.

Todas as Functions se chamam main.py, então cada uma é carregada com um nome
de módulo próprio.
"""
import importlib.util
import os
import pathlib
import sys
from unittest import mock

import pytest

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from fakes import FakeFirestore, FakeTasks  # noqa: E402

RAIZ = pathlib.Path(__file__).resolve().parents[1]

AMBIENTE = {
    "PROJECT_ID": "projeto-teste",
    "REGIAO": "southamerica-east1",
    "SA_INVOCADOR": "sa-invocador@projeto-teste.iam.gserviceaccount.com",
    "URL_DATA_DRIFT": "https://data-drift.example",
    "URL_NOTIFICADOR": "https://notificador.example",
    "URL_CONSULTA": "https://consulta.example",
    "FLASK_SECRET_KEY": "chave-de-teste",
    "OAUTH_PAINEL": '{"client_id": "id", "client_secret": "segredo"}',
    "AMBIENTE": "local",
}

DADOS_INICIAIS = {
    "tipos_medida": {"ph": {"nome": "pH", "unidade": "pH", "min": 6.0, "max": 9.5}},
    "sensores": {"ph-eta-01": {"tipo": "ph", "local": "ETA", "ativo": True}},
}


def carregar(nome, caminho, banco, tarefas):
    with (
        mock.patch.dict(os.environ, AMBIENTE),
        mock.patch("google.cloud.firestore.Client", lambda **_: banco),
        mock.patch("google.cloud.firestore.transactional", lambda funcao: funcao),
        mock.patch("google.cloud.tasks_v2.CloudTasksClient", lambda: tarefas),
    ):
        spec = importlib.util.spec_from_file_location(nome, RAIZ / caminho)
        modulo = importlib.util.module_from_spec(spec)
        sys.modules[nome] = modulo  # o Flask usa isto para achar a pasta templates/
        spec.loader.exec_module(modulo)
    return modulo


@pytest.fixture
def banco():
    return FakeFirestore(DADOS_INICIAIS)


@pytest.fixture
def tarefas():
    return FakeTasks()


@pytest.fixture
def simulador(banco, tarefas):
    return carregar("simulador_main", "functions/simulador/main.py", banco, tarefas)


@pytest.fixture
def data_drift(banco, tarefas):
    return carregar("data_drift_main", "functions/data_drift/main.py", banco, tarefas)


@pytest.fixture
def notificador(banco, tarefas):
    return carregar("notificador_main", "functions/notificador/main.py", banco, tarefas)


@pytest.fixture
def painel(banco, tarefas):
    return carregar("painel_app", "painel/app.py", banco, tarefas)


@pytest.fixture
def consulta(banco, tarefas):
    return carregar("consulta_main", "functions/consulta/main.py", banco, tarefas)


class Requisicao:
    """Imita o objeto `request` que o Functions Framework entrega."""

    def __init__(self, corpo, cabecalhos=None, metodo="POST", caminho="/", args=None):
        self._corpo = corpo
        self.headers = cabecalhos or {}
        self.method = metodo
        self.path = caminho
        self.args = args or {}

    def get_json(self, silent=True):
        return self._corpo


@pytest.fixture
def requisicao():
    return Requisicao
