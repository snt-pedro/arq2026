"""Gera as credenciais OAuth para o Notificador enviar e-mails pela Gmail API.

Pré-requisitos (uma vez, no Console do GCP):
  1. APIs e serviços > Tela de consentimento OAuth: tipo "Externo",
     adicione a sua conta Gmail como usuário de teste.
  2. APIs e serviços > Credenciais > Criar ID do cliente OAuth,
     tipo "App para computador". Baixe o JSON como client_secret.json.

Uso:
  pip install -r requirements-dev.txt
  python scripts/gerar_token_gmail.py client_secret.json

Gera token_gmail.json (NÃO versionar). Depois rode scripts/04_segredo_gmail.sh.
"""
import json
import sys

from google_auth_oauthlib.flow import InstalledAppFlow

ESCOPOS = ["https://www.googleapis.com/auth/gmail.send"]


def main() -> None:
    arquivo_cliente = sys.argv[1] if len(sys.argv) > 1 else "client_secret.json"
    fluxo = InstalledAppFlow.from_client_secrets_file(arquivo_cliente, ESCOPOS)

    # No WSL o navegador não abre sozinho: copie a URL exibida para o navegador do Windows.
    credenciais = fluxo.run_local_server(port=0, open_browser=False)

    dados = {
        "client_id": credenciais.client_id,
        "client_secret": credenciais.client_secret,
        "refresh_token": credenciais.refresh_token,
        "token_uri": credenciais.token_uri,
    }
    with open("token_gmail.json", "w", encoding="utf-8") as f:
        json.dump(dados, f)

    print("Credenciais salvas em token_gmail.json.")
    print("Próximo passo: bash scripts/04_segredo_gmail.sh token_gmail.json")


if __name__ == "__main__":
    main()
