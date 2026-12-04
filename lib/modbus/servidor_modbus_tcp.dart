/// Servidor ModBus TCP (o "escravo") que responde no lugar do ESP32,
/// usando uma [MaqueteVirtual]. É o que o simulador e a ponte usam
/// para testar o jogo sem a maquete de verdade.
library;

import 'dart:async';
import 'dart:io';

import 'mapa_maquete.dart';
import 'maquete_virtual.dart';
import 'quadro_modbus.dart';

class ServidorModbusTcp {
  final MaqueteVirtual maquete;
  ServerSocket? _servidor;
  final Set<Socket> _clientes = {};

  ServidorModbusTcp(this.maquete);

  int? get porta => _servidor?.port;
  int get clientesConectados => _clientes.length;

  /// Começa a ouvir. Celulares não podem usar portas abaixo de 1024
  /// (como a 502), por isso o simulador usa outra porta (ex.: 1502).
  Future<void> ligar({int porta = 1502, Object? endereco}) async {
    await desligar();
    final servidor = await ServerSocket.bind(endereco ?? InternetAddress.anyIPv4, porta, shared: true);
    _servidor = servidor;
    maquete.ligar();
    servidor.listen(_atender);
  }

  Future<void> desligar() async {
    for (final cliente in _clientes.toList()) {
      cliente.destroy();
    }
    _clientes.clear();
    await _servidor?.close();
    _servidor = null;
    maquete.desligar();
  }

  void _atender(Socket cliente) {
    _clientes.add(cliente);
    maquete.aoMudar?.call();
    final buffer = <int>[];
    void sair() {
      _clientes.remove(cliente);
      cliente.destroy();
      maquete.aoMudar?.call();
    }

    cliente.listen(
      (bytes) {
        buffer.addAll(bytes);
        try {
          while (true) {
            final lido = QuadroModbus.lerDe(buffer);
            if (lido == null) break;
            final (pedido, tamanho) = lido;
            buffer.removeRange(0, tamanho);
            cliente.add(responder(pedido).paraBytes());
          }
        } on FormatException {
          sair();
        }
      },
      onError: (_) => sair(),
      onDone: sair,
      cancelOnError: true,
    );
  }

  /// Monta a resposta para um pedido (público para poder ser testado).
  QuadroModbus responder(QuadroModbus pedido) {
    QuadroModbus excecao(int codigo) => QuadroModbus(
          transacao: pedido.transacao,
          unidade: pedido.unidade,
          funcao: pedido.funcao | 0x80,
          dados: [codigo],
        );
    QuadroModbus resposta(List<int> dados) => QuadroModbus(
          transacao: pedido.transacao,
          unidade: pedido.unidade,
          funcao: pedido.funcao,
          dados: dados,
        );

    final d = pedido.dados;
    if (d.length < 4) return excecao(ExcecaoModbus.valorIlegal);
    final endereco = lerU16(d, 0);
    final quantidade = lerU16(d, 2);

    List<int> lerBits(List<bool> origem) {
      final bits = empacotarBits(origem.sublist(endereco, endereco + quantidade));
      return [bits.length, ...bits];
    }

    bool dentro(int total) => quantidade >= 1 && endereco + quantidade <= total;

    switch (pedido.funcao) {
      case FuncaoModbus.lerCoils:
        if (!dentro(CoilMaquete.quantidade)) return excecao(ExcecaoModbus.enderecoIlegal);
        return resposta(lerBits(maquete.coils));
      case FuncaoModbus.lerEntradasDiscretas:
        if (!dentro(EntradaMaquete.quantidade)) return excecao(ExcecaoModbus.enderecoIlegal);
        return resposta(lerBits(maquete.entradas));
      case FuncaoModbus.lerRegistradoresEntrada:
        if (!dentro(RegistradorMaquete.quantidade)) return excecao(ExcecaoModbus.enderecoIlegal);
        final valores = maquete.registradores.sublist(endereco, endereco + quantidade);
        return resposta([quantidade * 2, for (final v in valores) ...u16(v)]);
      case FuncaoModbus.escreverCoil:
        final valor = quantidade; // na função 05, o 2º número é o valor
        if (valor != coilLigado && valor != 0) return excecao(ExcecaoModbus.valorIlegal);
        if (endereco >= CoilMaquete.quantidade) return excecao(ExcecaoModbus.enderecoIlegal);
        maquete.escreverCoil(endereco, valor == coilLigado);
        return resposta(d.sublist(0, 4)); // a resposta repete o pedido
      case FuncaoModbus.escreverCoils:
        if (!dentro(CoilMaquete.quantidade)) return excecao(ExcecaoModbus.enderecoIlegal);
        if (d.length < 5 + d[4]) return excecao(ExcecaoModbus.valorIlegal);
        final valores = desempacotarBits(d.sublist(5), quantidade);
        for (var i = 0; i < quantidade; i++) {
          maquete.escreverCoil(endereco + i, valores[i]);
        }
        return resposta(d.sublist(0, 4));
      default:
        return excecao(ExcecaoModbus.funcaoIlegal);
    }
  }
}
