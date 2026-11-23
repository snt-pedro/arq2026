"""Versões em memória do Firestore e do Cloud Tasks, só para os testes.

Implementam apenas o que o código do projeto usa.
"""
import copy
import operator

from google.api_core.exceptions import AlreadyExists, NotFound
from google.cloud import tasks_v2
from google.cloud.firestore_v1.transforms import Increment

OPERADORES = {"==": operator.eq, ">=": operator.ge, ">": operator.gt, "<=": operator.le, "<": operator.lt}


class FakeSnapshot:
    def __init__(self, doc_id, dados):
        self.id = doc_id
        self._dados = copy.deepcopy(dados)
        self.exists = dados is not None

    def to_dict(self):
        return copy.deepcopy(self._dados)


class FakeDocRef:
    def __init__(self, banco, colecao, doc_id):
        self._banco, self._colecao, self.id = banco, colecao, doc_id

    @property
    def _docs(self):
        return self._banco.dados.setdefault(self._colecao, {})

    def get(self, transaction=None):
        return FakeSnapshot(self.id, self._docs.get(self.id))

    def create(self, dados):
        if self.id in self._docs:
            raise AlreadyExists(f"{self._colecao}/{self.id}")
        self._docs[self.id] = copy.deepcopy(dados)

    def set(self, dados, merge=False):
        base = self._docs.get(self.id, {}) if merge else {}
        self._docs[self.id] = {**base, **copy.deepcopy(dados)}

    def update(self, dados):
        if self.id not in self._docs:
            raise NotFound(f"{self._colecao}/{self.id}")
        atual = self._docs[self.id]
        for campo, valor in dados.items():
            if isinstance(valor, Increment):
                atual[campo] = atual.get(campo, 0) + valor.value
            else:
                atual[campo] = copy.deepcopy(valor)

    def delete(self):
        self._docs.pop(self.id, None)


class FakeQuery:
    def __init__(self, banco, colecao, filtros=(), limite=None, ordem=None):
        self._banco, self._colecao, self._filtros = banco, colecao, filtros
        self._limite, self._ordem = limite, ordem

    def where(self, filter):
        return FakeQuery(self._banco, self._colecao, (*self._filtros, filter), self._limite, self._ordem)

    def order_by(self, campo, direction="ASCENDING"):
        return FakeQuery(self._banco, self._colecao, self._filtros, self._limite, (campo, direction))

    def limit(self, quantidade):
        return FakeQuery(self._banco, self._colecao, self._filtros, quantidade, self._ordem)

    @staticmethod
    def _confere(dados, filtro):
        if filtro.field_path not in dados:
            return False
        return OPERADORES[filtro.op_string](dados[filtro.field_path], filtro.value)

    def stream(self):
        docs = self._banco.dados.get(self._colecao, {})
        resultado = [
            FakeSnapshot(doc_id, dados)
            for doc_id, dados in docs.items()
            if all(self._confere(dados, f) for f in self._filtros)
        ]
        if self._ordem:
            campo, direcao = self._ordem
            resultado.sort(key=lambda s: s.to_dict()[campo], reverse=direcao == "DESCENDING")
        return resultado[: self._limite] if self._limite else resultado


class FakeCollection(FakeQuery):
    def document(self, doc_id):
        return FakeDocRef(self._banco, self._colecao, doc_id)


class FakeTransaction:
    def set(self, ref, dados, merge=False):
        ref.set(dados, merge=merge)

    def update(self, ref, dados):
        ref.update(dados)


class FakeFirestore:
    def __init__(self, dados=None):
        self.dados = copy.deepcopy(dados or {})

    def collection(self, nome):
        return FakeCollection(self, nome)

    def transaction(self):
        return FakeTransaction()


class FakeTasks:
    queue_path = staticmethod(tasks_v2.CloudTasksClient.queue_path)
    task_path = staticmethod(tasks_v2.CloudTasksClient.task_path)

    def __init__(self):
        self.criadas = []
        self.falhar_proxima = False

    def create_task(self, parent, task):
        if self.falhar_proxima:
            self.falhar_proxima = False
            raise RuntimeError("Cloud Tasks indisponível")
        if task.name and task.name in {t.name for t in self.criadas}:
            raise AlreadyExists(task.name)
        self.criadas.append(task)
        return task
