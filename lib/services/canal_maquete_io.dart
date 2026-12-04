import '../modbus/cliente_modbus_tcp.dart';
import '../modbus/mapa_maquete.dart';
import 'canal_maquete.dart';

/// App instalado (Android ou iPhone): ModBus TCP direto com o ESP32,
/// pelo Wi-Fi. O celular precisa estar na mesma rede da maquete.
class CanalModbusDireto extends CanalMaquete {
  final ClienteModbusTcp _cliente;

  CanalModbusDireto({required String ip, required int porta, required int unidade})
      : _cliente = ClienteModbusTcp(host: ip, porta: porta, unidade: unidade);

  @override
  Future<void> conectar() async {
    _cliente.aoCair = () => aoCair?.call();
    await _cliente.conectar();
  }

  @override
  Future<EstadoMaquete> lerEstado() async => EstadoMaquete(
        coils: await _cliente.lerCoils(0, CoilMaquete.quantidade),
        entradas: await _cliente.lerEntradasDiscretas(0, EntradaMaquete.quantidade),
        registradores: await _cliente.lerRegistradoresEntrada(0, RegistradorMaquete.quantidade),
      );

  @override
  Future<void> escreverCoil(int endereco, bool valor) => _cliente.escreverCoil(endereco, valor);

  @override
  Future<void> fechar() => _cliente.fechar();
}

CanalMaquete criarCanal({required String ip, required int porta, required int unidade}) =>
    CanalModbusDireto(ip: ip, porta: porta, unidade: unidade);

/// No app instalado, a conexão direta sempre é possível.
bool get canalDisponivel => true;

/// No app instalado, o celular fala direto com o IP da maquete.
bool get usaPonte => false;
