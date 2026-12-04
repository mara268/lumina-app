import 'package:flutter_test/flutter_test.dart';
import 'package:lumina_app/modbus/cliente_modbus_tcp.dart';
import 'package:lumina_app/modbus/mapa_maquete.dart';
import 'package:lumina_app/modbus/maquete_virtual.dart';
import 'package:lumina_app/modbus/quadro_modbus.dart';
import 'package:lumina_app/modbus/servidor_modbus_tcp.dart';

void main() {
  group('quadros ModBus TCP', () {
    test('função 05 (abrir a janela) tem os bytes da norma', () {
      final quadro = QuadroModbus(
        transacao: 1,
        unidade: 1,
        funcao: FuncaoModbus.escreverCoil,
        dados: dadosEscreverCoil(CoilMaquete.janela, true),
      );
      expect(quadro.paraBytes(), [0x00, 0x01, 0x00, 0x00, 0x00, 0x06, 0x01, 0x05, 0x00, 0x01, 0xFF, 0x00]);
    });

    test('lê um quadro que chega em pedaços', () {
      final bytes = QuadroModbus(transacao: 7, unidade: 1, funcao: 1, dados: [0, 0, 0, 4]).paraBytes();
      expect(QuadroModbus.lerDe(bytes.sublist(0, 9)), isNull);
      final (quadro, tamanho) = QuadroModbus.lerDe([...bytes, 0xAA])!;
      expect(tamanho, bytes.length);
      expect(quadro.transacao, 7);
      expect(quadro.dados, [0, 0, 0, 4]);
    });

    test('bits empacotados do menos para o mais significativo', () {
      final bits = [true, false, true, true, false, false, false, false, true];
      expect(empacotarBits(bits), [0x0D, 0x01]);
      expect(desempacotarBits([0x0D, 0x01], 9), bits);
    });
  });

  group('cliente e servidor ModBus TCP', () {
    late MaqueteVirtual maquete;
    late ServidorModbusTcp servidor;
    late ClienteModbusTcp cliente;

    setUp(() async {
      maquete = MaqueteVirtual(
        tempoServo: const Duration(milliseconds: 50),
        tempoCortina: const Duration(milliseconds: 50),
      );
      servidor = ServidorModbusTcp(maquete);
      await servidor.ligar(porta: 0);
      cliente = ClienteModbusTcp(host: '127.0.0.1', porta: servidor.porta!, unidade: 1);
      await cliente.conectar();
    });

    tearDown(() async {
      await cliente.fechar();
      await servidor.desligar();
    });

    test('lê o estado inicial e a versão do mapa', () async {
      expect(await cliente.lerCoils(0, CoilMaquete.quantidade), [false, false, false, true]);
      final regs = await cliente.lerRegistradoresEntrada(0, RegistradorMaquete.quantidade);
      expect(regs[RegistradorMaquete.versaoMapa], versaoMapa);
    });

    test('escrever um coil move o atuador e sinaliza movimento', () async {
      await cliente.escreverCoil(CoilMaquete.portao, true);
      final durante = await cliente.lerEntradasDiscretas(0, EntradaMaquete.quantidade);
      expect(durante[EntradaMaquete.emMovimento], isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect((await cliente.lerCoils(0, 4))[CoilMaquete.portao], isTrue);
      expect((await cliente.lerEntradasDiscretas(0, 2))[EntradaMaquete.emMovimento], isFalse);
    });

    test('função 15 escreve vários coils', () async {
      await cliente.escreverCoils(0, [false, true, true, false]);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(await cliente.lerCoils(0, 4), [false, true, true, false]);
    });

    test('endereço fora do mapa devolve exceção 02', () async {
      expect(
        () => cliente.lerCoils(3, 2),
        throwsA(isA<ErroModbus>().having((e) => e.codigo, 'código', ExcecaoModbus.enderecoIlegal)),
      );
    });

    test('pedidos simultâneos recebem as respostas certas', () async {
      final respostas = await Future.wait([
        cliente.lerCoils(0, 4),
        cliente.lerRegistradoresEntrada(0, 2),
        cliente.lerEntradasDiscretas(0, 2),
      ]);
      expect(respostas[0], hasLength(4));
      expect((respostas[1] as List<int>)[1], versaoMapa);
      expect(respostas[2], hasLength(2));
    });
  });
}
