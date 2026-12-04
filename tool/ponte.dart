// Ponte do Lúmina: deixa o jogo funcionar com a maquete em QUALQUER celular,
// inclusive iPhone, pelo navegador.
//
// Uma página da web não pode abrir conexões TCP, então não fala ModBus TCP
// sozinha. A ponte, rodando no notebook, faz a tradução:
//   1. entrega o jogo (a pasta build/web) para os celulares da rede;
//   2. recebe os pedidos do jogo (/maquete/...) e os repassa ao ESP32
//      como mensagens ModBus TCP (porta 502). É um "gateway" HTTP → ModBus.
//
// Como usar (num terminal, dentro da pasta do projeto):
//   flutter build web --release
//   dart run tool/ponte.dart
//
// Opções: dart run tool/ponte.dart <ip_da_maquete | simulador> <porta_http>
//   (padrão: 192.168.4.1 e 8080)
//   "simulador" liga uma maquete virtual dentro da própria ponte,
//   para testar no navegador sem o hardware.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:lumina_app/modbus/cliente_modbus_tcp.dart';
import 'package:lumina_app/modbus/mapa_maquete.dart';
import 'package:lumina_app/modbus/maquete_virtual.dart';
import 'package:lumina_app/modbus/servidor_modbus_tcp.dart';

const Map<String, String> _tipos = {
  'html': 'text/html; charset=utf-8',
  'js': 'application/javascript',
  'mjs': 'application/javascript',
  'json': 'application/json',
  'wasm': 'application/wasm',
  'css': 'text/css',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'svg': 'image/svg+xml',
  'ico': 'image/x-icon',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff2': 'font/woff2',
  'txt': 'text/plain; charset=utf-8',
  'twee': 'text/plain; charset=utf-8',
};

Future<void> main(List<String> args) async {
  final simulador = args.isNotEmpty && args[0] == 'simulador';
  var ipMaquete = args.isNotEmpty ? args[0] : '192.168.4.1';
  var portaMaquete = portaModbusPadrao;
  final porta = args.length > 1 ? int.parse(args[1]) : 8080;

  final pasta = Directory('build/web');
  if (!pasta.existsSync()) {
    stderr.writeln('Não encontrei a pasta build/web.');
    stderr.writeln('Rode antes, neste mesmo terminal:  flutter build web --release');
    exit(1);
  }

  if (simulador) {
    // maquete virtual só para a ponte, numa porta livre do próprio notebook
    final virtual = MaqueteVirtual();
    final servidorModbus = ServidorModbusTcp(virtual);
    await servidorModbus.ligar(porta: 0, endereco: InternetAddress.loopbackIPv4);
    var mostrados = 0;
    virtual.aoMudar = () {
      // mostra só as linhas novas do histórico
      final novas = virtual.historico.length - mostrados;
      for (final linha in virtual.historico.take(novas).toList().reversed) {
        print('simulador: $linha');
      }
      mostrados = virtual.historico.length;
    };
    ipMaquete = '127.0.0.1';
    portaMaquete = servidorModbus.porta!;
  }

  final ponte = _PonteModbus(ipMaquete, portaMaquete);
  final servidor = await HttpServer.bind(InternetAddress.anyIPv4, porta);
  print('');
  print(simulador
      ? 'Ponte do Lúmina ligada com a MAQUETE SIMULADA.'
      : 'Ponte do Lúmina ligada! Maquete (ModBus TCP) em $ipMaquete:$portaMaquete');
  print('No celular (no mesmo Wi-Fi do notebook), abra no navegador:');
  for (final interface in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
    for (final endereco in interface.addresses) {
      print('   http://${endereco.address}:$porta   (${interface.name})');
    }
  }
  print('Para desligar a ponte, aperte Ctrl+C.');
  print('');

  await for (final pedido in servidor) {
    unawaited(_atender(pedido, pasta, ponte));
  }
}

Future<void> _atender(HttpRequest pedido, Directory pasta, _PonteModbus ponte) async {
  final resposta = pedido.response;
  try {
    final caminho = pedido.uri.path;
    if (caminho.startsWith('/maquete/')) {
      resposta.headers.set('Cache-Control', 'no-store');
      await ponte.atender(pedido.method, caminho.substring('/maquete/'.length).split('/'), resposta);
      await resposta.close();
      return;
    }

    // arquivos do jogo
    var relativo = Uri.decodeComponent(caminho);
    if (relativo == '/' || relativo.isEmpty) relativo = '/index.html';
    if (relativo.contains('..')) {
      resposta.statusCode = 403;
      await resposta.close();
      return;
    }
    var arquivo = File('${pasta.path}$relativo');
    if (!arquivo.existsSync()) arquivo = File('${pasta.path}/index.html');
    final extensao = arquivo.path.split('.').last.toLowerCase();
    resposta.headers.set('Content-Type', _tipos[extensao] ?? 'application/octet-stream');
    await resposta.addStream(arquivo.openRead());
    await resposta.close();
  } catch (erro) {
    print('erro: $erro');
    try {
      resposta.statusCode = 502;
      await resposta.close();
    } catch (_) {}
  }
}

/// Traduz os pedidos HTTP do jogo em mensagens ModBus TCP para o ESP32.
///   GET  `/maquete/estado`                -> lê coils, entradas e registradores
///   POST `/maquete/coil/<endereço>/<0|1>` -> função 05 (escrever um coil)
/// Responde 502 quando a maquete não responde.
class _PonteModbus {
  final ClienteModbusTcp _cliente;
  _PonteModbus(String ip, int porta)
      : _cliente = ClienteModbusTcp(host: ip, porta: porta, unidade: unidadeModbusPadrao);

  Future<void> atender(String metodo, List<String> partes, HttpResponse resposta) async {
    try {
      if (!_cliente.conectado) await _cliente.conectar();
      if (metodo == 'GET' && partes.length == 1 && partes[0] == 'estado') {
        final dados = {
          'coils': [for (final c in await _cliente.lerCoils(0, CoilMaquete.quantidade)) c ? 1 : 0],
          'entradas': [
            for (final e in await _cliente.lerEntradasDiscretas(0, EntradaMaquete.quantidade)) e ? 1 : 0
          ],
          'registradores': await _cliente.lerRegistradoresEntrada(0, RegistradorMaquete.quantidade),
        };
        resposta.headers.contentType = ContentType.json;
        resposta.write(jsonEncode(dados));
      } else if (metodo == 'POST' && partes.length == 3 && partes[0] == 'coil') {
        final endereco = int.parse(partes[1]);
        final valor = partes[2] == '1';
        await _cliente.escreverCoil(endereco, valor);
        print('ModBus: coil $endereco <- ${valor ? 1 : 0}');
      } else {
        resposta.statusCode = 404;
      }
    } on FormatException {
      resposta.statusCode = 400;
    } catch (erro) {
      print('maquete não respondeu: $erro');
      await _cliente.fechar();
      resposta.statusCode = 502;
    }
  }
}
