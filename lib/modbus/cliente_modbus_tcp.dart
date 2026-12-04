/// Cliente ModBus TCP (o "mestre"): é o lado que pergunta e manda.
///
/// No Lúmina, o cliente é o app (ou a ponte do notebook) e o servidor é o
/// ESP32 da maquete. Usa só `dart:io`, então funciona no Android, no iPhone e
/// no computador, mas não no navegador (lá, os comandos passam pela ponte).
library;

import 'dart:async';
import 'dart:io';

import 'quadro_modbus.dart';

class ClienteModbusTcp {
  final String host;
  final int porta;
  final int unidade;
  final Duration limite;

  Socket? _socket;
  StreamSubscription<List<int>>? _escuta;
  final List<int> _buffer = [];
  final Map<int, Completer<QuadroModbus>> _pendentes = {};
  int _transacao = 0;

  /// Os pedidos vão um de cada vez: o ESP32 atende melhor assim.
  Future<void> _fila = Future.value();

  /// Chamado quando a conexão cai sem ter sido fechada por [fechar].
  void Function()? aoCair;

  ClienteModbusTcp({
    required this.host,
    required this.porta,
    required this.unidade,
    this.limite = const Duration(seconds: 5),
  });

  bool get conectado => _socket != null;

  Future<void> conectar({Duration tempoMaximo = const Duration(seconds: 5)}) async {
    await fechar();
    final socket = await Socket.connect(host, porta, timeout: tempoMaximo);
    socket.setOption(SocketOption.tcpNoDelay, true);
    _socket = socket;
    _escuta = socket.listen(
      _aoReceber,
      onError: (_) => _encerrar(caiu: true),
      onDone: () => _encerrar(caiu: true),
      cancelOnError: true,
    );
  }

  Future<void> fechar() async => _encerrar(caiu: false);

  // -------------------------------------------------------------------
  // Funções ModBus
  // -------------------------------------------------------------------

  /// Função 01: lê [quantidade] coils a partir de [endereco].
  Future<List<bool>> lerCoils(int endereco, int quantidade) async {
    final r = await _pedir(FuncaoModbus.lerCoils, dadosLeitura(endereco, quantidade));
    return desempacotarBits(r.dados.sublist(1), quantidade);
  }

  /// Função 02: lê [quantidade] entradas discretas a partir de [endereco].
  Future<List<bool>> lerEntradasDiscretas(int endereco, int quantidade) async {
    final r = await _pedir(FuncaoModbus.lerEntradasDiscretas, dadosLeitura(endereco, quantidade));
    return desempacotarBits(r.dados.sublist(1), quantidade);
  }

  /// Função 04: lê [quantidade] registradores de entrada a partir de [endereco].
  Future<List<int>> lerRegistradoresEntrada(int endereco, int quantidade) async {
    final r = await _pedir(FuncaoModbus.lerRegistradoresEntrada, dadosLeitura(endereco, quantidade));
    return [for (var i = 0; i < quantidade; i++) lerU16(r.dados, 1 + 2 * i)];
  }

  /// Função 05: liga ou desliga um coil.
  Future<void> escreverCoil(int endereco, bool valor) async {
    await _pedir(FuncaoModbus.escreverCoil, dadosEscreverCoil(endereco, valor));
  }

  /// Função 15: escreve vários coils seguidos.
  Future<void> escreverCoils(int endereco, List<bool> valores) async {
    await _pedir(FuncaoModbus.escreverCoils, dadosEscreverCoils(endereco, valores));
  }

  // -------------------------------------------------------------------
  // Envio e recebimento
  // -------------------------------------------------------------------

  Future<QuadroModbus> _pedir(int funcao, List<int> dados) {
    final resultado = _fila.then((_) => _enviarAgora(funcao, dados));
    _fila = resultado.then((_) {}, onError: (_) {});
    return resultado;
  }

  Future<QuadroModbus> _enviarAgora(int funcao, List<int> dados) async {
    final socket = _socket;
    if (socket == null) throw const SocketException('Sem conexão com a maquete');
    _transacao = (_transacao + 1) & 0xFFFF;
    final transacao = _transacao;
    final espera = Completer<QuadroModbus>();
    _pendentes[transacao] = espera;
    socket.add(QuadroModbus(transacao: transacao, unidade: unidade, funcao: funcao, dados: dados).paraBytes());
    try {
      final resposta = await espera.future.timeout(limite);
      if (resposta.ehExcecao) {
        throw ErroModbus(funcao, resposta.dados.isEmpty ? 0 : resposta.dados[0]);
      }
      if (resposta.funcao != funcao) throw const FormatException('Resposta de outra função');
      return resposta;
    } finally {
      _pendentes.remove(transacao);
    }
  }

  void _aoReceber(List<int> bytes) {
    _buffer.addAll(bytes);
    try {
      while (true) {
        final lido = QuadroModbus.lerDe(_buffer);
        if (lido == null) return;
        final (quadro, tamanho) = lido;
        _buffer.removeRange(0, tamanho);
        _pendentes[quadro.transacao]?.complete(quadro);
      }
    } on FormatException {
      _encerrar(caiu: true);
    }
  }

  Future<void> _encerrar({required bool caiu}) async {
    final socket = _socket;
    if (socket == null) return;
    _socket = null;
    _buffer.clear();
    for (final espera in _pendentes.values) {
      if (!espera.isCompleted) {
        espera.completeError(const SocketException('A conexão com a maquete caiu'));
      }
    }
    _pendentes.clear();
    await _escuta?.cancel();
    _escuta = null;
    socket.destroy();
    if (caiu) aoCair?.call();
  }
}
