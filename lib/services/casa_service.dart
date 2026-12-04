import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config_maquete.dart';
import '../modbus/mapa_maquete.dart';
import '../modbus/quadro_modbus.dart';
import 'canal_maquete.dart';
// No app instalado: ModBus TCP direto. No navegador: pela ponte do notebook.
import 'canal_maquete_web.dart' if (dart.library.io) 'canal_maquete_io.dart' as plataforma;

/// Ações que a maquete (ESP32) entende: cada uma escreve um valor num coil
/// do mapa ModBus (ver modbus/mapa_maquete.dart).
enum AcaoCasa {
  abrirPortao(CoilMaquete.portao, true, 'abrindo o portão da garagem'),
  fecharPortao(CoilMaquete.portao, false, 'fechando o portão da garagem'),
  abrirJanela(CoilMaquete.janela, true, 'abrindo a janela'),
  fecharJanela(CoilMaquete.janela, false, 'fechando a janela'),
  abrirCortina(CoilMaquete.cortina, true, 'abrindo a cortina'),
  fecharCortina(CoilMaquete.cortina, false, 'fechando a cortina'),
  ativarAutomatico(CoilMaquete.automatico, true, 'ligando a cortina automática'),
  desativarAutomatico(CoilMaquete.automatico, false, 'desligando a cortina automática');

  /// Endereço do coil na maquete.
  final int coil;

  /// Valor escrito no coil (true = 1, false = 0).
  final bool valor;

  final String descricao;
  const AcaoCasa(this.coil, this.valor, this.descricao);

  /// A mensagem ModBus, em texto, para mostrar na tela: "coil 1 ← 1".
  String get mensagemModbus => 'coil $coil ← ${valor ? 1 : 0}';
}

/// Conversa com a maquete por ModBus TCP. Sem conexão, o jogo funciona
/// normalmente (modo simulado).
class CasaService extends ChangeNotifier {
  CasaService._();
  static final CasaService instance = CasaService._();

  String ip = ConfigMaquete.ip;
  int porta = ConfigMaquete.porta;
  int unidade = ConfigMaquete.unidade;

  bool conectada = false;
  String? ultimoErro;

  /// Última leitura da memória da maquete (null antes de conectar).
  EstadoMaquete? estado;

  /// Ação que está sendo enviada agora (para mostrar na tela).
  AcaoCasa? enviando;

  CanalMaquete? _canal;
  Timer? _leituraPeriodica;
  bool _lendo = false;

  /// No navegador, só funciona se o jogo foi aberto pela ponte do notebook (http://).
  bool get suportado => plataforma.canalDisponivel;

  /// true no navegador: os pedidos passam pela ponte do notebook.
  bool get usaPonte => plataforma.usaPonte;

  // ===================================================================
  // CONEXÃO
  // ===================================================================

  Future<bool> testar() async {
    await _encerrar();
    if (!suportado) {
      conectada = false;
      ultimoErro = 'Neste endereço, a maquete não funciona. Instale o app '
          'ou abra o jogo pela ponte do notebook (endereço http://).';
      notifyListeners();
      return false;
    }

    final canal = plataforma.criarCanal(ip: ip.trim(), porta: porta, unidade: unidade);
    try {
      await canal.conectar();
      final lido = await canal.lerEstado();
      if (lido.versao != versaoMapa) {
        await canal.fechar();
        conectada = false;
        ultimoErro = 'A maquete respondeu, mas usa outra versão do mapa ModBus '
            '(maquete: ${lido.versao}, app: $versaoMapa). Grave o código mais novo no ESP32.';
        notifyListeners();
        return false;
      }
      canal.aoCair = _aoCair;
      _canal = canal;
      estado = lido;
      conectada = true;
      ultimoErro = null;
      _leituraPeriodica = Timer.periodic(const Duration(seconds: 2), (_) => _atualizar());
    } catch (erro) {
      await canal.fechar();
      conectada = false;
      ultimoErro = _explicar(erro);
    }
    notifyListeners();
    return conectada;
  }

  void desconectar() {
    _encerrar();
    conectada = false;
    ultimoErro = null;
    notifyListeners();
  }

  String _explicar(Object erro) {
    if (erro is ErroModbus) {
      return 'A maquete recusou o pedido (${ExcecaoModbus.descricao(erro.codigo)}). '
          'O código gravado no ESP32 é o do Lúmina?';
    }
    if (erro is PonteSemMaquete) {
      return 'A ponte está ligada, mas não encontrou a maquete. O notebook está no Wi-Fi da maquete?';
    }
    if (usaPonte) return 'Não encontrei a ponte. Ela está rodando no notebook?';
    return 'Não encontrei a maquete em $ip:$porta. O celular está no mesmo Wi-Fi da maquete? '
        '(Se o celular avisar que a rede "não tem internet", escolha continuar conectado nela.)';
  }

  Future<void> _atualizar() async {
    final canal = _canal;
    if (canal == null || _lendo || enviando != null) return;
    _lendo = true;
    try {
      estado = await canal.lerEstado();
      notifyListeners();
    } catch (_) {
      _aoCair();
    } finally {
      _lendo = false;
    }
  }

  void _aoCair() {
    if (_canal == null) return; // desconexão pedida pela própria jogadora
    _encerrar();
    conectada = false;
    enviando = null;
    ultimoErro = 'A conexão com a maquete caiu.';
    notifyListeners();
  }

  Future<void> _encerrar() async {
    _leituraPeriodica?.cancel();
    _leituraPeriodica = null;
    final canal = _canal;
    _canal = null;
    estado = null;
    await canal?.fechar();
  }

  // ===================================================================
  // COMANDOS
  // ===================================================================

  /// Envia as ações em ordem e espera cada motor terminar de se mexer.
  /// Se não estiver conectada, não faz nada: o jogo segue no modo simulado.
  Future<void> enviar(List<AcaoCasa> acoes) async {
    if (!conectada) return;
    for (final acao in acoes) {
      final canal = _canal;
      if (canal == null) return;
      enviando = acao;
      notifyListeners();
      try {
        await canal.escreverCoil(acao.coil, acao.valor);
        await _esperarMovimento(canal);
      } catch (_) {
        enviando = null;
        _aoCair();
        return;
      }
    }
    enviando = null;
    notifyListeners();
  }

  /// Lê a entrada "em movimento" até o ESP32 terminar (no máximo 10 s).
  Future<void> _esperarMovimento(CanalMaquete canal) async {
    final limite = DateTime.now().add(const Duration(seconds: 10));
    while (DateTime.now().isBefore(limite)) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final lido = await canal.lerEstado();
      estado = lido;
      if (!lido.emMovimento) return;
    }
  }
}
