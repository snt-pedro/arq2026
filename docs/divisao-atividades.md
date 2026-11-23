# Divisão das atividades

Equipe de 5 pessoas. Cada pessoa é responsável por uma parte do fluxo e pelos diagramas dessa parte.

| Pessoa | Integrante | GitHub | Responsabilidade | Entregas no repositório |
|---|---|---|---|---|
| 1 | Pedro Santana | `snt-pedro` | Ingestão: simulador de sensores | `functions/simulador`, agendamento (`scripts/07_scheduler.sh`), carga inicial (`scripts/05_popular_firestore.py`), componentes `C3-Simulador` |
| 2 | Luiz Eduardo Borges | *(usuário)* | Avaliador: regra de desvio (núcleo do domínio) | `functions/data_drift`, faixas por tipo em `tipos_medida`, componentes `C3-Data-Drift`, formato dos eventos |
| 3 | Luis Eduardo | *(usuário)* | Notificador por e-mail | `functions/notificador`, Gmail API e segredo (`scripts/gerar_token_gmail.py`, `scripts/04_segredo_gmail.sh`), componentes `C3-Notificador`, ADR 3 (entrega "ao menos uma vez") |
| 4 | Guilherme Lessa | `guilhermepls` | Histórico e consulta de desvios | `functions/consulta`, aba *Desvios* do painel, `scripts/13_firestore_indices.sh`, `scripts/14_desvios_exemplo.py`, conta `sa-consulta`, componentes `C3-Consulta` |
| 5 | Wendel Rodrigues | `WendelRodriguesz` | Infraestrutura, repositório e integração da documentação | Scripts de infraestrutura (`scripts/00` a `03`, `08` a `12`), CI/CD (`.github/workflows/ci-cd.yml`), `docs/c4/workspace.dsl` (integração, Implantação), `docs/c4/codigo.md`, `docs/decisoes-arquiteturais.md`, `docs/visoes-4+1.md`, este documento |

## Atividades em comum

- **Painel do Operador** (`painel/`): cada pessoa mantém a parte ligada ao seu fluxo (faixas e sensores, pendências, destinatários, aba Desvios).
- Definição do domínio e dos estilos arquiteturais (16/11).
- Diagramas de Contexto e Container (C1 e C2).
- Revisão de pull requests: cada PR é revisado por pelo menos mais uma pessoa.
- Apresentação final (07 e 08/12).

## Pendências por responsável

| Pendência | Responsável |
|---|---|
| Q1: gravar os desvios para a aba *Desvios* mostrar dados reais | Pessoa 4, com a Pessoa 2 |
| Q2: evitar e-mail repetido quando o sensor fica fora da faixa | Pessoas 2 e 3 |
| Validar o `workspace.dsl` no Structurizr e conferir código × diagramas | Pessoa 5 |

## Cronograma da disciplina

| Data | Entrega | Situação |
|---|---|---|
| 16 e 17/11 | Domínio, funcionalidades, estilos, repositório, diagramas de Contexto e Container | Feito |
| 23 e 24/11 | Diagramas de Componentes e Código | Feito (`C3-*` e `docs/c4/codigo.md`) |
| 01, 07 e 08/12 | Código rodando, conformidade com os diagramas e apresentação | Em andamento (ver Q1 em `decisoes-arquiteturais.md`) |
