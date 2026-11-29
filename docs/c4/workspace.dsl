workspace "Saneamento Quixadá - Monitoramento IoT" "Modelo C4 do sistema serverless e orientado a eventos que monitora a rede de saneamento de Quixadá." {

    !identifiers hierarchical

    # Convenções deste modelo:
    # - Visões C2 (containers) e C3 (componentes) são ESTÁTICAS: cada seta diz quem
    #   depende de quem e para quê, nunca "quando" ou "em que ordem". Ordem e
    #   condições ficam nas visões dinâmicas (Fluxo-*), só no nível de containers.
    # - Banco por serviço: cada conjunto de coleções do Firestore aparece como um
    #   banco lógico com um dono. Fisicamente, todos ficam no mesmo banco (default)
    #   do Firestore (ver a visão de Implantação).

    model {
        operador = person "Operador da Rede" "Equipe da empresa de saneamento que acompanha a rede e age quando há anomalias."

        group "Empresa de Saneamento de Quixadá" {

            sensores = softwareSystem "Rede de Sensores IoT (simulada)" "Sensores instalados na rede de água e esgoto. Neste trabalho, são simulados no GCP." {
                agendador = container "Agendador" "Dispara a simulação das leituras em intervalos fixos (a cada 5 minutos)." "Cloud Scheduler" "GCP"
                simulador = container "Simulador de Sensores" "Gera leituras de vários tipos (pH, pressão, vazão...) no formato {sensor, tipo, medida, unidade, timestamp} e as publica na fila de leituras." "Cloud Run functions / Python" "Function" {
                    orquestrador = component "Orquestrador da Simulação" "Lê os tipos de medida e os sensores ativos e monta uma leitura por sensor. Às vezes inclui a leitura de um sensor sem cadastro (novo-<tipo>-1..3)." "Python: simular()"
                    gerador = component "Gerador de Medidas" "Sorteia a medida dentro da faixa do tipo ou, com probabilidade PROB_DESVIO, fora dela." "Python: gerar_medida()"
                    publicador = component "Publicador de Leituras" "Cria a tarefa na fila de leituras, com token OIDC da conta sa-invocador." "Python: enfileirar()"
                }
            }

            monitoramento = softwareSystem "Sistema de Monitoramento da Rede" "Recebe as leituras, detecta desvios e mantém o cadastro da rede. Os avisos por e-mail são delegados ao Serviço de Notificação." {
                filaLeituras = container "Fila de Leituras" "Guarda as leituras e as entrega, uma a uma, para análise. Faz novas tentativas em caso de falha." "Cloud Tasks" "Fila"
                dataDrift = container "Detector de Desvios (Data Drift)" "Confere o sensor e a faixa aceitável do tipo da leitura (ex.: pH entre 6 e 9,5). Fora da faixa, grava o desvio no histórico e publica um alerta por episódio; sensor sem cadastro vira pendência." "Cloud Run functions / Python" "Function" {
                    detector = component "Detector" "Valida o formato e a medida, confere se o sensor está cadastrado, ativo e com o tipo certo e compara a medida com a faixa do tipo. Erro permanente responde 200; erro temporário, 500." "Python: detectar(), descartar()"
                    pendencias = component "Registro de Pendências" "Cria, atualiza ou reabre o sensor em sensores_pendentes numa transação e decide se o operador ainda precisa ser avisado no episódio." "Python: registrar_sensor_pendente(), _atualizar_pendente()"
                    episodios = component "Controle de Episódios" "Guarda se cada sensor está dentro ou fora da faixa. Abre um episódio quando o sensor sai da faixa e o fecha quando ele volta; ignora leituras mais antigas que a última vista. Garante um e-mail por episódio." "Python: atualizar_estado(), _atualizar_estado(), marcar_avisado()"
                    historico = component "Registro de Desvios" "Grava o desvio em desvios/{id do alerta} com create(): uma entrega repetida não duplica nem sobrescreve o registro. Calcula a situação (acima ou abaixo da faixa)." "Python: registrar_desvio()"
                    publicador = component "Publicador de Alertas" "Cria a tarefa na fila de alertas com um nome derivado da leitura (hash). O Cloud Tasks recusa nome repetido, então o alerta não duplica." "Python: enfileirar_alerta(), id_tarefa()"
                }
                consulta = container "Consulta de Desvios" "API somente leitura (GET /desvios) que lista os desvios do mais recente ao mais antigo, com filtros por sensor, tipo, situação e data. É privada: só o painel e a equipe autorizada a chamam." "Cloud Run functions / Python" "Function" {
                    rota = component "Rota GET /desvios" "Aceita só GET em / ou /desvios, executa a consulta e devolve {total, desvios} em JSON. Filtro inválido responde 400." "Python: consultar()"
                    montador = component "Montador da Consulta" "Valida os parâmetros (sensor, tipo, situacao, desde, limite) e monta a query: filtros, ordem por detectado_em decrescente e limite." "Python: montar_consulta(), ler_limite(), ler_desde()"
                }
                painel = container "Painel do Operador" "Tela web para ajustar as faixas, cadastrar sensores, resolver pendências, gerenciar destinatários e operadores e consultar os desvios. Só entram operadores autorizados." "Cloud Run / Python (Flask)" "Web" {
                    seguranca = component "Segurança" "Login com Google (OIDC); confere a cada requisição se o e-mail está ativo em operadores; exige token CSRF em todo POST." "Flask + Authlib: login(), callback(), logout(), operador_ativo(), sessao_valida(), login_obrigatorio(), verificar_csrf()"
                    gestaoRede = component "Gestão de Faixas e Sensores" "Cria e edita tipos de medida e faixas; cadastra, edita e descadastra sensores; ao cadastrar um sensor pendente, marca a pendência como resolvida." "Flask: painel(), salvar_tipo(), excluir_tipo(), salvar_sensor(), resolver_pendente(), excluir_sensor()"
                    gestaoPessoas = component "Gestão de Destinatários e Operadores" "Define quem recebe cada tipo de e-mail e quem pode entrar no painel. Registra quem alterou e quando." "Flask: salvar_destinatario(), excluir_destinatario(), adicionar_operador(), alternar_operador()"
                    paginasPublicas = component "Páginas Públicas" "Página inicial, política de privacidade e termos de uso. Abertas sem login, como exige o Branding da tela de consentimento do OAuth." "Flask: inicio(), privacidade(), termos()"
                    abaDesvios = component "Aba Desvios" "Repassa só os filtros conhecidos à Function de consulta, com um token de identidade da conta sa-painel." "Flask: desvios(), buscar_desvios()"
                }

                # Banco por serviço (bancos lógicos; o dono aparece na descrição)
                bancoCadastro = container "Banco do Cadastro da Rede" "Tipos de medida com suas faixas e sensores instalados. Dono: Painel do Operador. Lido pelo Detector e pelo Simulador." "Firestore: tipos_medida, sensores" "Banco"
                bancoPendencias = container "Banco de Pendências" "Sensores que enviaram dados sem estar cadastrados. Dono: Detector de Desvios. O Painel marca a pendência como resolvida." "Firestore: sensores_pendentes" "Banco"
                bancoAcesso = container "Banco de Acesso" "Operadores autorizados a entrar no painel. Dono: Painel do Operador." "Firestore: operadores" "Banco"
                bancoEstado = container "Banco de Estado dos Sensores" "Situação atual de cada sensor (dentro ou fora da faixa) e se o episódio aberto já foi avisado. Dono: Detector de Desvios." "Firestore: estado_sensores" "Banco"
                bancoDesvios = container "Banco de Desvios" "Histórico dos desvios detectados, um documento por alerta (mesmo ID da tarefa). Dono: Detector de Desvios, que grava. A Consulta de Desvios só lê." "Firestore: desvios" "Banco"
            }

            notificacao = softwareSystem "Serviço de Notificação por E-mail" "Recebe eventos (desvio ou sensor não cadastrado) e avisa as pessoas certas por e-mail. É um sistema à parte: o Monitoramento só conhece a fila de entrada dele." {
                filaAlertas = container "Fila de Alertas" "Porta de entrada do serviço. Guarda os alertas até que sejam notificados. Faz novas tentativas em caso de falha." "Cloud Tasks" "Fila"
                notificador = container "Notificador por E-mail" "Monta e envia o e-mail de alerta para os destinatários do evento." "Cloud Run functions / Python" "Function" {
                    receptor = component "Receptor de Eventos" "Confere o tipo do evento (desvio ou sensor_nao_cadastrado) e os campos obrigatórios. Sem destinatário, responde 503 e a fila tenta de novo." "Python: notificar()"
                    seletor = component "Seletor de Destinatários" "Escolhe os destinatários ativos que pediram aquele tipo de evento. Usa EMAIL_DESTINO como reserva." "Python: destinatarios()"
                    formatador = component "Formatador de E-mail" "Monta o assunto e o corpo de cada tipo de evento, com horário local (America/Fortaleza)." "Python: montar_email_desvio(), montar_email_cadastro(), novo_email(), hora_local()"
                    clienteGmail = component "Cliente Gmail" "Lê as credenciais OAuth no cofre (uma vez por instância) e envia a mensagem." "Python: gmail()"
                }
                bancoDestinatarios = container "Banco de Destinatários" "Quem recebe cada tipo de evento. Dono: Notificador. Editado pelo Painel do Operador." "Firestore: destinatarios" "Banco"
                cofre = container "Cofre de Credenciais" "Guarda as credenciais OAuth usadas para enviar e-mails pela conta do Gmail." "Secret Manager" "Cofre"
            }
        }

        loginGoogle = softwareSystem "Login do Google" "Provedor de identidade (OpenID Connect) usado para autenticar o operador." "Externo"
        gmail = softwareSystem "Gmail" "Serviço de e-mail usado para entregar os alertas." "Externo"

        # Nível 2: containers (as relações do nível 1 são deduzidas automaticamente)
        # Rede de Sensores
        sensores.agendador -> sensores.simulador "Aciona periodicamente" "HTTPS (cron)"
        sensores.simulador -> monitoramento.filaLeituras "Publica leituras em" "Cloud Tasks API"
        sensores.simulador -> monitoramento.bancoCadastro "Lê tipos de medida e sensores ativos" "Firestore API"

        # Monitoramento
        monitoramento.filaLeituras -> monitoramento.dataDrift "Entrega leituras para" "HTTPS (push, OIDC)"
        monitoramento.dataDrift -> monitoramento.bancoCadastro "Lê sensores e faixas" "Firestore API"
        monitoramento.dataDrift -> monitoramento.bancoPendencias "Lê e grava sensores pendentes" "Firestore API"
        monitoramento.dataDrift -> monitoramento.bancoDesvios "Grava desvios" "Firestore API"
        monitoramento.dataDrift -> monitoramento.bancoEstado "Lê e grava o estado de cada sensor" "Firestore API"
        monitoramento.dataDrift -> notificacao.filaAlertas "Publica alertas de desvio e avisos de sensor não cadastrado em" "Cloud Tasks API"
        monitoramento.consulta -> monitoramento.bancoDesvios "Lê desvios" "Firestore API"
        operador -> monitoramento.painel "Cadastra sensores, ajusta faixas e consulta desvios" "HTTPS"
        monitoramento.painel -> loginGoogle "Autentica operadores com" "OpenID Connect"
        monitoramento.painel -> monitoramento.bancoAcesso "Lê e grava operadores" "Firestore API"
        monitoramento.painel -> monitoramento.bancoCadastro "Lê e grava tipos de medida e sensores" "Firestore API"
        monitoramento.painel -> monitoramento.bancoPendencias "Lista e resolve pendências" "Firestore API"
        monitoramento.painel -> notificacao.bancoDestinatarios "Lê e grava destinatários" "Firestore API"
        monitoramento.painel -> monitoramento.consulta "Busca desvios em" "HTTPS (token de identidade)"

        # Notificação
        notificacao.filaAlertas -> notificacao.notificador "Entrega alertas para" "HTTPS (push, OIDC)"
        notificacao.notificador -> notificacao.bancoDestinatarios "Lê destinatários" "Firestore API"
        notificacao.notificador -> notificacao.cofre "Lê credenciais OAuth" "Secret Manager API"
        notificacao.notificador -> gmail "Envia e-mails por" "Gmail API (HTTPS)"
        operador -> gmail "Lê os alertas em"

        # Nível 3: Simulador de Sensores
        sensores.agendador -> sensores.simulador.orquestrador "Aciona" "HTTPS (cron)"
        sensores.simulador.orquestrador -> monitoramento.bancoCadastro "Lê tipos de medida e sensores ativos" "Firestore API"
        sensores.simulador.orquestrador -> sensores.simulador.gerador "Usa para sortear medidas"
        sensores.simulador.orquestrador -> sensores.simulador.publicador "Usa para publicar leituras"
        sensores.simulador.publicador -> monitoramento.filaLeituras "Cria tarefas em" "Cloud Tasks API"

        # Nível 3: Detector de Desvios
        monitoramento.filaLeituras -> monitoramento.dataDrift.detector "Entrega leituras para" "HTTPS (push, OIDC)"
        monitoramento.dataDrift.detector -> monitoramento.bancoCadastro "Lê sensores e faixas" "Firestore API"
        monitoramento.dataDrift.detector -> monitoramento.dataDrift.pendencias "Usa para registrar sensores sem cadastro"
        monitoramento.dataDrift.detector -> monitoramento.dataDrift.episodios "Usa para saber se o episódio já foi avisado"
        monitoramento.dataDrift.episodios -> monitoramento.bancoEstado "Lê e grava (transação)" "Firestore API"
        monitoramento.dataDrift.detector -> monitoramento.dataDrift.historico "Usa para registrar desvios no histórico"
        monitoramento.dataDrift.detector -> monitoramento.dataDrift.publicador "Usa para publicar um alerta por episódio"
        monitoramento.dataDrift.historico -> monitoramento.bancoDesvios "Grava desvios (create, sem sobrescrever)" "Firestore API"
        monitoramento.dataDrift.pendencias -> monitoramento.bancoPendencias "Lê e grava (transação)" "Firestore API"
        monitoramento.dataDrift.pendencias -> monitoramento.dataDrift.publicador "Usa para publicar avisos de cadastro"
        monitoramento.dataDrift.publicador -> notificacao.filaAlertas "Cria tarefas nomeadas em" "Cloud Tasks API"

        # Nível 3: Consulta de Desvios
        monitoramento.consulta.rota -> monitoramento.consulta.montador "Usa para validar filtros e montar a query"
        monitoramento.consulta.rota -> monitoramento.bancoDesvios "Lê desvios" "Firestore API"

        # Nível 3: Painel do Operador
        operador -> monitoramento.painel.seguranca "Entra com a conta Google" "HTTPS"
        operador -> monitoramento.painel.gestaoRede "Ajusta faixas, cadastra sensores e resolve pendências" "HTTPS"
        operador -> monitoramento.painel.gestaoPessoas "Gerencia destinatários e operadores" "HTTPS"
        operador -> monitoramento.painel.abaDesvios "Consulta os desvios" "HTTPS"
        operador -> monitoramento.painel.paginasPublicas "Lê a página inicial, a privacidade e os termos" "HTTPS"
        monitoramento.painel.seguranca -> loginGoogle "Autentica operadores com" "OpenID Connect"
        monitoramento.painel.seguranca -> monitoramento.bancoAcesso "Lê operadores ativos" "Firestore API"
        monitoramento.painel.gestaoRede -> monitoramento.painel.seguranca "Protegida por"
        monitoramento.painel.gestaoPessoas -> monitoramento.painel.seguranca "Protegida por"
        monitoramento.painel.abaDesvios -> monitoramento.painel.seguranca "Protegida por"
        monitoramento.painel.gestaoRede -> monitoramento.bancoCadastro "Lê e grava tipos de medida e sensores" "Firestore API"
        monitoramento.painel.gestaoRede -> monitoramento.bancoPendencias "Lista e resolve pendências" "Firestore API"
        monitoramento.painel.gestaoPessoas -> monitoramento.bancoAcesso "Lê e grava operadores" "Firestore API"
        monitoramento.painel.gestaoPessoas -> notificacao.bancoDestinatarios "Lê e grava destinatários" "Firestore API"
        monitoramento.painel.abaDesvios -> monitoramento.consulta.rota "Busca desvios em" "HTTPS (token de identidade)"

        # Nível 3: Notificador
        notificacao.filaAlertas -> notificacao.notificador.receptor "Entrega alertas para" "HTTPS (push, OIDC)"
        notificacao.notificador.receptor -> notificacao.notificador.seletor "Usa para escolher os destinatários"
        notificacao.notificador.receptor -> notificacao.notificador.formatador "Usa para montar o e-mail"
        notificacao.notificador.receptor -> notificacao.notificador.clienteGmail "Usa para enviar o e-mail"
        notificacao.notificador.seletor -> notificacao.bancoDestinatarios "Lê destinatários ativos" "Firestore API"
        notificacao.notificador.clienteGmail -> notificacao.cofre "Lê credenciais OAuth" "Secret Manager API"
        notificacao.notificador.clienteGmail -> gmail "Envia e-mails por" "Gmail API (HTTPS)"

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
                        containerInstance monitoramento.consulta
                        containerInstance notificacao.notificador
                    }
                    deploymentNode "Cloud Tasks" "Até 20 tentativas, espera de 10 s a 5 min." "Serviço gerenciado" {
                        containerInstance monitoramento.filaLeituras
                        containerInstance notificacao.filaAlertas
                    }
                    deploymentNode "Firestore (modo nativo)" "Um único banco (default). Cada banco lógico dos diagramas C2 é um grupo de coleções dele." "Serviço gerenciado" {
                        containerInstance monitoramento.bancoCadastro
                        containerInstance monitoramento.bancoPendencias
                        containerInstance monitoramento.bancoAcesso
                        containerInstance monitoramento.bancoDesvios
                        containerInstance monitoramento.bancoEstado
                        containerInstance notificacao.bancoDestinatarios
                    }
                    deploymentNode "Secret Manager" "Segredo gmail-oauth." "Serviço gerenciado" {
                        containerInstance notificacao.cofre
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

        container monitoramento "C2-Containers" "Nível 2 (estático): containers do Sistema de Monitoramento, com um banco lógico por serviço." {
            include *
            autoLayout lr
        }

        container notificacao "C2-Notificacao" "Nível 2 (estático): containers do Serviço de Notificação por E-mail." {
            include *
            autoLayout lr
        }

        container sensores "C2-Sensores" "Nível 2 (estático): como os sensores são simulados." {
            include *
            autoLayout lr
        }

        component sensores.simulador "C3-Simulador" "Nível 3 (estático): componentes do Simulador de Sensores (functions/simulador/main.py)." {
            include *
            autoLayout lr
        }

        component monitoramento.dataDrift "C3-Data-Drift" "Nível 3 (estático): componentes do Detector de Desvios (functions/data_drift/main.py)." {
            include *
            autoLayout lr
        }

        component monitoramento.consulta "C3-Consulta" "Nível 3 (estático): componentes da Consulta de Desvios (functions/consulta/main.py)." {
            include *
            autoLayout lr
        }

        component monitoramento.painel "C3-Painel" "Nível 3 (estático): componentes do Painel do Operador (painel/app.py)." {
            include *
            autoLayout lr
        }

        component notificacao.notificador "C3-Notificador" "Nível 3 (estático): componentes do Notificador (functions/notificador/main.py)." {
            include *
            autoLayout lr
        }

        deployment * "Produção" "Implantacao" "Implantação no GCP: onde cada container roda. Todos os nós são serviços gerenciados (serverless)." {
            include *
            autoLayout lr
        }

        dynamic monitoramento "Fluxo-Alerta" "Caminho de uma leitura fora da faixa até o e-mail. Leituras seguintes do mesmo episódio só vão para o histórico." {
            sensores -> monitoramento.filaLeituras "Enfileira {sensor, tipo, medida, unidade, timestamp}"
            monitoramento.filaLeituras -> monitoramento.dataDrift "Entrega a leitura"
            monitoramento.dataDrift -> monitoramento.bancoCadastro "Lê o sensor e a faixa do tipo"
            monitoramento.dataDrift -> monitoramento.bancoEstado "Medida fora da faixa e sensor estava normal: abre um episódio"
            monitoramento.dataDrift -> monitoramento.bancoDesvios "Grava o desvio no histórico"
            monitoramento.dataDrift -> notificacao "Episódio ainda não avisado: enfileira o alerta"
            notificacao -> gmail "Envia o e-mail de alerta"
            autoLayout lr
        }

        dynamic notificacao "Fluxo-Notificacao" "O que acontece dentro do Serviço de Notificação quando chega um alerta." {
            monitoramento -> notificacao.filaAlertas "Enfileira o alerta (nome derivado da leitura)"
            notificacao.filaAlertas -> notificacao.notificador "Entrega o alerta"
            notificacao.notificador -> notificacao.bancoDestinatarios "Lê os destinatários do evento"
            notificacao.notificador -> notificacao.cofre "Lê as credenciais OAuth (1ª vez da instância)"
            notificacao.notificador -> gmail "Envia o e-mail via Gmail API"
            autoLayout lr
        }

        dynamic monitoramento "Fluxo-Sensor-Nao-Cadastrado" "Sensor desconhecido envia dados: o operador é avisado uma única vez." {
            sensores -> monitoramento.filaLeituras "Enfileira leitura de sensor sem cadastro"
            monitoramento.filaLeituras -> monitoramento.dataDrift "Entrega a leitura"
            monitoramento.dataDrift -> monitoramento.bancoCadastro "Procura o sensor: não existe"
            monitoramento.dataDrift -> monitoramento.bancoPendencias "Registra em sensores_pendentes"
            monitoramento.dataDrift -> notificacao "Primeira vez no episódio: enfileira aviso de cadastro"
            notificacao -> gmail "Envia e-mail de cadastro pendente"
            operador -> monitoramento.painel "Cadastra o sensor"
            monitoramento.painel -> monitoramento.bancoCadastro "Grava o sensor"
            monitoramento.painel -> monitoramento.bancoPendencias "Marca a pendência como resolvida"
            autoLayout lr
        }

        dynamic monitoramento "Fluxo-Consulta-Desvios" "O operador consulta o histórico de desvios no painel." {
            operador -> monitoramento.painel "Abre a aba Desvios e aplica filtros"
            monitoramento.painel -> monitoramento.bancoAcesso "Confere se o e-mail é de um operador ativo"
            monitoramento.painel -> monitoramento.consulta "Pede os desvios com o token da conta do painel"
            monitoramento.consulta -> monitoramento.bancoDesvios "Lê os desvios (filtra, ordena e limita)"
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
