import 'package:flutter/material.dart';

import '../config_maquete.dart';
import '../screens/simulador_maquete_screen.dart';
import '../services/casa_service.dart';
import '../services/simulador_service.dart';

/// Botão da tela inicial que mostra se a maquete está conectada
/// e abre a janela de conexão.
class BotaoMaquete extends StatelessWidget {
  const BotaoMaquete({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CasaService.instance,
      builder: (context, _) {
        final conectada = CasaService.instance.conectada;
        final cor = conectada ? const Color(0xFF7CF5C6) : Colors.white60;
        return TextButton.icon(
          onPressed: () => mostrarConexaoMaquete(context),
          style: TextButton.styleFrom(
            foregroundColor: cor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(100),
              side: BorderSide(color: cor.withAlpha(120)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          ),
          icon: Icon(conectada ? Icons.home_work : Icons.home_work_outlined, size: 18),
          label: Text(
            conectada ? 'Maquete conectada' : 'Conectar maquete',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        );
      },
    );
  }
}

/// Linha discreta (usada no topo das fases) que mostra o que a maquete está fazendo.
class StatusMaquete extends StatelessWidget {
  const StatusMaquete({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CasaService.instance,
      builder: (context, _) {
        final casa = CasaService.instance;
        if (!casa.conectada) return const SizedBox.shrink();
        final acao = casa.enviando;
        final texto = acao != null
            ? 'Maquete: ${acao.descricao}... (${acao.mensagemModbus})'
            : 'Maquete conectada (ModBus TCP)';
        const cor = Color(0xFF00897B);
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              Icon(acao == null ? Icons.home_work : Icons.sync, size: 16, color: cor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  texto,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cor),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Janela para conectar o app à maquete.
Future<void> mostrarConexaoMaquete(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const _DialogoMaquete(),
  );
}

class _DialogoMaquete extends StatefulWidget {
  const _DialogoMaquete();

  @override
  State<_DialogoMaquete> createState() => _DialogoMaqueteState();
}

class _DialogoMaqueteState extends State<_DialogoMaquete> {
  final _casa = CasaService.instance;

  late final _ip = TextEditingController(text: _casa.ip);
  late final _porta = TextEditingController(text: '${_casa.porta}');
  late final _unidade = TextEditingController(text: '${_casa.unidade}');

  bool _testando = false;
  bool _avancado = false;

  @override
  void dispose() {
    for (final c in [_ip, _porta, _unidade]) {
      c.dispose();
    }
    super.dispose();
  }

  void _guardarCampos() {
    _casa
      ..ip = _ip.text.trim()
      ..porta = int.tryParse(_porta.text.trim()) ?? ConfigMaquete.porta
      ..unidade = (int.tryParse(_unidade.text.trim()) ?? ConfigMaquete.unidade).clamp(0, 255);
  }

  Future<void> _conectar() async {
    _guardarCampos();
    setState(() => _testando = true);
    await _casa.testar();
    if (mounted) setState(() => _testando = false);
  }

  void _abrirSimulador() {
    final navegador = Navigator.of(context);
    navegador.pop();
    navegador.push(
      MaterialPageRoute(builder: (context) => const SimuladorMaqueteScreen()),
    );
  }

  Widget _campo(TextEditingController controller, String rotulo, {bool numero = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: numero ? TextInputType.number : TextInputType.url,
        decoration: InputDecoration(
          labelText: rotulo,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }

  List<Widget> _campos() {
    if (!_casa.suportado) {
      return const [
        Text(
          'Neste endereço, a maquete não funciona. Use o app instalado no celular '
          'ou abra o jogo pela ponte do notebook (um endereço que começa com http://).',
          style: TextStyle(height: 1.4),
        ),
      ];
    }
    if (_casa.usaPonte) {
      return const [
        Text(
          'O jogo fala com a maquete pelo protocolo ModBus TCP, por meio da ponte do notebook.\n'
          '1. A ponte precisa estar rodando no notebook.\n'
          '2. O notebook precisa estar no mesmo Wi-Fi da maquete.\n'
          '3. Toque em CONECTAR.',
          style: TextStyle(height: 1.5),
        ),
      ];
    }
    return [
      const Text(
        'O jogo fala com a maquete pelo protocolo ModBus TCP, pelo Wi-Fi.\n'
        '1. Conecte o celular ao Wi-Fi da maquete (ESP32_Casa_Inteligente) '
        'ou ao mesmo Wi-Fi em que ela está.\n'
        '2. Confira o endereço abaixo e toque em CONECTAR.',
        style: TextStyle(height: 1.5),
      ),
      const SizedBox(height: 14),
      _campo(_ip, 'Endereço da maquete (IP)'),
      TextButton.icon(
        onPressed: () => setState(() => _avancado = !_avancado),
        icon: Icon(_avancado ? Icons.expand_less : Icons.expand_more),
        label: const Text('Avançado (ModBus)'),
      ),
      if (_avancado) ...[
        _campo(_porta, 'Porta (padrão 502)', numero: true),
        _campo(_unidade, 'Unidade (Unit ID, padrão 1)', numero: true),
      ],
    ];
  }

  Widget _resultado() {
    if (_casa.conectada) {
      return const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle, color: Color(0xFF43A047)),
          SizedBox(width: 8),
          Expanded(child: Text('Maquete conectada! Ela vai se mexer quando você acertar as fases.')),
        ],
      );
    }
    if (_casa.ultimoErro != null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFE53935)),
          const SizedBox(width: 8),
          Expanded(child: Text(_casa.ultimoErro!)),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _casa,
      builder: (context, _) {
        final simulador = SimuladorService.instance.disponivel;
        return AlertDialog(
          title: const Text('Conectar à maquete'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._campos(),
                const SizedBox(height: 6),
                _resultado(),
                if (simulador && !_casa.conectada) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _abrirSimulador,
                    icon: const Icon(Icons.science_outlined),
                    label: const Text('ABRIR SIMULADOR DA MAQUETE'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sem a maquete? O simulador finge ser o ESP32 (neste ou em outro celular) '
                    'e mostra as mensagens ModBus chegando.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (_casa.conectada)
              TextButton(
                onPressed: _casa.desconectar,
                child: const Text('DESCONECTAR'),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('FECHAR'),
            ),
            if (_casa.suportado && !_casa.conectada)
              ElevatedButton(
                onPressed: _testando ? null : _conectar,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFE65100),
                  foregroundColor: Colors.white,
                ),
                child: _testando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('CONECTAR'),
              ),
          ],
        );
      },
    );
  }
}
