"""Carga de desvios de EXEMPLO, para a aba Desvios não começar vazia.

Os desvios reais são gravados pelo Detector (data_drift), ver ADR 10. Este
script só acrescenta um histórico de demonstração.

Os documentos têm ID fixo (`exemplo-01`, `exemplo-02`...), então rodar de novo
só os regrava, com datas recentes. Para apagá-los:

  python scripts/14_desvios_exemplo.py --limpar

Uso (com `gcloud auth application-default login` feito):
  python scripts/14_desvios_exemplo.py
"""
import os
import sys
from datetime import UTC, datetime, timedelta

from google.cloud import firestore

PROJECT_ID = os.environ.get("PROJECT_ID", "arq2026")
PREFIXO = "exemplo-"

# Mesmos sensores e faixas do 05_popular_firestore.py.
SENSORES = {
    "ph-eta-01": ("ph", "pH", "pH", 6.0, 9.5, "ETA Quixadá - saída do tratamento"),
    "cloro-eta-01": ("cloro_residual", "Cloro residual livre", "mg/L", 0.2, 2.0, "ETA Quixadá - saída do tratamento"),
    "turbidez-eta-01": ("turbidez", "Turbidez", "uT", 0.0, 5.0, "ETA Quixadá - saída do tratamento"),
    "pressao-centro-01": ("pressao", "Pressão na rede", "mca", 10.0, 50.0, "Rede - Centro"),
    "pressao-campo-velho-01": ("pressao", "Pressão na rede", "mca", 10.0, 50.0, "Rede - Campo Velho"),
    "vazao-adutora-01": ("vazao", "Vazão", "L/s", 5.0, 40.0, "Adutora principal"),
}

# (horas atrás, sensor, medida fora da faixa)
OCORRENCIAS = [
    (30, "ph-eta-01", 10.2),
    (26, "pressao-centro-01", 7.4),
    (20, "turbidez-eta-01", 6.8),
    (14, "ph-eta-01", 5.4),
    (9, "cloro-eta-01", 0.05),
    (6, "pressao-campo-velho-01", 55.0),
    (3, "vazao-adutora-01", 3.1),
    (1, "ph-eta-01", 9.9),
]


def montar_exemplos(agora: datetime) -> dict[str, dict]:
    """Mesmo formato que o data_drift grava: instantes em ISO 8601, UTC."""
    exemplos = {}
    for numero, (horas, sensor, medida) in enumerate(OCORRENCIAS, start=1):
        tipo, nome_tipo, unidade, minimo, maximo, local = SENSORES[sensor]
        leitura = agora - timedelta(hours=horas)
        exemplos[f"{PREFIXO}{numero:02d}"] = {
            "sensor": sensor,
            "tipo": tipo,
            "nome_tipo": nome_tipo,
            "medida": medida,
            "unidade": unidade,
            "min": minimo,
            "max": maximo,
            "local": local,
            "situacao": "abaixo" if medida < minimo else "acima",
            "timestamp": leitura.isoformat(),
            "detectado_em": (leitura + timedelta(seconds=1)).isoformat(),
        }
    return exemplos


def main() -> None:
    db = firestore.Client(project=PROJECT_ID)
    colecao = db.collection("desvios")
    exemplos = montar_exemplos(datetime.now(UTC))

    if "--limpar" in sys.argv[1:]:
        for doc_id in exemplos:
            colecao.document(doc_id).delete()
            print(f"  - desvios/{doc_id}")
        return

    for doc_id, dados in exemplos.items():
        colecao.document(doc_id).set(dados)
        print(f"  + desvios/{doc_id}  {dados['sensor']} {dados['medida']} ({dados['situacao']})")


if __name__ == "__main__":
    main()
