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
                    orquestrador = component "Orquestrador da Simulação" "Coordena a simulação de cada sensor ativo." "Python · simular()"
                    gerador = component "Gerador de Medidas" "Sorteia medidas dentro e fora da faixa." "Python · gerar_medida()"
                    publicador = component "Publicador de Leituras" "Cria a tarefa para a fila." "Python · enfileirar()"
                }
            }

            monitoramento = softwareSystem "Sistema de Monitoramento da Rede" "Recebe as leituras, detecta desvios e mantém o cadastro da rede. Os avisos por e-mail são delegados ao Serviço de Notificação." {
                filaLeituras = container "Fila de Leituras" "Guarda as leituras e as entrega, uma a uma, para análise. Faz novas tentativas em caso de falha." "Cloud Tasks" "Fila"
                dataDrift = container "Detector de Desvios" "Compara a leitura com a faixa, grava desvios e enfileira alertas. Registra sensores sem cadastro." "Cloud Run functions / Python" "Function" {
                    detector = component "Detector" "Confere o cadastro do sensor e compara a medida com os limites." "Python · detectar()"
                    pendencias = component "Registro de Pendências" "Registra sensores que enviaram leituras sem cadastro." "Python · registrar_sensor_pendente()"
                    episodios = component "Controle de Episódios" "Guarda quando o sensor sai da faixa, volta ao normal e tem alerta enfileirado." "Python · atualizar_estado(), marcar_avisado()"
                    historico = component "Registro de Desvios" "Guarda cada leitura fora da faixa uma vez." "Python · registrar_desvio()"
                    publicador = component "Publicador de Alertas" "Cria uma tarefa com nome estável para o alerta." "Python · enfileirar_alerta()"
                }
                consulta = container "Consulta de Desvios" "API somente leitura (GET /desvios) que lista os desvios do mais recente ao mais antigo, com filtros por sensor, tipo, situação e data. É privada: só o painel e a equipe autorizada a chamam." "Cloud Run functions / Python" "Function" {
                    rota = component "Rota GET /desvios" "Recebe filtros e devolve a lista de desvios em JSON." "Python · consultar()"
                    montador = component "Montador da Consulta" "Valida os filtros e monta a consulta ao histórico." "Python · montar_consulta()"
                }
                painel = container "Painel do Operador" "Permite gerenciar a rede, os destinatários e o acesso. Exibe o histórico de desvios." "Cloud Run / Python (Flask)" "Web" {
                    seguranca = component "Segurança" "Autentica o operador e protege as rotas de gestão." "Python · login(), login_obrigatorio()"
                    gestaoRede = component "Gestão de Faixas e Sensores" "Mantém faixas, sensores e pendências de cadastro." "Python · painel(), salvar_sensor()"
                    gestaoPessoas = component "Gestão de Destinatários e Operadores" "Mantém destinatários de alertas e permissões de acesso." "Python · salvar_destinatario(), alternar_operador()"
                    paginasPublicas = component "Páginas Públicas" "Exibe início, privacidade e termos de uso." "Python · inicio(), privacidade(), termos()"
                    abaDesvios = component "Aba Desvios" "Repassa filtros à API de consulta e mostra o histórico." "Python · desvios(), buscar_desvios()"
                }

                # Banco por serviço (bancos lógicos; o dono aparece na descrição)
                bancoCadastro = container "Banco do Cadastro da Rede" "Tipos de medida com suas faixas e sensores instalados. Dono: Painel do Operador. Lido pelo Detector e pelo Simulador." "Firestore: tipos_medida, sensores" "Banco"
                bancoPendencias = container "Banco de Pendências" "Sensores que enviaram dados sem estar cadastrados. Dono: Detector de Desvios. O Painel marca a pendência como resolvida." "Firestore: sensores_pendentes" "Banco"
                bancoAcesso = container "Banco de Acesso" "Operadores autorizados a entrar no painel. Dono: Painel do Operador." "Firestore: operadores" "Banco"
                bancoEstado = container "Banco de Estado dos Sensores" "Situação atual de cada sensor (dentro ou fora da faixa) e se o episódio aberto já foi avisado. Dono: Detector de Desvios." "Firestore: estado_sensores" "Banco"
                bancoDesvios = container "Banco de Desvios" "Histórico com um documento por leitura fora da faixa. O Detector grava e a Consulta lê." "Firestore: desvios" "Banco"
            }

            notificacao = softwareSystem "Serviço de Notificação por E-mail" "Recebe eventos (desvio ou sensor não cadastrado) e avisa as pessoas certas por e-mail." {
                filaAlertas = container "Fila de Alertas" "Recebe e entrega alertas ao Notificador. Em caso de falha, faz novas tentativas até o limite configurado." "Cloud Tasks" "Fila"
                notificador = container "Notificador por E-mail" "Monta e envia o e-mail de alerta para os destinatários do evento." "Cloud Run functions / Python" "Function" {
                    receptor = component "Receptor de Eventos" "Valida o evento e solicita o envio da mensagem." "Python · notificar()"
                    seletor = component "Seletor de Destinatários" "Busca destinatários ativos para o tipo de alerta." "Python · destinatarios()"
                    formatador = component "Formatador de E-mail" "Monta assunto e corpo para desvio ou sensor sem cadastro." "Python · montar_email_desvio(), montar_email_cadastro()"
                    clienteGmail = component "Cliente Gmail" "Obtém as credenciais e prepara o cliente da Gmail API." "Python · gmail()"
                }
                bancoDestinatarios = container "Banco de Destinatários" "Quem recebe cada tipo de evento. Dono: Notificador. Editado pelo Painel do Operador." "Firestore: destinatarios" "Banco"
                cofre = container "Cofre de Credenciais" "Guarda as credenciais OAuth usadas para enviar e-mails pela conta do Gmail." "Secret Manager" "Cofre"
            }
        }

        loginGoogle = softwareSystem "Login do Google (externo)" "Serviço do Google, fora do nosso sistema. Provedor de identidade (OpenID Connect) usado para autenticar o operador." "Externo"
        gmail = softwareSystem "Gmail (externo)" "Serviço de e-mail do Google, fora do nosso sistema, usado para entregar os alertas." "Externo"

        # Resumo das relações do contexto. Os containers abaixo detalham cada ligação.
        sensores -> monitoramento "Fornece leituras e consulta o cadastro de sensores"
        monitoramento -> notificacao "Solicita alertas e mantém os destinatários"
        operador -> monitoramento "Gerencia a rede e consulta desvios"
        monitoramento -> loginGoogle "Autentica operadores"
        notificacao -> gmail "Envia os avisos por e-mail"

        # Nível 2: containers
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
        monitoramento.dataDrift -> notificacao.filaAlertas "Enfileira alertas de desvio e cadastro" "Cloud Tasks API"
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
        monitoramento.consulta.montador -> monitoramento.bancoDesvios "Seleciona a coleção e os filtros" "Firestore API"
        monitoramento.consulta.rota -> monitoramento.bancoDesvios "Executa a consulta" "Firestore API"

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
        monitoramento.painel.abaDesvios -> monitoramento.bancoCadastro "Lista sensores e tipos para os filtros" "Firestore API"
        monitoramento.painel.abaDesvios -> monitoramento.consulta.rota "Busca desvios em" "HTTPS (token de identidade)"

        # Nível 3: Notificador
        notificacao.filaAlertas -> notificacao.notificador.receptor "Entrega alertas para" "HTTPS (push, OIDC)"
        notificacao.notificador.receptor -> notificacao.notificador.seletor "Usa para escolher os destinatários"
        notificacao.notificador.receptor -> notificacao.notificador.formatador "Usa para montar o e-mail"
        notificacao.notificador.receptor -> notificacao.notificador.clienteGmail "Obtém o cliente autenticado"
        notificacao.notificador.seletor -> notificacao.bancoDestinatarios "Lê destinatários ativos" "Firestore API"
        notificacao.notificador.clienteGmail -> notificacao.cofre "Lê credenciais OAuth" "Secret Manager API"
        notificacao.notificador.receptor -> gmail "Envia e-mails por" "Gmail API (HTTPS)"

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
        systemLandscape "Panorama-Saneamento" {
            title "Panorama do monitoramento de saneamento"
            include *
            autoLayout lr
        }

        systemContext monitoramento "C1-Contexto-Monitoramento" {
            title "C1 · Quem usa o monitoramento da rede"
            include *
            include gmail
            autoLayout lr
        }

        container monitoramento "C2-Containers-Monitoramento" {
            title "C2 · Serviços e dados do monitoramento"
            include *
            autoLayout lr
        }

        container notificacao "C2-Containers-Notificacao" {
            title "C2 · Serviço de notificação por e-mail"
            include *
            autoLayout lr
        }

        container sensores "C2-Containers-Sensores" {
            title "C2 · Rede de sensores simulados"
            include *
            autoLayout lr
        }

        component sensores.simulador "C3-Componentes-Simulador" {
            title "C3 · Simulador de sensores"
            include *
            autoLayout lr
        }

        component monitoramento.dataDrift "C3-Componentes-Detector-Desvios" {
            title "C3 · Detector de desvios"
            include *
            autoLayout lr
        }

        component monitoramento.consulta "C3-Componentes-Consulta-Desvios" {
            title "C3 · Consulta do histórico de desvios"
            include *
            autoLayout lr
        }

        component monitoramento.painel "C3-Componentes-Painel" {
            title "C3 · Painel do operador"
            include *
            autoLayout lr
        }

        component notificacao.notificador "C3-Componentes-Notificador" {
            title "C3 · Notificador por e-mail"
            include *
            autoLayout lr
        }

        deployment * "Produção" "Implantacao-GCP" {
            title "Onde cada serviço roda no Google Cloud"
            include *
            exclude "*->*"
            autoLayout lr
        }

        dynamic monitoramento "Fluxo-1-Alerta-de-Desvio" {
            title "Da leitura fora da faixa ao alerta"
            sensores -> monitoramento.filaLeituras "Enfileira {sensor, tipo, medida, unidade, timestamp}"
            monitoramento.filaLeituras -> monitoramento.dataDrift "Entrega a leitura"
            monitoramento.dataDrift -> monitoramento.bancoCadastro "Lê o sensor e a faixa do tipo"
            monitoramento.dataDrift -> monitoramento.bancoEstado "Medida fora da faixa e sensor estava normal: abre um episódio"
            monitoramento.dataDrift -> monitoramento.bancoDesvios "Grava o desvio no histórico"
            monitoramento.dataDrift -> notificacao "Episódio ainda não avisado: enfileira o alerta"
            notificacao -> gmail "Envia o e-mail de alerta"
            autoLayout lr
        }

        dynamic notificacao "Fluxo-2-Envio-do-Email" {
            title "Entrega do alerta por e-mail"
            monitoramento -> notificacao.filaAlertas "Enfileira o alerta (nome derivado da leitura)"
            notificacao.filaAlertas -> notificacao.notificador "Entrega o alerta"
            notificacao.notificador -> notificacao.bancoDestinatarios "Lê os destinatários do evento"
            notificacao.notificador -> notificacao.cofre "Lê as credenciais OAuth (1ª vez da instância)"
            notificacao.notificador -> gmail "Envia o e-mail via Gmail API"
            autoLayout lr
        }

        dynamic monitoramento "Fluxo-3-Sensor-Sem-Cadastro" {
            title "Aviso e cadastro de um sensor desconhecido"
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

        dynamic monitoramento "Fluxo-4-Consulta-de-Desvios" {
            title "Consulta de desvios pelo painel"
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
