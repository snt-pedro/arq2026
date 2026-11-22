"""Autoriza (ou desativa) um operador no painel.

Uso (com `gcloud auth application-default login` feito):
  python scripts/adicionar_operador.py email@exemplo.com "Nome do Operador"
  python scripts/adicionar_operador.py email@exemplo.com --desativar
"""
import os
import sys
from datetime import UTC, datetime

from google.cloud import firestore

PROJECT_ID = os.environ.get("PROJECT_ID", "arq2026")


def main() -> None:
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)

    email = sys.argv[1].strip().lower()
    desativar = "--desativar" in sys.argv[2:]
    nome = next((a for a in sys.argv[2:] if not a.startswith("--")), email)

    ref = firestore.Client(project=PROJECT_ID).collection("operadores").document(email)
    if desativar:
        ref.set({"ativo": False, "atualizado_em": datetime.now(UTC).isoformat()}, merge=True)
        print(f"Operador {email} desativado.")
    else:
        ref.set({"ativo": True, "nome": nome, "atualizado_em": datetime.now(UTC).isoformat()}, merge=True)
        print(f"Operador {email} autorizado.")


if __name__ == "__main__":
    main()
