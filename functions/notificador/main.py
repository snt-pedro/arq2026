"""Notificador por E-mail.

Recebe um evento da fila de alertas (Cloud Tasks) e envia um e-mail pela
Gmail API. Há dois tipos de evento:
  - "desvio": medida fora da faixa aceitável;
  - "sensor_nao_cadastrado": um sensor desconhecido começou a enviar dados.

Os destinatários ficam no Firestore (`destinatarios/{email}`) e são mantidos
pelo Painel do Operador. Cada um escolhe quais eventos quer receber. As credenciais OAuth ficam no Secret Manager.

Entrega "ao menos uma vez": se o envio falhar, a exceção vira resposta 500 e
a fila tenta de novo. Se a Function cair DEPOIS de enviar e ANTES de
responder, o operador pode receber o mesmo e-mail duas vezes. Esse é o custo
aceito dessa garantia.
"""
import base64
import json
import os
from datetime import datetime
from email.headerregistry import Address
from email.message import EmailMessage
from zoneinfo import ZoneInfo

import functions_framework
from google.cloud import firestore, secretmanager
from google.oauth2.credentials import Credentials
from googleapiclient.discovery import build

PROJECT_ID = os.environ["PROJECT_ID"]
SEGREDO_GMAIL = os.environ.get("SEGREDO_GMAIL", "gmail-oauth")
# Remetente: o e-mail precisa ser o da conta que autorizou o token do Gmail.
# O nome é só o que aparece na caixa de entrada de quem recebe.
REMETENTE_NOME = os.environ.get("REMETENTE_NOME", "Monitoramento Saneamento Quixadá").strip()
REMETENTE_EMAIL = os.environ.get("REMETENTE_EMAIL", "").strip()
# Opcional: usado só se nenhum destinatário estiver cadastrado no painel.
EMAIL_DESTINO = os.environ.get("EMAIL_DESTINO", "").strip()
FUSO = ZoneInfo(os.environ.get("FUSO", "America/Fortaleza"))
ESCOPOS = ["https://www.googleapis.com/auth/gmail.send"]

_gmail = None  # reaproveitado entre chamadas na mesma instância
db = firestore.Client(project=PROJECT_ID)


def log(severidade: str, mensagem: str, **campos) -> None:
    print(json.dumps({"severity": severidade, "message": mensagem, **campos}, ensure_ascii=False, default=str))


def gmail():
    global _gmail
    if _gmail is None:
        cliente = secretmanager.SecretManagerServiceClient()
        nome = f"projects/{PROJECT_ID}/secrets/{SEGREDO_GMAIL}/versions/latest"
        dados = json.loads(cliente.access_secret_version(name=nome).payload.data.decode("utf-8"))
        credenciais = Credentials(
            token=None,
            refresh_token=dados["refresh_token"],
            client_id=dados["client_id"],
            client_secret=dados["client_secret"],
            token_uri=dados.get("token_uri", "https://oauth2.googleapis.com/token"),
            scopes=ESCOPOS,
        )
        _gmail = build("gmail", "v1", credentials=credenciais, cache_discovery=False)
    return _gmail


def hora_local(iso: str) -> str:
    try:
        return datetime.fromisoformat(iso).astimezone(FUSO).strftime("%d/%m/%Y %H:%M:%S")
    except (TypeError, ValueError):
        return str(iso)


def destinatarios(evento: str) -> list[str]:
    """Lidos a cada alerta: uma mudança no painel vale já no próximo e-mail."""
    emails = sorted(
        doc.id for doc in db.collection("destinatarios").stream()
        if doc.to_dict().get("ativo") and evento in doc.to_dict().get("eventos", [])
    )
    if not emails and EMAIL_DESTINO:
        return [EMAIL_DESTINO]
    return emails


def novo_email(para: list[str], assunto: str) -> EmailMessage:
    msg = EmailMessage()
    if REMETENTE_EMAIL:
        usuario, dominio = REMETENTE_EMAIL.split("@", 1)
        msg["From"] = Address(display_name=REMETENTE_NOME, username=usuario, domain=dominio)
    msg["To"] = ", ".join(para)
    msg["Subject"] = assunto
    return msg


CAMPOS_OBRIGATORIOS = {
    "desvio": ("sensor", "tipo", "medida", "min", "max", "timestamp"),
    "sensor_nao_cadastrado": ("sensor", "tipo", "medida", "timestamp"),
}


def montar_email_cadastro(aviso: dict, para: list[str]) -> EmailMessage:
    msg = novo_email(para, f"[Cadastro pendente] Sensor {aviso['sensor']} enviando dados sem cadastro")
    msg.set_content(
        "Um sensor que não está cadastrado começou a enviar leituras.\n"
        "As leituras dele estão sendo DESCARTADAS até que seja cadastrado.\n\n"
        f"Sensor:          {aviso['sensor']}\n"
        f"Tipo informado:  {aviso['tipo']}\n"
        f"Medida recebida: {aviso['medida']} {aviso.get('unidade', '')}\n"
        f"Visto primeiro:  {hora_local(aviso.get('visto_primeiro_em'))}\n\n"
        "Cadastre o sensor no Painel do Operador para que as leituras passem a ser analisadas.\n"
        "Este aviso é enviado uma única vez por sensor.\n\n"
        "Mensagem automática do Sistema de Monitoramento da Rede de Saneamento de Quixadá."
    )
    return msg


def montar_email_desvio(alerta: dict, para: list[str]) -> EmailMessage:
    nome_tipo = alerta.get("nome_tipo", alerta["tipo"])
    unidade = alerta.get("unidade", "")
    situacao = "abaixo" if alerta["medida"] < alerta["min"] else "acima"

    msg = novo_email(para, f"[Alerta Saneamento] {nome_tipo} {situacao} da faixa - {alerta['sensor']}")
    msg.set_content(
        "Foi detectada uma medida fora da faixa aceitável.\n\n"
        f"Sensor:   {alerta['sensor']}\n"
        f"Local:    {alerta.get('local') or '-'}\n"
        f"Medida:   {nome_tipo} = {alerta['medida']} {unidade} ({situacao} da faixa)\n"
        f"Faixa:    {alerta['min']} a {alerta['max']} {unidade}\n"
        f"Leitura:  {hora_local(alerta['timestamp'])}\n"
        f"Detecção: {hora_local(alerta.get('detectado_em'))}\n\n"
        "Mensagem automática do Sistema de Monitoramento da Rede de Saneamento de Quixadá."
    )
    return msg


@functions_framework.http
def notificar(request):
    tentativa = request.headers.get("X-CloudTasks-TaskRetryCount", "0")
    id_tarefa = request.headers.get("X-CloudTasks-TaskName", "")
    alerta = request.get_json(silent=True)

    evento = alerta.get("evento", "desvio") if isinstance(alerta, dict) else None
    obrigatorios = CAMPOS_OBRIGATORIOS.get(evento)
    if obrigatorios is None or any(c not in alerta for c in obrigatorios):
        log("ERROR", "Evento inválido descartado", corpo=alerta, id_tarefa=id_tarefa)
        return "descartado: evento inválido", 200

    para = destinatarios(evento)
    if not para:
        # Sem ninguém para avisar: responde erro para a fila tentar de novo mais
        # tarde. Assim o alerta não se perde enquanto ninguém é cadastrado.
        log("ERROR", "Nenhum destinatário ativo para o evento", evento=evento, id_tarefa=id_tarefa, tentativa=tentativa)
        return "sem destinatários", 503

    montar = montar_email_cadastro if evento == "sensor_nao_cadastrado" else montar_email_desvio
    email = montar(alerta, para)
    bruto = base64.urlsafe_b64encode(email.as_bytes()).decode("ascii")
    enviado = gmail().users().messages().send(userId="me", body={"raw": bruto}).execute()

    log("INFO", "E-mail enviado", evento=evento, destinatarios=para, id_gmail=enviado.get("id"), id_tarefa=id_tarefa,
        tentativa=tentativa, sensor=alerta["sensor"])
    return "enviado", 200
