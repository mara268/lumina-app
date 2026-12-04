import 'modbus/mapa_maquete.dart';

/// Configuração padrão da conexão com a maquete (ModBus TCP pelo Wi-Fi).
///
/// Estes valores já aparecem preenchidos na janela "Conectar maquete",
/// para as participantes não precisarem digitar nada.
///
/// 192.168.4.1 é o endereço do ESP32 na rede própria da maquete
/// (ESP32_Casa_Inteligente), que é o jeito recomendado nas oficinas.
/// Se a maquete estiver no Wi-Fi do local, use o IP que ela mostra no
/// Monitor Serial ou na página de controle.
class ConfigMaquete {
  ConfigMaquete._();

  static const String ip = '192.168.4.1';
  static const int porta = portaModbusPadrao; // 502
  static const int unidade = unidadeModbusPadrao; // 1

  /// Porta do simulador da maquete dentro do app (celulares não podem usar a 502).
  static const int portaSimulador = 1502;
}
