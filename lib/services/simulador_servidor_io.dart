import 'dart:io';

import '../modbus/maquete_virtual.dart';
import '../modbus/servidor_modbus_tcp.dart';

/// App instalado: o simulador abre um servidor ModBus TCP de verdade.
class ServidorSimulador {
  final ServidorModbusTcp _servidor;
  ServidorSimulador(MaqueteVirtual maquete) : _servidor = ServidorModbusTcp(maquete);

  static const bool disponivel = true;

  int get clientes => _servidor.clientesConectados;

  Future<void> ligar(int porta) => _servidor.ligar(porta: porta);

  Future<void> desligar() => _servidor.desligar();

  /// Endereços IPv4 deste aparelho (para conectar o jogo de outro celular).
  Future<List<String>> enderecos() async => [
        for (final interface in await NetworkInterface.list(type: InternetAddressType.IPv4))
          for (final endereco in interface.addresses)
            if (!endereco.isLoopback) endereco.address,
      ];
}
