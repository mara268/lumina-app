import 'package:flutter/foundation.dart';

import '../config_maquete.dart';
import '../modbus/maquete_virtual.dart';
import 'simulador_servidor_web.dart' if (dart.library.io) 'simulador_servidor_io.dart';

/// Simulador da maquete: este aparelho finge ser o ESP32 e responde ModBus TCP.
///
/// Continua ligado mesmo saindo da tela do simulador, para que o jogo,
/// no mesmo celular, possa se conectar a ele (endereço 127.0.0.1).
class SimuladorService extends ChangeNotifier {
  SimuladorService._() {
    maquete.aoMudar = notifyListeners;
  }
  static final SimuladorService instance = SimuladorService._();

  final MaqueteVirtual maquete = MaqueteVirtual();
  late final ServidorSimulador _servidor = ServidorSimulador(maquete);

  bool ligado = false;
  String? erro;
  List<String> enderecos = const [];

  bool get disponivel => ServidorSimulador.disponivel;
  int get porta => ConfigMaquete.portaSimulador;
  int get clientes => _servidor.clientes;

  Future<void> ligar() async {
    if (ligado) return;
    try {
      await _servidor.ligar(porta);
      enderecos = await _servidor.enderecos();
      ligado = true;
      erro = null;
    } catch (e) {
      erro = 'Não consegui ligar o simulador na porta $porta.';
    }
    notifyListeners();
  }

  Future<void> desligar() async {
    await _servidor.desligar();
    ligado = false;
    notifyListeners();
  }
}
