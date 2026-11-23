"""Painel do Operador.

Aplicação Flask (Cloud Run) onde o operador:
  - ajusta as faixas aceitáveis de cada tipo de medida;
  - cadastra, edita e descadastra sensores;
  - vê os sensores que estão enviando dados sem cadastro e os cadastra;
  - define quem recebe os e-mails de alerta (destinatários);
  - autoriza e desativa outros operadores.
  - consulta o histórico de desvios (aba Desvios), pedindo à Function `consulta`;

Autenticação: login com Google (OpenID Connect). Só entra quem tiver um
documento ativo em `operadores/{email}` no Firestore.
As páginas "/" (início), "/privacidade" e "/termos" são públicas.
"""
import json
import os
import re
import secrets
from datetime import UTC, datetime
from functools import wraps

import requests
from authlib.integrations.flask_client import OAuth
from flask import Flask, abort, flash, redirect, render_template, request, session, url_for
from google.api_core.exceptions import AlreadyExists
from google.auth.exceptions import GoogleAuthError
from google.auth.transport.requests import Request as RequisicaoGoogle
from google.cloud import firestore
from google.cloud.firestore_v1.base_query import FieldFilter
from google.oauth2 import id_token
from werkzeug.middleware.proxy_fix import ProxyFix

PROJECT_ID = os.environ["PROJECT_ID"]
LOCAL = os.environ.get("AMBIENTE") == "local"
OAUTH = json.loads(os.environ["OAUTH_PAINEL"])  # {"client_id": ..., "client_secret": ...}
URL_CONSULTA = os.environ.get("URL_CONSULTA", "")  # Function `consulta`: privada, exige token de identidade

app = Flask(__name__)
# O Cloud Run termina o HTTPS antes do Flask; sem isto, as URLs geradas sairiam com http://
app.wsgi_app = ProxyFix(app.wsgi_app, x_proto=1, x_host=1)
app.config.update(
    SECRET_KEY=os.environ["FLASK_SECRET_KEY"],
    SESSION_COOKIE_SECURE=not LOCAL,
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Lax",
)

db = firestore.Client(project=PROJECT_ID)

oauth = OAuth(app)
oauth.register(
    "google",
    client_id=OAUTH["client_id"],
    client_secret=OAUTH["client_secret"],
    server_metadata_url="https://accounts.google.com/.well-known/openid-configuration",
    client_kwargs={"scope": "openid email profile"},
)

# IDs viram nomes de documento no Firestore: só letras minúsculas, números, "-" e "_".
ID_VALIDO = re.compile(r"^[a-z0-9][a-z0-9_-]{1,62}$")
EMAIL_VALIDO = re.compile(r"^[^@\s/]+@[^@\s/]+\.[^@\s/]+$")

# Eventos que o Notificador sabe enviar (ver functions/notificador).
EVENTOS = {
    "desvio": "Medida fora da faixa",
    "sensor_nao_cadastrado": "Sensor sem cadastro",
}


def agora() -> str:
    return datetime.now(UTC).isoformat()


def log(severidade: str, mensagem: str, **campos) -> None:
    print(json.dumps({"severity": severidade, "message": mensagem, **campos}, ensure_ascii=False, default=str))


def email_operador() -> str:
    return session["operador"]["email"]


def auditoria() -> dict:
    return {"atualizado_por": email_operador(), "atualizado_em": agora()}


# ---------------------------------------------------------------- segurança

def operador_ativo(email: str) -> bool:
    doc = db.collection("operadores").document(email).get()
    return doc.exists and doc.to_dict().get("ativo", False)


def sessao_valida() -> bool:
    """Confere a cada requisição: um operador desativado perde o acesso na hora."""
    if "operador" not in session:
        return False
    if not operador_ativo(email_operador()):
        session.clear()
        return False
    return True


def login_obrigatorio(rota):
    @wraps(rota)
    def envoltorio(*args, **kwargs):
        if not sessao_valida():
            return redirect(url_for("inicio"))
        return rota(*args, **kwargs)
    return envoltorio


@app.before_request
def verificar_csrf():
    """Todo POST precisa trazer o token da sessão (proteção contra CSRF)."""
    if request.method == "POST":
        esperado = session.get("csrf")
        if not esperado or not secrets.compare_digest(esperado, request.form.get("csrf", "")):
            abort(400, "Token CSRF inválido. Recarregue a página.")


@app.context_processor
def variaveis_dos_templates():
    if "csrf" not in session:
        session["csrf"] = secrets.token_urlsafe(32)
    return {"csrf": session["csrf"], "operador": session.get("operador"), "eventos": EVENTOS}


# ---------------------------------------------------------------- páginas públicas e login

@app.get("/")
def inicio():
    if not sessao_valida():
        return render_template("inicio.html")
    return painel()


@app.get("/privacidade")
def privacidade():
    return render_template("privacidade.html")


@app.get("/termos")
def termos():
    return render_template("termos.html")


@app.get("/login")
def login():
    return oauth.google.authorize_redirect(url_for("callback", _external=True))


@app.get("/auth/callback")
def callback():
    token = oauth.google.authorize_access_token()
    info = token.get("userinfo") or {}
    email = (info.get("email") or "").lower()

    if not (info.get("email_verified") and email and operador_ativo(email)):
        log("WARNING", "Login negado", email=email)
        return render_template("negado.html", email=email), 403

    session.clear()
    session["operador"] = {"email": email, "nome": info.get("name") or email}
    log("INFO", "Login no painel", email=email)
    return redirect(url_for("inicio"))


@app.post("/logout")
def logout():
    session.clear()
    return redirect(url_for("inicio"))


# ---------------------------------------------------------------- painel

def painel():
    tipos = {d.id: d.to_dict() for d in db.collection("tipos_medida").stream()}
    sensores = sorted(((d.id, d.to_dict()) for d in db.collection("sensores").stream()), key=lambda s: s[0])
    pendentes = sorted(
        ((d.id, d.to_dict()) for d in db.collection("sensores_pendentes")
         .where(filter=FieldFilter("situacao", "==", "pendente")).stream()),
        key=lambda p: p[1].get("visto_primeiro_em", ""),
    )
    # Botão "Cadastrar" de um pendente preenche o formulário de novo sensor.
    novo_sensor = {"id": request.args.get("novo_sensor", ""), "tipo": request.args.get("tipo", "")}
    destinatarios = sorted((d.id, d.to_dict()) for d in db.collection("destinatarios").stream())
    operadores = sorted((d.id, d.to_dict()) for d in db.collection("operadores").stream())
    return render_template(
        "painel.html",
        tipos=dict(sorted(tipos.items())),
        sensores=sensores,
        pendentes=pendentes,
        novo_sensor=novo_sensor,
        destinatarios=destinatarios,
        operadores=operadores,
    )


def ler_numero(campo: str) -> float:
    return float(request.form[campo].replace(",", "."))


# ---------------------------------------------------------------- tipos de medida

@app.post("/tipos")
@login_obrigatorio
def salvar_tipo():
    id_tipo = request.form.get("id", "").strip().lower()
    novo = request.form.get("modo") == "criar"
    try:
        dados = {
            "nome": request.form["nome"].strip(),
            "unidade": request.form["unidade"].strip(),
            "min": ler_numero("min"),
            "max": ler_numero("max"),
        }
    except (KeyError, ValueError):
        flash("Preencha nome, unidade, mínimo e máximo (números).", "erro")
        return redirect(url_for("inicio"))

    if not ID_VALIDO.match(id_tipo):
        flash("ID do tipo inválido: use letras minúsculas, números, '-' ou '_'.", "erro")
    elif not dados["nome"] or not dados["unidade"]:
        flash("Nome e unidade são obrigatórios.", "erro")
    elif dados["min"] >= dados["max"]:
        flash("O mínimo precisa ser menor que o máximo.", "erro")
    else:
        ref = db.collection("tipos_medida").document(id_tipo)
        try:
            if novo:
                ref.create({**dados, **auditoria()})
            else:
                ref.set({**dados, **auditoria()}, merge=True)
            log("INFO", "Tipo de medida salvo", tipo=id_tipo, dados=dados, por=email_operador())
            flash(f"Tipo '{id_tipo}' salvo. A nova faixa vale a partir da próxima leitura.", "ok")
        except AlreadyExists:
            flash(f"Já existe um tipo '{id_tipo}'. Edite-o na tabela.", "erro")
    return redirect(url_for("inicio"))


@app.post("/tipos/<id_tipo>/excluir")
@login_obrigatorio
def excluir_tipo(id_tipo):
    em_uso = list(db.collection("sensores").where(filter=FieldFilter("tipo", "==", id_tipo)).limit(1).stream())
    if em_uso:
        flash(f"O tipo '{id_tipo}' ainda é usado por sensores. Altere ou descadastre esses sensores antes.", "erro")
    else:
        db.collection("tipos_medida").document(id_tipo).delete()
        log("INFO", "Tipo de medida excluído", tipo=id_tipo, por=email_operador())
        flash(f"Tipo '{id_tipo}' excluído.", "ok")
    return redirect(url_for("inicio"))


# ---------------------------------------------------------------- sensores

@app.post("/sensores")
@login_obrigatorio
def salvar_sensor():
    id_sensor = request.form.get("id", "").strip().lower()
    tipo = request.form.get("tipo", "")
    novo = request.form.get("modo") == "criar"
    dados = {
        "tipo": tipo,
        "local": request.form.get("local", "").strip(),
        "ativo": request.form.get("ativo") == "on",
    }

    if not ID_VALIDO.match(id_sensor):
        flash("ID do sensor inválido: use letras minúsculas, números, '-' ou '_'.", "erro")
        return redirect(url_for("inicio"))
    if not db.collection("tipos_medida").document(tipo).get().exists:
        flash(f"Tipo de medida '{tipo}' não existe.", "erro")
        return redirect(url_for("inicio"))

    ref = db.collection("sensores").document(id_sensor)
    try:
        if novo:
            ref.create({**dados, "cadastrado_por": email_operador(), "cadastrado_em": agora(), **auditoria()})
        else:
            ref.set({**dados, **auditoria()}, merge=True)
    except AlreadyExists:
        flash(f"Já existe um sensor '{id_sensor}'. Edite-o na tabela.", "erro")
        return redirect(url_for("inicio"))

    log("INFO", "Sensor salvo", sensor=id_sensor, dados=dados, novo=novo, por=email_operador())
    if novo and resolver_pendente(id_sensor):
        flash(f"Sensor '{id_sensor}' cadastrado. A pendência foi resolvida.", "ok")
    else:
        flash(f"Sensor '{id_sensor}' salvo.", "ok")
    return redirect(url_for("inicio"))


def resolver_pendente(id_sensor: str) -> bool:
    """Marca como resolvido. Se o sensor for descadastrado depois, o Data Drift reabre e avisa de novo."""
    ref = db.collection("sensores_pendentes").document(id_sensor)
    doc = ref.get()
    if not doc.exists or doc.to_dict().get("situacao") != "pendente":
        return False
    ref.update({"situacao": "resolvido", "resolvido_por": email_operador(), "resolvido_em": agora()})
    return True


@app.post("/sensores/<id_sensor>/excluir")
@login_obrigatorio
def excluir_sensor(id_sensor):
    db.collection("sensores").document(id_sensor).delete()
    log("INFO", "Sensor descadastrado", sensor=id_sensor, por=email_operador())
    flash(f"Sensor '{id_sensor}' descadastrado. Se ele continuar enviando dados, você será avisado.", "ok")
    return redirect(url_for("inicio"))


# ---------------------------------------------------------------- destinatários dos e-mails

@app.post("/destinatarios")
@login_obrigatorio
def salvar_destinatario():
    email = request.form.get("email", "").strip().lower()
    novo = request.form.get("modo") == "criar"
    eventos = [e for e in EVENTOS if request.form.get(f"evento_{e}") == "on"]
    dados = {
        "nome": request.form.get("nome", "").strip(),
        "ativo": request.form.get("ativo") == "on",
        "eventos": eventos,
    }

    if not EMAIL_VALIDO.match(email):
        flash("E-mail inválido.", "erro")
        return redirect(url_for("inicio"))
    if not eventos:
        flash("Escolha ao menos um tipo de e-mail para o destinatário receber.", "erro")
        return redirect(url_for("inicio"))

    ref = db.collection("destinatarios").document(email)
    try:
        if novo:
            ref.create({**dados, "adicionado_por": email_operador(), "adicionado_em": agora(), **auditoria()})
        else:
            ref.set({**dados, **auditoria()}, merge=True)
    except AlreadyExists:
        flash(f"{email} já é destinatário. Edite-o na tabela.", "erro")
        return redirect(url_for("inicio"))

    log("INFO", "Destinatário salvo", destinatario=email, dados=dados, por=email_operador())
    flash(f"Destinatário {email} salvo.", "ok")
    return redirect(url_for("inicio"))


@app.post("/destinatarios/<email>/excluir")
@login_obrigatorio
def excluir_destinatario(email):
    db.collection("destinatarios").document(email).delete()
    log("INFO", "Destinatário removido", destinatario=email, por=email_operador())
    flash(f"{email} não receberá mais alertas.", "ok")
    return redirect(url_for("inicio"))


# ---------------------------------------------------------------- operadores

@app.post("/operadores")
@login_obrigatorio
def adicionar_operador():
    email = request.form.get("email", "").strip().lower()
    nome = request.form.get("nome", "").strip() or email
    if not EMAIL_VALIDO.match(email):
        flash("E-mail inválido.", "erro")
        return redirect(url_for("inicio"))

    # set com merge: autoriza um e-mail novo ou reativa um operador desativado.
    db.collection("operadores").document(email).set(
        {"ativo": True, "nome": nome, **auditoria()}, merge=True
    )
    log("INFO", "Operador autorizado", operador=email, por=email_operador())
    flash(f"{email} pode entrar no painel (com login Google).", "ok")
    return redirect(url_for("inicio"))


@app.post("/operadores/<email>/alternar")
@login_obrigatorio
def alternar_operador(email):
    if email == email_operador():
        flash("Você não pode desativar o seu próprio acesso.", "erro")
        return redirect(url_for("inicio"))

    ref = db.collection("operadores").document(email)
    doc = ref.get()
    if not doc.exists:
        abort(404)
    ativo = not doc.to_dict().get("ativo", False)
    ref.update({"ativo": ativo, **auditoria()})
    log("INFO", "Operador " + ("reativado" if ativo else "desativado"), operador=email, por=email_operador())
    flash(f"{email} {'reativado' if ativo else 'desativado'}.", "ok")
    return redirect(url_for("inicio"))


# ---------------------------------------------------------------- desvios (via Function `consulta`)

FILTROS_DESVIOS = ("sensor", "tipo", "situacao", "desde")


class ConsultaIndisponivel(Exception):
    """A Function `consulta` não respondeu: fora do ar, sem permissão ou URL não configurada."""


class FiltroInvalido(ValueError):
    """A `consulta` recusou um filtro (HTTP 400); a mensagem é dela e serve para o operador."""


def buscar_desvios(filtros: dict) -> list[dict]:
    """Pede os desvios à Function `consulta`, que é privada.

    O painel prova quem é com um token de identidade da sua conta de serviço
    (sa-painel), que o Cloud Run fornece sozinho. Fora do GCP (AMBIENTE=local)
    não há esse token, e a aba mostra "indisponível".
    """
    if not URL_CONSULTA:
        raise ConsultaIndisponivel("URL_CONSULTA não configurada")
    try:
        token = id_token.fetch_id_token(RequisicaoGoogle(), URL_CONSULTA)
        resposta = requests.get(
            f"{URL_CONSULTA}/desvios", params=filtros, headers={"Authorization": f"Bearer {token}"}, timeout=10
        )
    except (GoogleAuthError, requests.RequestException) as erro:
        raise ConsultaIndisponivel(str(erro)) from erro

    if resposta.status_code == 400:
        try:
            mensagem = resposta.json().get("erro", "filtro inválido")
        except ValueError:
            mensagem = "filtro inválido"
        raise FiltroInvalido(mensagem)
    if not resposta.ok:
        raise ConsultaIndisponivel(f"a consulta respondeu HTTP {resposta.status_code}")
    return resposta.json()["desvios"]


@app.get("/desvios")
@login_obrigatorio
def desvios():
    # Só repassamos os filtros conhecidos e preenchidos: o que vem da URL não vai direto para a consulta.
    filtros = {c: request.args[c].strip() for c in FILTROS_DESVIOS if request.args.get(c, "").strip()}
    lista = None  # None = não deu para consultar (diferente de "consultou e não há nada")
    try:
        lista = buscar_desvios(filtros)
    except FiltroInvalido as erro:
        flash(f"Filtro inválido: {erro}", "erro")
    except ConsultaIndisponivel as erro:
        log("ERROR", "Consulta de desvios indisponível", motivo=str(erro), por=email_operador())
        flash("Não foi possível consultar os desvios agora. Tente de novo em instantes.", "erro")
    return render_template(
        "desvios.html",
        desvios=lista,
        filtros=filtros,
        sensores=sorted(d.id for d in db.collection("sensores").stream()),
        tipos={d.id: d.to_dict() for d in db.collection("tipos_medida").stream()},
    )


if __name__ == "__main__":
    app.run(host="localhost", port=int(os.environ.get("PORT", "8080")), debug=LOCAL)
