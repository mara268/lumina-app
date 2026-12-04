import 'package:flutter/material.dart';

import '../modbus/mapa_maquete.dart';
import '../services/casa_service.dart';
import '../services/simulador_service.dart';

/// Simulador da maquete: este aparelho finge ser o ESP32.
///
/// Ele liga um servidor ModBus TCP com o mesmo mapa de registradores da
/// maquete, recebe as escritas nos coils, "move" o portão, a janela e a
/// cortina e mostra cada mensagem chegando. Dá para conectar o jogo:
///   * neste mesmo aparelho (botão "Conectar o jogo a este simulador"); ou
///   * em outro celular no mesmo Wi-Fi, usando o IP e a porta mostrados.
class SimuladorMaqueteScreen extends StatefulWidget {
  const SimuladorMaqueteScreen({super.key});

  @override
  State<SimuladorMaqueteScreen> createState() => _SimuladorMaqueteScreenState();
}

class _SimuladorMaqueteScreenState extends State<SimuladorMaqueteScreen> {
  final _simulador = SimuladorService.instance;
  final _casa = CasaService.instance;
  bool _conectandoJogo = false;

  @override
  void initState() {
    super.initState();
    if (_simulador.disponivel) _simulador.ligar();
  }

  Future<void> _conectarJogoAqui() async {
    setState(() => _conectandoJogo = true);
    _casa
      ..ip = '127.0.0.1'
      ..porta = _simulador.porta;
    await _casa.testar();
    if (mounted) setState(() => _conectandoJogo = false);
  }

  Future<void> _desligar() async {
    if (_casa.conectada && _casa.ip == '127.0.0.1') _casa.desconectar();
    await _simulador.desligar();
    if (mounted) Navigator.of(context).pop();
  }

  Widget _dispositivo(String nome, bool aberto, IconData iconeAberto, IconData iconeFechado, int coil) {
    return Expanded(
      child: Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Column(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                child: Icon(
                  aberto ? iconeAberto : iconeFechado,
                  key: ValueKey(aberto),
                  size: 44,
                  color: aberto ? const Color(0xFFE65100) : const Color(0xFF546E7A),
                ),
              ),
              const SizedBox(height: 6),
              Text(nome, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(aberto ? 'Aberta' : 'Fechada', style: TextStyle(color: Colors.grey.shade700)),
              Text('coil $coil = ${aberto ? 1 : 0}',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600, fontFamily: 'monospace')),
            ],
          ),
        ),
      ),
    );
  }

  Widget _conteudo() {
    final s = _simulador;
    final m = s.maquete;
    if (!s.disponivel) {
      return const Text(
        'No navegador, o simulador não pode ficar dentro do jogo. No notebook, rode a ponte '
        'com o simulador ligado:\n\n  dart run tool/ponte.dart simulador\n\n'
        'e abra o jogo pelo endereço que ela mostrar.',
        style: TextStyle(height: 1.4),
      );
    }
    if (s.erro != null) return Text(s.erro!, style: const TextStyle(color: Color(0xFFE53935)));
    if (!s.ligado) return const Center(child: CircularProgressIndicator());

    final jogoAqui = _casa.conectada && _casa.ip == '127.0.0.1';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Este aparelho está fingindo ser a maquete: um servidor ModBus TCP na porta ${s.porta}.\n'
          'Em outro celular no mesmo Wi-Fi, conecte o jogo ao IP '
          '${s.enderecos.isEmpty ? '(sem Wi-Fi)' : s.enderecos.join(' ou ')}, porta ${s.porta}.',
          style: const TextStyle(height: 1.4),
        ),
        const SizedBox(height: 8),
        if (jogoAqui)
          const Text('O jogo deste aparelho está conectado ao simulador. Volte e jogue as fases!',
              style: TextStyle(color: Color(0xFF00897B), fontWeight: FontWeight.w600))
        else
          OutlinedButton.icon(
            onPressed: _conectandoJogo ? null : _conectarJogoAqui,
            icon: const Icon(Icons.link),
            label: const Text('CONECTAR O JOGO DESTE APARELHO AO SIMULADOR'),
          ),
        const SizedBox(height: 4),
        Text('Clientes ModBus conectados: ${s.clientes}${m.emMovimento ? '  ·  motor em movimento...' : ''}',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
        const SizedBox(height: 12),
        Row(
          children: [
            _dispositivo('Portão', m.coils[CoilMaquete.portao], Icons.directions_car, Icons.garage, CoilMaquete.portao),
            _dispositivo('Janela', m.coils[CoilMaquete.janela], Icons.air, Icons.window, CoilMaquete.janela),
            _dispositivo(
                'Cortina', m.coils[CoilMaquete.cortina], Icons.curtains, Icons.curtains_closed, CoilMaquete.cortina),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Cortina automática: ${m.coils[CoilMaquete.automatico] ? 'Ativada' : 'Desativada'}'
          '  (coil ${CoilMaquete.automatico})',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Row(
          children: [
            const Icon(Icons.wb_sunny_outlined, size: 18),
            Expanded(
              child: Slider(
                value: m.luz.toDouble(),
                max: 4095,
                onChanged: (v) => m.mudarLuz(v.round()),
              ),
            ),
            Text('luz ${m.luz}', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ],
        ),
        const Text('Mensagens ModBus recebidas', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Simulador da maquete'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0.5,
        actions: [
          if (_simulador.disponivel)
            TextButton(onPressed: _desligar, child: const Text('DESLIGAR')),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([_simulador, _casa]),
          builder: (context, _) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _conteudo(),
                if (_simulador.ligado)
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E1E),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: ListView(
                        children: [
                          for (final linha in _simulador.maquete.historico)
                            Text(
                              linha,
                              style: const TextStyle(
                                color: Colors.greenAccent,
                                fontFamily: 'monospace',
                                fontSize: 13,
                                height: 1.6,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
