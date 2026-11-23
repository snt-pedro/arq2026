workspace "Saneamento Quixadá - Monitoramento IoT" "Modelo C4 do sistema serverless e orientado a eventos que monitora a rede de saneamento de Quixadá." {

    !identifiers hierarchical

    model {
        operador = person "Operador da Rede" "Equipe da empresa de saneamento que acompanha a rede e age quando há anomalias."

        group "Empresa de Saneamento de Quixadá" {

            sensores = softwareSystem "Rede de Sensores IoT (simulada)" "Sensores instalados na rede de água e esgoto. Neste trabalho, são simulados no GCP." {
                agendador = container "Agendador" "Dispara a simulação das leituras em intervalos fixos." "Cloud Scheduler" "GCP"
                simulador = container "Simulador de Sensores" "Gera leituras de vários tipos (pH, pressão, vazão...) no formato {sensor, tipo, medida, unidade, timestamp} e as enfileira." "Cloud Run functions / Python" "Function"
            }

            monitoramento = softwareSystem "Sistema de Monitoramento da Rede" "Recebe as leituras, detecta desvios e avisa a equipe por e-mail." {
                filaLeituras = container "Fila de Leituras" "Guarda as leituras e as entrega, uma a uma, para análise. Faz novas tentativas em caso de falha." "Cloud Tasks" "Fila"
                dataDrift = container "Detector de Desvios (Data Drift)" "Consulta a faixa aceitável do tipo da leitura (ex.: pH entre 6 e 9,5) e, se a medida estiver fora dela, gera um alerta." "Cloud Run functions / Python" "Function"
                filaAlertas = container "Fila de Alertas" "Guarda os alertas até que sejam notificados. Faz novas tentativas em caso de falha." "Cloud Tasks" "Fila"
                notificador = container "Notificador por E-mail" "Monta e envia o e-mail de alerta." "Cloud Run functions / Python" "Function"
                consulta = container "Consulta de Desvios" "API somente leitura (GET /desvios) que lista os desvios do mais recente ao mais antigo, com filtros por sensor, tipo, situação e data. É privada: só o painel e a equipe autorizada a chamam." "Cloud Run functions / Python" "Function"
                painel = container "Painel do Operador" "Tela web para ajustar as faixas, cadastrar sensores, resolver pendências, gerenciar destinatários e operadores e consultar os desvios. Só entram operadores autorizados." "Cloud Run / Python (Flask)" "Web"
                configuracao = container "Banco de Configuração" "Guarda tipos de medida e faixas, sensores, sensores pendentes de cadastro, destinatários dos alertas, operadores autorizados e os desvios registrados." "Firestore" "Banco"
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

        dynamic monitoramento "Fluxo-Sensor-Nao-Cadastrado" "Sensor desconhecido envia dados: o operador é avisado uma única vez." {
            sensores -> monitoramento.filaLeituras "Enfileira leitura de sensor sem cadastro"
            monitoramento.filaLeituras -> monitoramento.dataDrift "Entrega a leitura"
            monitoramento.dataDrift -> monitoramento.configuracao "Sensor não existe: registra em sensores_pendentes"
            monitoramento.dataDrift -> monitoramento.filaAlertas "Primeira vez: enfileira aviso de cadastro"
            monitoramento.filaAlertas -> monitoramento.notificador "Entrega o aviso"
            monitoramento.notificador -> gmail "Envia e-mail de cadastro pendente"
            operador -> monitoramento.painel "Cadastra o sensor"
            monitoramento.painel -> monitoramento.configuracao "Grava o sensor e remove de pendentes"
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
        }
    }

}
