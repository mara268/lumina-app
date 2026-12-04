import '../modbus/maquete_virtual.dart';

/// Navegador: uma página não pode abrir um servidor TCP, então o simulador
/// do app não existe aqui. Use a ponte com a opção "simulador":
///   dart run tool/ponte.dart simulador
class ServidorSimulador {
  ServidorSimulador(MaqueteVirtual maquete);

  static const bool disponivel = false;

  int get clientes => 0;

  Future<void> ligar(int porta) => throw UnsupportedError('Simulador indisponível no navegador');

  Future<void> desligar() async {}

  Future<List<String>> enderecos() async => const [];
}
