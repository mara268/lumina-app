/* =====================================================================
   LÚMINA: CASA INTELIGENTE (ESP32) — versão 11.0 com ModBus TCP

   Baseado no projeto "Automação Residencial com ESP32 9.0 (Cortina Ponte H)".
   Tudo o que existia continua funcionando, com os mesmos pinos e movimentos:
     - portão da garagem (2 servos), janela dupla (2 servos)
     - cortina do quarto (motor DC + mini ponte H)
     - cortina automática pelo sensor de luz (LDR)
     - página de controle local (rede própria da maquete + login)

   Comunicação com o jogo: ModBus TCP
     O ESP32 é o SERVIDOR ModBus TCP (o antigo "escravo"), na porta 502.
     O app Lúmina é o CLIENTE (o antigo "mestre"): ele lê e escreve na
     memória da maquete pelo Wi-Fi. O celular precisa estar na mesma rede
     da maquete: a rede própria dela (ESP32_Casa_Inteligente, IP 192.168.4.1)
     ou o Wi-Fi do local escolhido pelo WiFiManager.

   MAPA DE REGISTRADORES (endereços começam em 0; ver também maquete/LEIA-ME.md
   e lib/modbus/mapa_maquete.dart no app — os três precisam ser iguais)

     COILS (ler: função 01; escrever: funções 05 e 15)
       0  portão da garagem   1 = aberto,  0 = fechado
       1  janela dupla        1 = aberta,  0 = fechada
       2  cortina do quarto   1 = aberta,  0 = fechada
       3  cortina automática  1 = ativada, 0 = desativada

     ENTRADAS DISCRETAS (ler: função 02)
       0  em movimento        1 enquanto um motor se move ou há comando na fila
       1  claro               1 quando o LDR passa do limite alto

     REGISTRADORES DE ENTRADA (ler: função 04)
       0  luz                 leitura do LDR (0 a 4095)
       1  versão do mapa      1

   Bibliotecas (Arduino IDE > Gerenciador de Bibliotecas):
     - ESP32Servo (Kevin Harrington)
     - modbus-esp8266 (Alexander Emelianov) — apesar do nome, funciona no ESP32
     - WiFiManager (tzapu)
   ===================================================================== */

#include <WiFi.h>
#include <ESP32Servo.h>
#include <ModbusIP_ESP8266.h>
#include <WiFiManager.h>
#include <base64.h>
#include "segredos.h"

// ---------------------------------------------------------------------
// Servos
// ---------------------------------------------------------------------
Servo motorGaragem;
Servo motorGaragem2;
Servo motorJanelaEsq;
Servo motorJanelaDir;

// ---------------------------------------------------------------------
// Pinos do ESP32 (iguais à versão 9.0)
// ---------------------------------------------------------------------
const int pinoGaragem = 13;
const int pinoGaragem2 = 32;
const int pinoJanelaEsq = 25;
const int pinoJanelaDir = 26;
const int sensorLDR = 34;
const int pinoCortinaIN1 = 27;  // sentido 1 (abrir)
const int pinoCortinaIN2 = 14;  // sentido 2 (fechar)

// ---------------------------------------------------------------------
// Ângulos e tempos (iguais à versão 9.0)
// ---------------------------------------------------------------------
const int GARAGEM_FECHADA = 0;
const int GARAGEM_ABERTA = 95;
const int JANELA_ESQ_FECHADA = 0;
const int JANELA_DIR_FECHADA = 100;

const int tempoMovimentoCortina = 2000;  // ms girando o motor da cortina

const int LDR_LIMITE_ALTO = 4000;   // acima disso: abre a cortina
const int LDR_LIMITE_BAIXO = 3500;  // abaixo disso: fecha a cortina

const long intervaloLDR = 1000;
unsigned long tempoAnteriorLDR = 0;
int ultimaLeituraLDR = 0;

// ---------------------------------------------------------------------
// Mapa de registradores ModBus
// ---------------------------------------------------------------------
const uint16_t COIL_PORTAO = 0;
const uint16_t COIL_JANELA = 1;
const uint16_t COIL_CORTINA = 2;
const uint16_t COIL_AUTOMATICO = 3;
const uint16_t QUANTIDADE_COILS = 4;

const uint16_t ENTRADA_EM_MOVIMENTO = 0;
const uint16_t ENTRADA_CLARO = 1;

const uint16_t REG_LUZ = 0;
const uint16_t REG_VERSAO_MAPA = 1;

const uint16_t VERSAO_MAPA = 1;

ModbusIP mb;

// ---------------------------------------------------------------------
// Estado dos dispositivos (true = aberta / ativado)
// ---------------------------------------------------------------------
bool portaoAberto = false;
bool janelaAberta = false;
bool cortinaAberta = false;
bool automaticoAtivado = true;

// ---------------------------------------------------------------------
// Fila de comandos vindos da rede
//
// Os motores levam até 2 s para se mover. Se o ESP32 movesse o motor no
// instante em que a mensagem ModBus chega, a resposta ao app atrasaria.
// Por isso a mensagem só anota o pedido na fila e é respondida na hora;
// o loop() executa os pedidos, um de cada vez, na ordem em que chegaram.
// ---------------------------------------------------------------------
struct Comando {
  uint16_t coil;
  bool valor;
};
const int TAMANHO_FILA = 16;
Comando fila[TAMANHO_FILA];
int inicioFila = 0;
int quantidadeNaFila = 0;

// true quando o próprio ESP32 atualiza um coil (para não virar um novo pedido)
bool atualizandoLocal = false;

// ---------------------------------------------------------------------
// Página local (plano B)
// ---------------------------------------------------------------------
WiFiServer server(80);
String header;
String credenciaisBase64;
const long timeoutTime = 2000;
unsigned long previousTime = 0;

// ===================================================================
// MOTORES (iguais à versão 9.0)
// ===================================================================

void acionarMotorCortina(String acao) {
  if (acao == "abrir") {
    digitalWrite(pinoCortinaIN1, HIGH);
    digitalWrite(pinoCortinaIN2, LOW);
    delay(tempoMovimentoCortina);
  } else if (acao == "fechar") {
    digitalWrite(pinoCortinaIN1, LOW);
    digitalWrite(pinoCortinaIN2, HIGH);
    delay(tempoMovimentoCortina);
  }
  digitalWrite(pinoCortinaIN1, LOW);
  digitalWrite(pinoCortinaIN2, LOW);
}

void abrirJanelaSuave(int speed) {
  for (int pos = 0; pos <= 100; pos++) {
    motorJanelaEsq.write(pos);
    motorJanelaDir.write(100 - pos);
    delay(speed);
  }
}

void fecharJanelaSuave(int speed) {
  for (int pos = 100; pos >= 0; pos--) {
    motorJanelaEsq.write(pos);
    motorJanelaDir.write(100 - pos);
    delay(speed);
  }
}

void moverGaragemSuave(int angle, int speed) {
  int posAtual = motorGaragem.read();
  if (angle > posAtual) {
    for (int p = posAtual; p <= angle; p++) {
      motorGaragem.write(p);
      motorGaragem2.write(100 - p);
      delay(speed);
    }
  } else {
    for (int p = posAtual; p >= angle; p--) {
      motorGaragem.write(p);
      motorGaragem2.write(100 - p);
      delay(speed);
    }
  }
}

// ===================================================================
// MODBUS
// ===================================================================

/// Copia o estado de um dispositivo para o coil correspondente.
void atualizarCoil(uint16_t coil, bool valor) {
  atualizandoLocal = true;
  mb.Coil(coil, valor);
  atualizandoLocal = false;
}

/// Atualiza as entradas discretas e o registrador da luz.
void atualizarEntradas() {
  mb.Ists(ENTRADA_EM_MOVIMENTO, quantidadeNaFila > 0);
  mb.Ists(ENTRADA_CLARO, ultimaLeituraLDR > LDR_LIMITE_ALTO);
  mb.Ireg(REG_LUZ, ultimaLeituraLDR);
}

/// Chamada pela biblioteca quando o app escreve um coil (funções 05 e 15).
/// Devolve o valor que fica guardado no coil.
uint16_t aoEscreverCoil(TRegister* reg, uint16_t valor) {
  if (atualizandoLocal) return valor;
  uint16_t coil = reg->address.address;
  bool ligar = COIL_BOOL(valor);
  Serial.printf("ModBus: coil %u <- %d\n", coil, ligar ? 1 : 0);

  if (coil == COIL_AUTOMATICO) {
    automaticoAtivado = ligar;  // não tem motor: vale na hora
    return valor;
  }
  if (quantidadeNaFila < TAMANHO_FILA) {
    fila[(inicioFila + quantidadeNaFila) % TAMANHO_FILA] = {coil, ligar};
    quantidadeNaFila++;
    mb.Ists(ENTRADA_EM_MOVIMENTO, true);
  }
  return valor;
}

// ===================================================================
// COMANDOS (usados pelo ModBus, pela página local e pelo sensor de luz)
// ===================================================================

/// Move um dispositivo (como na versão 9.0) e atualiza o coil dele.
void executar(uint16_t coil, bool abrir) {
  switch (coil) {
    case COIL_PORTAO:
      portaoAberto = abrir;
      moverGaragemSuave(abrir ? GARAGEM_ABERTA : GARAGEM_FECHADA, 15);
      break;
    case COIL_JANELA:
      if (abrir && !janelaAberta) abrirJanelaSuave(15);
      if (!abrir && janelaAberta) fecharJanelaSuave(15);
      janelaAberta = abrir;
      break;
    case COIL_CORTINA:
      cortinaAberta = abrir;
      acionarMotorCortina(abrir ? "abrir" : "fechar");
      break;
    case COIL_AUTOMATICO:
      automaticoAtivado = abrir;
      break;
    default:
      return;
  }
  atualizarCoil(coil, abrir);
  Serial.printf("Executado: coil %u = %d\n", coil, abrir ? 1 : 0);
}

/// Executa o próximo pedido da fila (um por volta do loop).
void processarFila() {
  if (quantidadeNaFila == 0) return;
  Comando c = fila[inicioFila];
  executar(c.coil, c.valor);
  inicioFila = (inicioFila + 1) % TAMANHO_FILA;
  quantidadeNaFila--;
  atualizarEntradas();
}

/// Comandos da página local ("janela/abrir", "porta/fechar"...).
bool executarComandoTexto(String comando) {
  comando.trim();
  if (comando == "porta/abrir") executar(COIL_PORTAO, true);
  else if (comando == "porta/fechar") executar(COIL_PORTAO, false);
  else if (comando == "janela/abrir") executar(COIL_JANELA, true);
  else if (comando == "janela/fechar") executar(COIL_JANELA, false);
  else if (comando == "cortina/abrir") executar(COIL_CORTINA, true);
  else if (comando == "cortina/fechar") executar(COIL_CORTINA, false);
  else if (comando == "auto/ativar") executar(COIL_AUTOMATICO, true);
  else if (comando == "auto/desativar") executar(COIL_AUTOMATICO, false);
  else return false;
  return true;
}

void controlarCortinaAutomatica() {
  if (millis() - tempoAnteriorLDR < intervaloLDR) return;
  tempoAnteriorLDR = millis();

  ultimaLeituraLDR = analogRead(sensorLDR);
  atualizarEntradas();

  if (!automaticoAtivado || quantidadeNaFila > 0) return;
  if (ultimaLeituraLDR > LDR_LIMITE_ALTO && !cortinaAberta) {
    executar(COIL_CORTINA, true);
  } else if (ultimaLeituraLDR < LDR_LIMITE_BAIXO && cortinaAberta) {
    executar(COIL_CORTINA, false);
  }
}

// ===================================================================
// PÁGINA LOCAL (plano B, igual à versão 9.0)
// ===================================================================

String texto(bool aberta) { return aberta ? "Aberta" : "Fechada"; }

void enviarPaginaHTML(WiFiClient &client) {
  client.println("HTTP/1.1 200 OK\nContent-type:text/html\nConnection: close\n");
  client.println("<!DOCTYPE html><html><head><meta charset='UTF-8'><meta name='viewport' content='width=device-width, initial-scale=1'>");
  client.println("<style>");
  client.println(":root { --bg: #f2f2f2; --card: #ffffff; --text: #222222; --shadow: rgba(0,0,0,0.1); }");
  client.println("body.dark { --bg: #121212; --card: #1f1f1f; --text: #f5f5f5; --shadow: rgba(255,255,255,0.05); }");
  client.println("body { font-family: sans-serif; text-align: center; background-color: var(--bg); color: var(--text); padding: 20px; margin: 0; }");
  client.println(".card { background: var(--card); padding: 20px; border-radius: 15px; margin: 0 auto 15px auto; max-width: 400px; box-shadow: 0 4px 8px var(--shadow); }");
  client.println(".btn { display: inline-block; padding: 15px 30px; color: white; text-decoration: none; border-radius: 8px; margin: 5px; font-weight: bold; }");
  client.println(".on { background: #4CAF50; } .off { background: #f44336; } .auto { background: #2196F3; }");
  client.println(".theme-btn { background: #555; color: white; padding: 10px 20px; border-radius: 8px; border: none; font-size: 16px; margin-top: 10px; }");
  client.println("</style></head><body>");
  client.println("<h1>CASA INTELIGENTE</h1>");
  String rede = "<p>ModBus TCP na porta 502. IP na rede da maquete: " + WiFi.softAPIP().toString();
  if (WiFi.status() == WL_CONNECTED) rede += ". IP no Wi-Fi do local: " + WiFi.localIP().toString();
  client.println(rede + "</p>");
  client.println("<button class='theme-btn' onclick='alternarTema()'>Modo Claro/Escuro</button><br><br>");
  client.println("<div class='card'><h2>Portão Garagem: " + texto(portaoAberto) + "</h2>");
  client.println("<a href='/porta/abrir' class='btn on'>ABRIR</a><a href='/porta/fechar' class='btn off'>FECHAR</a></div>");
  client.println("<div class='card'><h2>Janela Dupla: " + texto(janelaAberta) + "</h2>");
  client.println("<a href='/janela/abrir' class='btn on'>ABRIR</a><a href='/janela/fechar' class='btn off'>FECHAR</a></div>");
  client.println("<div class='card'><h2>Cortina Quarto: " + texto(cortinaAberta) + "</h2>");
  client.println("<p>Automático: " + String(automaticoAtivado ? "Ativado" : "Desativado") + "</p>");
  client.println("<a href='/cortina/abrir' class='btn on'>ABRIR</a><a href='/cortina/fechar' class='btn off'>FECHAR</a><br><br>");
  if (automaticoAtivado) {
    client.println("<a href='/auto/desativar' class='btn off'>DESATIVAR AUTO</a>");
  } else {
    client.println("<a href='/auto/ativar' class='btn auto'>ATIVAR AUTO</a>");
  }
  client.println("</div>");
  client.println("<script>");
  client.println("function alternarTema(){document.body.classList.toggle('dark');localStorage.setItem('tema',document.body.classList.contains('dark')?'escuro':'claro');}");
  client.println("window.onload=function(){if(localStorage.getItem('tema')==='escuro'){document.body.classList.add('dark');}};");
  client.println("</script></body></html>");
}

void atenderPaginaLocal() {
  WiFiClient client = server.available();
  if (!client) return;

  String currentLine = "";
  unsigned long currentTime = millis();
  previousTime = currentTime;

  while (client.connected() && currentTime - previousTime <= timeoutTime) {
    currentTime = millis();
    if (!client.available()) continue;
    char c = client.read();
    header += c;
    if (c == '\n') {
      if (currentLine.length() == 0) {
        String authHeader = "Authorization: Basic " + credenciaisBase64;
        if (header.indexOf(authHeader) >= 0) {
          const char* comandos[] = {"porta/abrir", "porta/fechar", "janela/abrir", "janela/fechar",
                                    "cortina/abrir", "cortina/fechar", "auto/ativar", "auto/desativar"};
          for (const char* comando : comandos) {
            if (header.indexOf(String("GET /") + comando) >= 0) {
              executarComandoTexto(comando);
              break;
            }
          }
          enviarPaginaHTML(client);
        } else {
          client.println("HTTP/1.1 401 Unauthorized");
          client.println("WWW-Authenticate: Basic realm=\"Acesso Restrito Smart Home\"");
          client.println("Content-type:text/html");
          client.println("Connection: close");
          client.println();
          client.println("<!DOCTYPE html><html><body><h1>401 - Acesso Negado</h1></body></html>");
        }
        break;
      } else {
        currentLine = "";
      }
    } else if (c != '\r') {
      currentLine += c;
    }
  }
  header = "";
  client.stop();
}

// ===================================================================
// SETUP E LOOP
// ===================================================================

void setup() {
  Serial.begin(115200);

  ESP32PWM::allocateTimer(0);
  ESP32PWM::allocateTimer(1);
  ESP32PWM::allocateTimer(2);
  ESP32PWM::allocateTimer(3);

  pinMode(sensorLDR, INPUT);
  pinMode(pinoCortinaIN1, OUTPUT);
  pinMode(pinoCortinaIN2, OUTPUT);
  digitalWrite(pinoCortinaIN1, LOW);
  digitalWrite(pinoCortinaIN2, LOW);

  motorGaragem.setPeriodHertz(50);
  motorGaragem.attach(pinoGaragem, 500, 2400);
  motorGaragem2.setPeriodHertz(50);
  motorGaragem2.attach(pinoGaragem2, 500, 2400);
  motorJanelaEsq.setPeriodHertz(50);
  motorJanelaEsq.attach(pinoJanelaEsq, 500, 2400);
  motorJanelaDir.setPeriodHertz(50);
  motorJanelaDir.attach(pinoJanelaDir, 500, 2400);

  motorGaragem.write(GARAGEM_FECHADA);
  motorGaragem2.write(GARAGEM_FECHADA);
  motorJanelaEsq.write(JANELA_ESQ_FECHADA);
  motorJanelaDir.write(JANELA_DIR_FECHADA);

  credenciaisBase64 = base64::encode(String(PAGINA_USUARIO) + ":" + PAGINA_SENHA);

  // --- Wi-Fi do local (opcional, escolhido pelo celular) ---
  // Na primeira vez (ou se a rede salva não existir), a maquete cria a rede
  // "Lumina_Config". Conecte o celular nela e escolha o Wi-Fi do local.
  WiFiManager wm;
  wm.setConfigPortalTimeout(180);  // depois de 3 minutos, segue só com a rede própria
  bool noWifiDoLocal = wm.autoConnect("Lumina_Config");
  Serial.println(noWifiDoLocal ? "Wi-Fi do local conectado. IP da maquete: " + WiFi.localIP().toString()
                               : String("Sem Wi-Fi do local: use a rede própria da maquete."));

  // --- Rede própria da maquete (recomendada nas oficinas) ---
  WiFi.mode(WIFI_AP_STA);
  WiFi.softAP(REDE_MAQUETE_NOME, REDE_MAQUETE_SENHA);
  Serial.print("Rede da maquete: ");
  Serial.print(REDE_MAQUETE_NOME);
  Serial.print("  IP: ");
  Serial.println(WiFi.softAPIP());
  server.begin();

  // --- ModBus TCP (porta 502) ---
  mb.server();
  mb.addCoil(COIL_PORTAO, portaoAberto);
  mb.addCoil(COIL_JANELA, janelaAberta);
  mb.addCoil(COIL_CORTINA, cortinaAberta);
  mb.addCoil(COIL_AUTOMATICO, automaticoAtivado);
  mb.onSetCoil(COIL_PORTAO, aoEscreverCoil, QUANTIDADE_COILS);
  mb.addIsts(ENTRADA_EM_MOVIMENTO, false);
  mb.addIsts(ENTRADA_CLARO, false);
  mb.addIreg(REG_LUZ, 0);
  mb.addIreg(REG_VERSAO_MAPA, VERSAO_MAPA);
  Serial.println("Servidor ModBus TCP pronto na porta 502.");
}

void loop() {
  mb.task();
  processarFila();
  controlarCortinaAutomatica();
  atenderPaginaLocal();
}
