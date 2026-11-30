# Divisão das atividades

Equipe de 5 pessoas. Cada pessoa é responsável por uma parte do fluxo e pelos diagramas dessa parte.

| Pessoa | Integrante | GitHub | Responsabilidade | Entregas no repositório |
|---|---|---|---|---|
| 1 | Pedro Santana | `snt-pedro` | Ingestão: simulador de sensores | `functions/simulador`, agendamento (`scripts/07_scheduler.sh`), carga inicial (`scripts/05_popular_firestore.py`), componentes `C3-Componentes-Simulador` |
| 2 | Luiz Eduardo Borges | `Eduardo-Lima-Dev` | Avaliador: regra de desvio (núcleo do domínio) | `functions/data_drift`, faixas por tipo em `tipos_medida`, componentes `C3-Componentes-Detector-Desvios`, formato dos eventos |
| 3 | Luis Eduardo | `LuisDallas1` | Notificador por e-mail | `functions/notificador`, Gmail API e segredo (`scripts/gerar_token_gmail.py`, `scripts/04_segredo_gmail.sh`), componentes `C3-Componentes-Notificador`, ADR 3 (entrega "ao menos uma vez") |
| 4 | Guilherme Lessa | `guilhermepls` | Histórico e consulta de desvios | `functions/consulta`, aba *Desvios* do painel, `scripts/13_firestore_indices.sh`, `scripts/14_desvios_exemplo.py`, conta `sa-consulta`, componentes `C3-Componentes-Consulta-Desvios` |
| 5 | Wendel Rodrigues | `WendelRodriguesz` | Infraestrutura, repositório e integração da documentação | Scripts de infraestrutura (`scripts/00` a `03`, `08` a `12`), CI/CD (`.github/workflows/ci-cd.yml`), `docs/c4/workspace.dsl` (integração, Implantação), `docs/c4/codigo.md`, `docs/decisoes-arquiteturais.md`, `docs/visoes-4+1.md`, este documento |

## Contribuições registradas no Git

Exemplos do histórico do repositório. A tabela acima descreve as responsabilidades combinadas pela equipe.

| Integrante | Uma contribuição que pode mostrar |
|---|---|
| Pedro Santana | Painel e CI/CD · [7ae6841](https://github.com/snt-pedro/arq2026/commit/7ae6841) |
| Luiz Eduardo Borges | Controle de episódios de desvio · [e3719aa](https://github.com/snt-pedro/arq2026/commit/e3719aa) |
| Luis Eduardo | Revisão dos diagramas C4 · [03c23be](https://github.com/snt-pedro/arq2026/commit/03c23be) |
| Guilherme Lessa | API de consulta de desvios · [9810920](https://github.com/snt-pedro/arq2026/commit/9810920) |
| Wendel Rodrigues | Diagramas de componentes, código e implantação · [9d92a87](https://github.com/snt-pedro/arq2026/commit/9d92a87) |

As datas, a conferência dos entregáveis e a sugestão de fala de cada integrante estão na [revisão da entrega final](revisao-entrega-final.md).
