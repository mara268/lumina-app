/// Mapa de registradores ModBus da maquete do Lúmina.
///
/// É o "contrato" entre o app (cliente ModBus TCP) e o ESP32 da maquete
/// (servidor ModBus TCP). Os mesmos números aparecem no firmware
/// (maquete/lumina_casa_modbus/lumina_casa_modbus.ino) e no maquete/LEIA-ME.md.
/// Se mudar algo aqui, mude lá também e aumente [versaoMapa].
///
/// Os endereços são os da própria mensagem ModBus (começam em 0).
/// Em programas que usam a numeração "clássica", some 1 e o prefixo do tipo:
/// coil 0 = 00001, entrada discreta 0 = 10001, registrador de entrada 0 = 30001.
library;

/// Porta padrão do ModBus TCP (definida pela norma).
const int portaModbusPadrao = 502;

/// Identificador de unidade (antigo "endereço do escravo"). No ModBus TCP
/// o endereço IP já identifica a maquete; o ESP32 aceita qualquer valor.
const int unidadeModbusPadrao = 1;

/// Versão deste mapa. O ESP32 informa a versão no registrador de entrada
/// [RegistradorMaquete.versaoMapa]; o app confere antes de usar a maquete.
const int versaoMapa = 1;

/// COILS: bits de leitura e escrita (funções 01, 05 e 15).
/// O app escreve o estado desejado; o ESP32 move o atuador.
abstract final class CoilMaquete {
  /// Portão da garagem: 1 = aberto, 0 = fechado.
  static const int portao = 0;

  /// Janela dupla do andar de cima: 1 = aberta, 0 = fechada.
  static const int janela = 1;

  /// Cortina do quarto: 1 = aberta, 0 = fechada.
  static const int cortina = 2;

  /// Cortina automática pelo sensor de luz: 1 = ativada, 0 = desativada.
  static const int automatico = 3;

  static const int quantidade = 4;
}

/// ENTRADAS DISCRETAS: bits só de leitura (função 02).
abstract final class EntradaMaquete {
  /// 1 enquanto algum motor está se movendo ou há comando na fila.
  static const int emMovimento = 0;

  /// 1 quando o sensor de luz (LDR) indica claridade forte.
  static const int claro = 1;

  static const int quantidade = 2;
}

/// REGISTRADORES DE ENTRADA: números de 16 bits só de leitura (função 04).
abstract final class RegistradorMaquete {
  /// Leitura bruta do sensor de luz (LDR), de 0 a 4095.
  static const int luz = 0;

  /// Versão do mapa de registradores (ver [versaoMapa]).
  static const int versaoMapa = 1;

  static const int quantidade = 2;
}

/// Limites do sensor de luz usados pela cortina automática (iguais ao ESP32).
const int ldrLimiteAlto = 4000; // acima disso: abre a cortina
const int ldrLimiteBaixo = 3500; // abaixo disso: fecha a cortina
