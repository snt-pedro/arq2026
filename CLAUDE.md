# CLAUDE.md: contexto do projeto para o Claude

Trabalho final de **Arquitetura de Software (UFC Quixadá, 2026.2)**, feito em equipe de 4 pessoas. Tema: monitoramento IoT da rede de saneamento de Quixadá, com arquitetura **serverless e orientada a eventos** no GCP. Responsável pelo repositório: Pedro Santana (`snt-pedro`).

## Como trabalhar com o Pedro

- Responder em português, de forma simples e direta. O Pedro prefere explicações guiadas, que ajudem a entender o porquê, em vez de só entregar a resposta.
- **Nunca fazer commit.** O Pedro escreve as próprias mensagens de commit. No máximo, preparar as mudanças.
- O `gcloud` roda no **WSL** do Pedro. O Claude não tem acesso ao GCP: escreve scripts e código, o Pedro executa e devolve a saída.
- `.github/` é uma pasta protegida para as ferramentas remotas do Claude. Arquivos de workflow devem ser entregues ao Pedro para ele salvar.
- Antes de concluir uma mudança, rodar `ruff check .` e `pytest`.

## Arquitetura

```
Cloud Scheduler (a cada 5 min) → simulador → [fila-leituras] → data-drift → [fila-alertas] → notificador → Gmail API
                                     ↘──────────────── Firestore ←────────────────↙         ↑
                                                          ↑                       Secret Manager (OAuth do Gmail)
                                         Painel do Operador (Flask, Cloud Run) ← login Google
```

- **GCP:** projeto `arq2026` (número `513331904421`).
- **Regiões:** tudo em `southamerica-east1`, exceto o **painel, que roda em `us-central1`**. O mapeamento de domínio do Cloud Run não existe em São Paulo.
- **Modelo C4** (Structurizr DSL): `docs/c4/workspace.dsl`. Para ver, colar no https://playground.structurizr.com/. Tem as visões Panorama, C1, C2 (Monitoramento e Sensores) e dois fluxos dinâmicos (alerta e sensor não cadastrado). **Mudou a arquitetura? Atualize o C4.**

### Componentes

| Componente | Onde | Função |
|---|---|---|
| `functions/simulador` | Cloud Run functions (Python 3.12) | Gera uma leitura por sensor ativo e a enfileira. Às vezes simula um sensor sem cadastro (`novo-<tipo>-1..3`). |
| `functions/data_drift` | Cloud Run functions | Confere o sensor e a faixa do tipo. Fora da faixa, enfileira um alerta. Sensor sem cadastro vai para `sensores_pendentes` e gera um aviso. |
| `functions/notificador` | Cloud Run functions | Envia o e-mail pela Gmail API para os destinatários do evento. |
| `painel/` | Cloud Run (Flask, Python 3.13) | Gerencia faixas, sensores, pendências, destinatários e operadores. |
| Filas | Cloud Tasks | `fila-leituras` e `fila-alertas`: até 20 tentativas, espera crescente de 10 s a 5 min. |

### Firestore (coleções)

- `tipos_medida/{tipo}`: `nome`, `unidade`, `min`, `max`. Tipos iniciais: ph, cloro_residual, turbidez, pressao, vazao.
- `sensores/{id}`: `tipo`, `local`, `ativo`.
- `sensores_pendentes/{id}`: `situacao` (`pendente` ou `resolvido`), `operador_avisado`, `quantidade_leituras`, `visto_primeiro_em`, `vezes_reaberto` e outros campos.
- `destinatarios/{email}`: `nome`, `ativo`, `eventos` (lista com `desvio` e/ou `sensor_nao_cadastrado`).
- `operadores/{email}`: `ativo`, `nome`. Só quem está aqui com `ativo: true` entra no painel.

### Leitura (payload)

`{sensor, tipo, medida, unidade, timestamp}`. O alerta acrescenta `min`, `max`, `local`, `nome_tipo`, `detectado_em` e `evento`.

## Decisões de projeto

- **Entrega "ao menos uma vez".** Erro temporário responde 5xx e a fila tenta de novo. Erro permanente (leitura inválida, sensor sem cadastro) responde 200 e fica no log. O alerta tem nome derivado da leitura, para não duplicar. Um e-mail repetido continua possível, se o Notificador cair entre o envio e a resposta.
- **Sensor sem cadastro:** a leitura é descartada e o operador recebe **um** aviso por episódio. Quando o painel cadastra o sensor, a pendência vira `resolvido`. Se o sensor for descadastrado e voltar a enviar dados, o aviso é enviado de novo.
- **Faixas e destinatários ficam no Firestore**, editáveis pelo painel. Nada de valores fixos no código. O `05_popular_firestore.py` só faz a carga inicial.
- **Sem destinatário cadastrado:** o Notificador usa o `EMAIL_DESTINO` (variável de ambiente opcional, reserva). Se nem esse existir, responde 503 e a fila tenta de novo.
- **E-mail pela Gmail API, não SMTP.** O remetente é a conta `saneamento.quixada@gmail.com`, exibida como "Monitoramento Saneamento Quixadá" (`REMETENTE_EMAIL` e `REMETENTE_NOME` em `config.sh`). O *refresh token* OAuth dela fica no segredo `gmail-oauth`. O app OAuth está publicado (em produção), então o token não expira por tempo.
- **Painel:** login Google (OIDC, Authlib) e permissão conferida no Firestore a cada requisição. Tem proteção CSRF. As páginas `/`, `/privacidade` e `/termos` são públicas, para o Branding do OAuth.
- **Contas de serviço com papéis mínimos:** `sa-funcoes` (identidade das Functions), `sa-invocador` (Scheduler e Cloud Tasks chamam as Functions), `sa-painel` e `sa-deploy` (GitHub Actions).
- **CI/CD sem chave JSON:** usa Workload Identity Federation, restrita a `snt-pedro/arq2026` na branch `main`.

## Scripts (`scripts/`, rodar no WSL, na raiz do repositório)

Configuração comum em `scripts/config.sh`. Todos podem ser rodados de novo sem problema: o que já existe não é recriado.

| Script | O que faz |
|---|---|
| `00_projeto.sh` | Projeto, região, APIs, cota das ADC. |
| `01_firestore.sh` | Banco Firestore. |
| `02_filas.sh` | Filas e política de novas tentativas. |
| `03_contas_servico.sh` | Contas de serviço e permissões (inclui a conta de build). |
| `gerar_token_gmail.py` + `04_segredo_gmail.sh` | Token OAuth do Gmail no Secret Manager. |
| `05_popular_firestore.py` | Carga inicial de tipos e sensores. |
| `06_deploy_functions.sh` | Publica as 3 Functions, nesta ordem: notificador, data-drift, simulador. |
| `07_scheduler.sh` | Job `simular-sensores`. |
| `08_painel_preparar.sh`, `09_painel_oauth.sh`, `10_deploy_painel.sh` | Painel. |
| `11_dominio_painel.sh` | Domínio `painel.pedrosantana.com.br`. |
| `12_github_cicd.sh` | Workload Identity Federation e conta `sa-deploy`. |
| `adicionar_operador.py` | Autoriza ou desativa um operador pela linha de comando. |

## CI/CD (`.github/workflows/ci-cd.yml`)

- **Em push e pull request:** ruff, pytest (Python 3.12 e 3.13) e checagem dos scripts shell (`bash -n` e shellcheck).
- **Em push na `main`:** publica as Functions e/ou o painel, conforme o que mudou (`dorny/paths-filter`). Usa as variáveis do GitHub `GCP_WIF_PROVIDER` e `GCP_SA_DEPLOY` e o ambiente `producao`.
- O CD **não** mexe em filas, contas de serviço, segredos, Scheduler nem domínio. Essas partes são manuais, pelos scripts.

## Testes

`tests/fakes.py` simula o Firestore e o Cloud Tasks em memória. `tests/conftest.py` carrega cada `main.py` com um nome de módulo próprio. Rodar com `pytest`.

## Endereços

- Painel: https://painel-513331904421.us-central1.run.app (e https://painel.pedrosantana.com.br, depois que o certificado sair)
- DNS: registro.br (servidores `b.sec.dns.br` e `c.sec.dns.br`). Registros: TXT de verificação do Google no domínio raiz e CNAME `painel` → `ghs.googlehosted.com.`

## Situação em 22/11/2026

Pronto:

- Fluxo ponta a ponta funcionando, com e-mails chegando.
- Painel publicado, com login funcionando.
- CI/CD rodando.
- Domínio verificado no Search Console e mapeamento criado.
- Branding do OAuth preenchido e app publicado (em produção).
- Remetente dedicado `saneamento.quixada@gmail.com`, com token gerado depois da publicação.

Pendente:

- [ ] Aguardar o certificado HTTPS de `painel.pedrosantana.com.br`. Para acompanhar: `gcloud beta run domain-mappings describe --domain=painel.pedrosantana.com.br --region=us-central1`.
- [ ] Cadastrar destinatários e operadores da equipe pelo painel.
