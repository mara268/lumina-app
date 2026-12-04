import 'dart:convert';

import 'package:http/http.dart' as http;

import 'canal_maquete.dart';

/// Navegador (inclusive o Safari do iPhone): a página não pode abrir uma
/// conexão TCP com o ESP32, então fala com a "ponte" (tool/ponte.dart), que
/// roda no notebook, entrega o jogo e traduz os pedidos para ModBus TCP.
///
/// Pedidos para a ponte (no mesmo endereço do jogo):
///   GET  `/maquete/estado`              -> coils, entradas e registradores (JSON)
///   POST `/maquete/coil/<endereço>/<0|1>` -> escreve um coil (função 05)
class CanalPonte extends CanalMaquete {
  static const _limite = Duration(seconds: 8);

  @override
  Future<void> conectar() async {
    await lerEstado();
  }

  @override
  Future<EstadoMaquete> lerEstado() async {
    final resposta = await http.get(Uri.base.resolve('/maquete/estado')).timeout(_limite);
    _conferir(resposta);
    return EstadoMaquete.deJson(jsonDecode(resposta.body) as Map<String, dynamic>);
  }

  @override
  Future<void> escreverCoil(int endereco, bool valor) async {
    final resposta =
        await http.post(Uri.base.resolve('/maquete/coil/$endereco/${valor ? 1 : 0}')).timeout(_limite);
    _conferir(resposta);
  }

  @override
  Future<void> fechar() async {}

  void _conferir(http.Response resposta) {
    if (resposta.statusCode == 502) throw const PonteSemMaquete();
    if (resposta.statusCode != 200) throw Exception('Ponte respondeu ${resposta.statusCode}');
  }
}

CanalMaquete criarCanal({required String ip, required int porta, required int unidade}) => CanalPonte();

/// Só funciona quando o jogo foi aberto pela ponte (endereço http://, não https://).
/// No GitHub Pages (https) o jogo fica no modo simulado.
bool get canalDisponivel => Uri.base.scheme == 'http';

/// No navegador, os pedidos passam pela ponte do notebook.
bool get usaPonte => true;
