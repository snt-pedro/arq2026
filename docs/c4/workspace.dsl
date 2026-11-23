workspace "Saneamento Quixadá - Monitoramento IoT" "Modelo C4 do sistema serverless e orientado a eventos que monitora a rede de saneamento de Quixadá." {

    !identifiers hierarchical

    model {
        operador = person "Operador da Rede" "Equipe da empresa de saneamento que acompanha a rede e age quando há anomalias."

        group "Empresa de Saneamento de Quixadá" {

            sensores = softwareSystem "Rede de Sensores IoT (simulada)" "Sensores instalados na rede de água e esgoto. Neste trabalho, são simulados no GCP." {
                agendador = container "Agendador" "Dispara a simulação das leituras em intervalos fixos (a cada 5 minutos)." "Cloud Scheduler" "GCP"
                simulador = container "Simulador de Sensores" "Gera leituras de vários tipos (pH, pressão, vazão...) no formato {sensor, tipo, medida, unidade, timestamp} e as enfileira." "Cloud Run functions / Python" "Function" {
                    orquestrador = component "Orquestrador da Simulação" "Lê os tipos de medida e os sensores ativos e monta uma leitura por sensor. Às vezes inclui a leitura de um sensor sem cadastro (novo-<tipo>-1..3)." "Python: simular()"
                    gerador = component "Gerador de Medidas" "Sorteia a medida dentro da faixa do tipo ou, com probabilidade PROB_DESVIO, fora dela." "Python: gerar_medida()"
                    publicador = component "Publicador de Leituras" "Cria a tarefa na fila de leituras, com token OIDC da conta sa-invocador." "Python: enfileirar()"
                }
            }

            monitoramento = softwareSystem "Sistema de Monitoramento da Rede" "Recebe as leituras, detecta desvios e avisa a equipe por e-mail." {
                filaLeituras = container "Fila de Leituras" "Guarda as leituras e as entrega, uma a uma, para análise. Faz novas tentativas em caso de falha." "Cloud Tasks" "Fila"
                dataDrift = container "Detector de Desvios (Data Drift)" "Consulta a faixa aceitável do tipo da leitura (ex.: pH entre 6 e 9,5) e, se a medida estiver fora dela, gera um alerta." "Cloud Run functions / Python" "Function" {
                    detector = component "Detector" "Valida o formato e a medida, confere se o sensor está cadastrado, ativo e com o tipo certo, lê a faixa do tipo e decide: dentro da faixa (só registra no log), fora da faixa (alerta) ou sensor sem cadastro (pendência). Erro permanente responde 200; erro temporário, 500." "Python: detectar(), descartar()"
                    pendencias = component "Registro de Pendências" "Cria, atualiza ou reabre o sensor em sensores_pendentes numa transação e decide se o operador ainda precisa ser avisado neste episódio." "Python: registrar_sensor_pendente(), _atualizar_pendente()"
                    publicador = component "Publicador de Alertas" "Cria a tarefa na fila de alertas com um nome derivado da leitura (hash). O Cloud Tasks recusa nome repetido, então o alerta não duplica." "Python: enfileirar_alerta(), id_tarefa()"
                }
                filaAlertas = container "Fila de Alertas" "Guarda os alertas até que sejam notificados. Faz novas tentativas em caso de falha." "Cloud Tasks" "Fila"
                notificador = container "Notificador por E-mail" "Monta e envia o e-mail de alerta." "Cloud Run functions / Python" "Function" {
                    receptor = component "Receptor de Eventos" "Confere o tipo do evento (desvio ou sensor_nao_cadastrado) e os campos obrigatórios. Sem destinatário, responde 503 e a fila tenta de novo." "Python: notificar()"
                    seletor = component "Seletor de Destinatários" "Escolhe os destinatários ativos que pediram aquele tipo de evento. Usa EMAIL_DESTINO como reserva." "Python: destinatarios()"
                    formatador = component "Formatador de E-mail" "Monta o assunto e o corpo de cada tipo de evento, com horário local (America/Fortaleza)." "Python: montar_email_desvio(), montar_email_cadastro(), novo_email(), hora_local()"
                    clienteGmail = component "Cliente Gmail" "Lê as credenciais OAuth no cofre (uma vez por instância) e envia a mensagem." "Python: gmail()"
                }
                consulta = container "Consulta de Desvios" "API somente leitura (GET /desvios) que lista os desvios do mais recente ao mais antigo, com filtros por sensor, tipo, situação e data. É privada: só o painel e a equipe autorizada a chamam." "Cloud Run functions / Python" "Function" {
                    rota = component "Rota GET /desvios" "Aceita só GET em / ou /desvios, executa a consulta e devolve {total, desvios} em JSON. Filtro inválido responde 400." "Python: consultar()"
                    montador = component "Montador da Consulta" "Valida os parâmetros (sensor, tipo, situacao, desde, limite) e monta a query: filtros, ordem por detectado_em decrescente e limite." "Python: montar_consulta(), ler_limite(), ler_desde()"
                }
                painel = container "Painel do Operador" "Tela web para ajustar as faixas, cadastrar sensores, resolver pendências, gerenciar destinatários e operadores e consultar os desvios. Só entram operadores autorizados." "Cloud Run / Python (Flask)" "Web" {
                    seguranca = component "Segurança" "Login com Google (OIDC); confere a cada requisição se o e-mail está ativo em operadores; exige token CSRF em todo POST." "Flask + Authlib: login(), callback(), sessao_valida(), login_obrigatorio(), verificar_csrf()"
                    gestaoRede = component "Gestão de Faixas e Sensores" "Cria e edita tipos de medida e faixas; cadastra, edita e descadastra sensores; ao cadastrar um sensor pendente, marca a pendência como resolvida." "Flask: salvar_tipo(), excluir_tipo(), salvar_sensor(), resolver_pendente(), excluir_sensor()"
                    gestaoPessoas = component "Gestão de Destinatários e Operadores" "Define quem recebe cada tipo de e-mail e quem pode entrar no painel. Registra quem alterou e quando." "Flask: salvar_destinatario(), excluir_destinatario(), adicionar_operador(), alternar_operador()"
                    abaDesvios = component "Aba Desvios" "Repassa só os filtros conhecidos à Function de consulta, com um token de identidade da conta sa-painel." "Flask: desvios(), buscar_desvios()"
                }
                configuracao = container "Banco de Dados" "Coleções tipos_medida (faixas), sensores, sensores_pendentes, destinatarios, operadores e desvios." "Firestore" "Banco"
                cofre = container "Cofre de Credenciais" "Guarda as credenciais OAuth usadas para enviar e-mails pela conta do Gmail." "Secret Manager" "Cofre"
            }
        }

        loginGoogle = softwareSystem "Login do Google" "Provedor de identidade (OpenID Connect) usado para autenticar o operador." "Externo"
        gmail = softwareSystem "Gmail" "Serviço de e-mail usado para entregar os alertas." "Externo"

        # Nível 2 (as relações do nível 1 são deduzidas automaticamente)
        sensores.agendador -> sensores.simulador "Aciona periodicamente" "HTTPS (cron)"
        sensores.simulador -> monitoramento.filaLeituras "Enfileira leitura" "Cloud Tasks API"
        monitoramento.filaLeituras -> monitoramento.dataDrift "Entrega leitura" "HTTPS (push)"
        monitoramento.dataDrift -> monitoramento.filaAlertas "Enfileira alerta de desvio ou aviso de sensor não cadastrado" "Cloud Tasks API"
        monitoramento.filaAlertas -> monitoramento.notificador "Entrega alerta" "HTTPS (push)"
        monitoramento.notificador -> monitoramento.cofre "Lê as credenciais OAuth" "Secret Manager API"
        monitoramento.notificador -> monitoramento.configuracao "Lê os destinatários do evento" "Firestore API"
        monitoramento.notificador -> gmail "Envia e-mail de alerta" "Gmail API (HTTPS)"
        operador -> gmail "Lê os alertas em"
        operador -> monitoramento.painel "Cadastra sensores, ajusta faixas e consulta desvios" "HTTPS"
        monitoramento.painel -> loginGoogle "Autentica o operador" "OpenID Connect"
        monitoramento.painel -> monitoramento.configuracao "Lê e grava sensores e faixas; confere se o e-mail é de um operador" "Firestore API"
        monitoramento.painel -> monitoramento.consulta "Pede a lista de desvios (token de identidade da conta do painel)" "HTTPS"
        monitoramento.consulta -> monitoramento.configuracao "Lê os desvios (somente leitura)" "Firestore API"
        monitoramento.dataDrift -> monitoramento.configuracao "Consulta sensor e faixa; registra sensores pendentes" "Firestore API"
        sensores.simulador -> monitoramento.configuracao "Lista os sensores cadastrados" "Firestore API"

        # Nível 3: Simulador de Sensores
        sensores.agendador -> sensores.simulador.orquestrador "Aciona" "HTTPS (cron)"
        sensores.simulador.orquestrador -> monitoramento.configuracao "Lê tipos de medida e sensores ativos" "Firestore API"
        sensores.simulador.orquestrador -> sensores.simulador.gerador "Pede uma medida para o tipo"
        sensores.simulador.orquestrador -> sensores.simulador.publicador "Entrega cada leitura"
        sensores.simulador.publicador -> monitoramento.filaLeituras "Enfileira leitura" "Cloud Tasks API"

        # Nível 3: Detector de Desvios
        monitoramento.filaLeituras -> monitoramento.dataDrift.detector "Entrega leitura" "HTTPS (push, OIDC)"
        monitoramento.dataDrift.detector -> monitoramento.configuracao "Lê o sensor e a faixa do tipo" "Firestore API"
        monitoramento.dataDrift.detector -> monitoramento.dataDrift.pendencias "Sensor sem cadastro"
        monitoramento.dataDrift.detector -> monitoramento.dataDrift.publicador "Medida fora da faixa: pede o alerta"
        monitoramento.dataDrift.pendencias -> monitoramento.configuracao "Grava em sensores_pendentes (transação)" "Firestore API"
        monitoramento.dataDrift.pendencias -> monitoramento.dataDrift.publicador "Primeira vez no episódio: pede o aviso de cadastro"
        monitoramento.dataDrift.publicador -> monitoramento.filaAlertas "Enfileira alerta ou aviso (nome fixo, sem duplicar)" "Cloud Tasks API"

        # Nível 3: Notificador
        monitoramento.filaAlertas -> monitoramento.notificador.receptor "Entrega alerta" "HTTPS (push, OIDC)"
        monitoramento.notificador.receptor -> monitoramento.notificador.seletor "Pede os destinatários do evento"
        monitoramento.notificador.receptor -> monitoramento.notificador.formatador "Pede o e-mail montado"
        monitoramento.notificador.receptor -> monitoramento.notificador.clienteGmail "Envia a mensagem"
        monitoramento.notificador.seletor -> monitoramento.configuracao "Lê destinatarios" "Firestore API"
        monitoramento.notificador.clienteGmail -> monitoramento.cofre "Lê as credenciais OAuth" "Secret Manager API"
        monitoramento.notificador.clienteGmail -> gmail "Envia o e-mail" "Gmail API (HTTPS)"

        # Nível 3: Consulta de Desvios
        monitoramento.consulta.rota -> monitoramento.consulta.montador "Valida os filtros e monta a query"
        monitoramento.consulta.rota -> monitoramento.configuracao "Executa a query em desvios (somente leitura)" "Firestore API"

        # Nível 3: Painel do Operador
        operador -> monitoramento.painel.seguranca "Entra com a conta Google" "HTTPS"
        operador -> monitoramento.painel.gestaoRede "Ajusta faixas, cadastra sensores e resolve pendências" "HTTPS"
        operador -> monitoramento.painel.gestaoPessoas "Gerencia destinatários e operadores" "HTTPS"
        operador -> monitoramento.painel.abaDesvios "Consulta os desvios" "HTTPS"
        monitoramento.painel.seguranca -> loginGoogle "Autentica o operador" "OpenID Connect"
        monitoramento.painel.seguranca -> monitoramento.configuracao "Confere se o e-mail é de um operador ativo" "Firestore API"
        monitoramento.painel.gestaoRede -> monitoramento.painel.seguranca "Exige operador ativo"
        monitoramento.painel.gestaoPessoas -> monitoramento.painel.seguranca "Exige operador ativo"
        monitoramento.painel.abaDesvios -> monitoramento.painel.seguranca "Exige operador ativo"
        monitoramento.painel.gestaoRede -> monitoramento.configuracao "Lê e grava tipos_medida, sensores e sensores_pendentes" "Firestore API"
        monitoramento.painel.gestaoPessoas -> monitoramento.configuracao "Lê e grava destinatarios e operadores" "Firestore API"
        monitoramento.painel.abaDesvios -> monitoramento.consulta.rota "GET /desvios com token de identidade" "HTTPS"

        # Implantação (visão física): tudo é serviço gerenciado pelo Google.
        # Nenhum servidor é criado, atualizado ou escalado pela equipe.
        deploymentEnvironment "Produção" {
            deploymentNode "Google Cloud Platform" "Projeto arq2026. Servidores, sistema operacional e escala ficam por conta do Google." "GCP" {
                deploymentNode "southamerica-east1 (São Paulo)" "Região principal." "Região do GCP" {
                    deploymentNode "Cloud Scheduler" "Job simular-sensores, a cada 5 minutos." "Serviço gerenciado" {
                        containerInstance sensores.agendador
                    }
                    deploymentNode "Cloud Run functions (2ª geração)" "Cada Function escala de 0 a 3 instâncias conforme a demanda; sem tráfego, não há instância rodando. Todas privadas (--no-allow-unauthenticated)." "Python 3.12, 256 MiB, timeout 60 s" {
                        containerInstance sensores.simulador
                        containerInstance monitoramento.dataDrift
                        containerInstance monitoramento.notificador
                        containerInstance monitoramento.consulta
                    }
                    deploymentNode "Cloud Tasks" "Até 20 tentativas, espera de 10 s a 5 min." "Serviço gerenciado" {
                        containerInstance monitoramento.filaLeituras
                        containerInstance monitoramento.filaAlertas
                    }
                    deploymentNode "Firestore (modo nativo)" "Banco de dados (default)." "Serviço gerenciado" {
                        containerInstance monitoramento.configuracao
                    }
                    deploymentNode "Secret Manager" "Segredo gmail-oauth." "Serviço gerenciado" {
                        containerInstance monitoramento.cofre
                    }
                }
                deploymentNode "us-central1 (Iowa)" "O mapeamento de domínio do Cloud Run não existe em São Paulo." "Região do GCP" {
                    deploymentNode "Cloud Run" "Serviço painel; escala a zero." "Python 3.13, gunicorn" {
                        containerInstance monitoramento.painel
                    }
                }
            }
            deploymentNode "Serviços do Google" "Usados pela internet." "Externo" {
                softwareSystemInstance gmail
                softwareSystemInstance loginGoogle
            }
        }
    }

    views {
        systemLandscape "Panorama" "Visão geral da empresa e dos sistemas externos." {
            include *
            autoLayout lr
        }

        systemContext monitoramento "C1-Contexto" "Nível 1: o Sistema de Monitoramento e quem se relaciona com ele." {
            include *
            autoLayout lr
        }

        container monitoramento "C2-Containers" "Nível 2: containers do Sistema de Monitoramento." {
            include *
            autoLayout lr
        }

        container sensores "C2-Sensores" "Nível 2: como os sensores são simulados." {
            include *
            autoLayout lr
        }

        component sensores.simulador "C3-Simulador" "Nível 3: componentes do Simulador de Sensores (functions/simulador/main.py)." {
            include *
            autoLayout lr
        }

        component monitoramento.dataDrift "C3-Data-Drift" "Nível 3: componentes do Detector de Desvios (functions/data_drift/main.py)." {
            include *
            autoLayout lr
        }

        component monitoramento.notificador "C3-Notificador" "Nível 3: componentes do Notificador (functions/notificador/main.py)." {
            include *
            autoLayout lr
        }

        component monitoramento.consulta "C3-Consulta" "Nível 3: componentes da Consulta de Desvios (functions/consulta/main.py)." {
            include *
            autoLayout lr
        }

        component monitoramento.painel "C3-Painel" "Nível 3: componentes do Painel do Operador (painel/app.py)." {
            include *
            autoLayout lr
        }

        deployment * "Produção" "Implantacao" "Implantação no GCP: onde cada container roda. Todos os nós são serviços gerenciados (serverless)." {
            include *
            autoLayout lr
        }

        dynamic monitoramento "Fluxo-Alerta" "Caminho de uma leitura fora da faixa até o e-mail." {
            sensores -> monitoramento.filaLeituras "Enfileira {sensor, tipo, medida, unidade, timestamp}"
            monitoramento.filaLeituras -> monitoramento.dataDrift "Entrega a leitura"
            monitoramento.dataDrift -> monitoramento.configuracao "Consulta a faixa do tipo"
            monitoramento.dataDrift -> monitoramento.filaAlertas "Medida fora da faixa do seu tipo: enfileira alerta"
            monitoramento.filaAlertas -> monitoramento.notificador "Entrega o alerta"
            monitoramento.notificador -> monitoramento.configuracao "Lê os destinatários de alertas de desvio"
            monitoramento.notificador -> monitoramento.cofre "Lê as credenciais OAuth"
            monitoramento.notificador -> gmail "Envia o e-mail via Gmail API"
            autoLayout lr
        }

        dynamic monitoramento.dataDrift "Fluxo-Alerta-Componentes" "O mesmo fluxo de alerta, dentro do Detector de Desvios." {
            monitoramento.filaLeituras -> monitoramento.dataDrift.detector "Entrega a leitura"
            monitoramento.dataDrift.detector -> monitoramento.configuracao "Lê o sensor e a faixa do tipo"
            monitoramento.dataDrift.detector -> monitoramento.dataDrift.publicador "Medida fora da faixa: pede o alerta"
            monitoramento.dataDrift.publicador -> monitoramento.filaAlertas "Cria a tarefa com nome derivado da leitura"
            autoLayout lr
        }

        dynamic monitoramento "Fluxo-Sensor-Nao-Cadastrado" "Sensor desconhecido envia dados: o operador é avisado uma única vez." {
            sensores -> monitoramento.filaLeituras "Enfileira leitura de sensor sem cadastro"
            monitoramento.filaLeituras -> monitoramento.dataDrift "Entrega a leitura"
            monitoramento.dataDrift -> monitoramento.configuracao "Sensor não existe: registra em sensores_pendentes"
            monitoramento.dataDrift -> monitoramento.filaAlertas "Primeira vez no episódio: enfileira aviso de cadastro"
            monitoramento.filaAlertas -> monitoramento.notificador "Entrega o aviso"
            monitoramento.notificador -> monitoramento.configuracao "Lê os destinatários de avisos de cadastro"
            monitoramento.notificador -> gmail "Envia e-mail de cadastro pendente"
            operador -> monitoramento.painel "Cadastra o sensor"
            monitoramento.painel -> monitoramento.configuracao "Grava o sensor e marca a pendência como resolvida"
            autoLayout lr
        }

        dynamic monitoramento "Fluxo-Consulta-Desvios" "O operador consulta o histórico de desvios no painel." {
            operador -> monitoramento.painel "Abre a aba Desvios e aplica filtros"
            monitoramento.painel -> monitoramento.configuracao "Confere se o e-mail é de um operador ativo"
            monitoramento.painel -> monitoramento.consulta "Pede os desvios com o token da conta do painel"
            monitoramento.consulta -> monitoramento.configuracao "Lê os desvios (filtra, ordena e limita)"
            autoLayout lr
        }

        styles {
            element "Element" {
                color #ffffff
            }
            element "Person" {
                shape Person
                background #08427b
            }
            element "Software System" {
                background #1168bd
            }
            element "Externo" {
                background #999999
            }
            element "Container" {
                background #438dd5
            }
            element "Component" {
                background #85bbf0
                color #000000
            }
            element "Function" {
                shape Hexagon
            }
            element "Fila" {
                shape Pipe
                background #85bbf0
                color #000000
            }
            element "Cofre" {
                shape Cylinder
                background #85bbf0
                color #000000
            }
            element "Banco" {
                shape Cylinder
            }
            element "Web" {
                shape WebBrowser
            }
            element "GCP" {
                shape Ellipse
            }
            element "Group" {
                color #444444
            }
            element "Deployment Node" {
                color #000000
            }
        }
    }

}
