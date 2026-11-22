"""Carga inicial do Firestore: tipos de medida e alguns sensores de exemplo.

Só cria documentos que ainda não existem, para não sobrescrever o que o
operador já tiver alterado pelo painel. Depois disso, as faixas e os
sensores são mantidos pelo Painel do Operador.

Uso (com `gcloud auth application-default login` feito):
  pip install -r requirements-dev.txt
  python scripts/05_popular_firestore.py
"""
import os

from google.cloud import firestore

PROJECT_ID = os.environ.get("PROJECT_ID", "arq2026")

# Faixas de referência para água tratada (Portaria GM/MS 888/2021) e
# pressão na rede de distribuição (NBR 12218). Vazão é ilustrativa.
TIPOS_MEDIDA = {
    "ph": {"nome": "pH", "unidade": "pH", "min": 6.0, "max": 9.5},
    "cloro_residual": {"nome": "Cloro residual livre", "unidade": "mg/L", "min": 0.2, "max": 2.0},
    "turbidez": {"nome": "Turbidez", "unidade": "uT", "min": 0.0, "max": 5.0},
    "pressao": {"nome": "Pressão na rede", "unidade": "mca", "min": 10.0, "max": 50.0},
    "vazao": {"nome": "Vazão", "unidade": "L/s", "min": 5.0, "max": 40.0},
}

SENSORES = {
    "ph-eta-01": {"tipo": "ph", "local": "ETA Quixadá - saída do tratamento", "ativo": True},
    "cloro-eta-01": {"tipo": "cloro_residual", "local": "ETA Quixadá - saída do tratamento", "ativo": True},
    "turbidez-eta-01": {"tipo": "turbidez", "local": "ETA Quixadá - saída do tratamento", "ativo": True},
    "pressao-centro-01": {"tipo": "pressao", "local": "Rede - Centro", "ativo": True},
    "pressao-campo-velho-01": {"tipo": "pressao", "local": "Rede - Campo Velho", "ativo": True},
    "vazao-adutora-01": {"tipo": "vazao", "local": "Adutora principal", "ativo": True},
}


def criar_se_nao_existe(colecao: firestore.CollectionReference, doc_id: str, dados: dict) -> None:
    ref = colecao.document(doc_id)
    if ref.get().exists:
        print(f"  = {colecao.id}/{doc_id} já existe")
    else:
        ref.set(dados)
        print(f"  + {colecao.id}/{doc_id}")


def main() -> None:
    db = firestore.Client(project=PROJECT_ID)
    print("Tipos de medida:")
    for doc_id, dados in TIPOS_MEDIDA.items():
        criar_se_nao_existe(db.collection("tipos_medida"), doc_id, dados)
    print("Sensores:")
    for doc_id, dados in SENSORES.items():
        criar_se_nao_existe(db.collection("sensores"), doc_id, dados)


if __name__ == "__main__":
    main()
