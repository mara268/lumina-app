/// Maquete virtual: imita o comportamento do ESP32 para testar sem hardware.
///
/// Guarda os mesmos coils, entradas discretas e registradores do mapa
/// (mapa_maquete.dart), demora um pouco para "mover os motores" e aplica a
/// regra da cortina automática pelo sensor de luz. Não depende de Flutter,
/// então serve tanto para o simulador do app quanto para a ponte do notebook.
library;

import 'dart:async';

import 'mapa_maquete.dart';

class MaqueteVirtual {
  /// Tempo de cada movimento (no ESP32: servos ~1,5 s; cortina 2 s).
  final Duration tempoServo;
  final Duration tempoCortina;

  MaqueteVirtual({
    this.tempoServo = const Duration(milliseconds: 1500),
    this.tempoCortina = const Duration(milliseconds: 2000),
  });

  /// Estado atual de cada coil (portão, janela, cortina, automático).
  final List<bool> coils = List.filled(CoilMaquete.quantidade, false)..[CoilMaquete.automatico] = true;

  /// Leitura simulada do sensor de luz (0 a 4095).
  int luz = 2000;

  /// Registro do que aconteceu, do mais recente para o mais antigo.
  final List<String> historico = [];

  /// Avisado sempre que algo muda (para redesenhar a tela).
  void Function()? aoMudar;

  final List<(int, bool)> _fila = [];
  Timer? _movimento;
  Timer? _sensor;

  bool get emMovimento => _movimento != null || _fila.isNotEmpty;

  List<bool> get entradas => [emMovimento, luz > ldrLimiteAlto];

  List<int> get registradores => [luz, versaoMapa];

  void ligar() {
    _sensor ??= Timer.periodic(const Duration(seconds: 1), (_) => _cortinaAutomatica());
  }

  void desligar() {
    _sensor?.cancel();
    _sensor = null;
    _movimento?.cancel();
    _movimento = null;
    _fila.clear();
  }

  /// Chamado quando o cliente escreve um coil (funções 05 e 15).
  /// Como no ESP32, o comando entra numa fila e o motor se move depois.
  void escreverCoil(int endereco, bool valor) {
    _registrar('coil $endereco ← ${valor ? 1 : 0}  (${_nome(endereco)} ${_acao(endereco, valor)})');
    if (endereco == CoilMaquete.automatico) {
      coils[endereco] = valor; // não tem motor: muda na hora
    } else {
      _fila.add((endereco, valor));
      _proximo();
    }
    aoMudar?.call();
  }

  /// Muda a luz ambiente (controle deslizante do simulador).
  void mudarLuz(int valor) {
    luz = valor.clamp(0, 4095);
    aoMudar?.call();
  }

  void _proximo() {
    if (_movimento != null || _fila.isEmpty) return;
    final (endereco, valor) = _fila.removeAt(0);
    final tempo = endereco == CoilMaquete.cortina ? tempoCortina : tempoServo;
    _movimento = Timer(tempo, () {
      coils[endereco] = valor;
      _movimento = null;
      aoMudar?.call();
      _proximo();
    });
  }

  void _cortinaAutomatica() {
    if (!coils[CoilMaquete.automatico] || emMovimento) return;
    final cortinaAberta = coils[CoilMaquete.cortina];
    if (luz > ldrLimiteAlto && !cortinaAberta) {
      _registrar('sensor de luz: claro ($luz), abrindo a cortina');
      _fila.add((CoilMaquete.cortina, true));
      _proximo();
      aoMudar?.call();
    } else if (luz < ldrLimiteBaixo && cortinaAberta) {
      _registrar('sensor de luz: escuro ($luz), fechando a cortina');
      _fila.add((CoilMaquete.cortina, false));
      _proximo();
      aoMudar?.call();
    }
  }

  void _registrar(String linha) {
    final agora = DateTime.now();
    String dois(int n) => n.toString().padLeft(2, '0');
    historico.insert(0, '${dois(agora.hour)}:${dois(agora.minute)}:${dois(agora.second)}  $linha');
    if (historico.length > 100) historico.removeLast();
  }

  static String _nome(int coil) => switch (coil) {
        CoilMaquete.portao => 'portão',
        CoilMaquete.janela => 'janela',
        CoilMaquete.cortina => 'cortina',
        CoilMaquete.automatico => 'automático',
        _ => '?',
      };

  static String _acao(int coil, bool valor) => coil == CoilMaquete.automatico
      ? (valor ? 'ativar' : 'desativar')
      : (valor ? 'abrir' : 'fechar');
}
