import '../modbus/mapa_maquete.dart';

/// Fotografia da memória ModBus da maquete num instante.
class EstadoMaquete {
  final List<bool> coils;
  final List<bool> entradas;
  final List<int> registradores;

  const EstadoMaquete({required this.coils, required this.entradas, required this.registradores});

  bool get portaoAberto => coils[CoilMaquete.portao];
  bool get janelaAberta => coils[CoilMaquete.janela];
  bool get cortinaAberta => coils[CoilMaquete.cortina];
  bool get automaticoAtivado => coils[CoilMaquete.automatico];
  bool get emMovimento => entradas[EntradaMaquete.emMovimento];
  int get luz => registradores[RegistradorMaquete.luz];
  int get versao => registradores[RegistradorMaquete.versaoMapa];

  Map<String, Object> paraJson() => {
        'coils': [for (final c in coils) c ? 1 : 0],
        'entradas': [for (final e in entradas) e ? 1 : 0],
        'registradores': registradores,
      };

  factory EstadoMaquete.deJson(Map<String, dynamic> json) => EstadoMaquete(
        coils: [for (final c in json['coils'] as List) c == 1],
        entradas: [for (final e in json['entradas'] as List) e == 1],
        registradores: [for (final r in json['registradores'] as List) r as int],
      );
}

/// Caminho entre o app e a maquete.
///
/// * App instalado (Android/iPhone): ModBus TCP direto com o ESP32.
/// * Navegador: o navegador não abre conexões TCP, então os pedidos vão para
///   a ponte do notebook (tool/ponte.dart), que fala ModBus TCP com o ESP32.
abstract class CanalMaquete {
  Future<void> conectar();
  Future<EstadoMaquete> lerEstado();
  Future<void> escreverCoil(int endereco, bool valor);
  Future<void> fechar();

  /// Avisado quando a conexão cai sozinha.
  void Function()? aoCair;
}

/// A ponte do notebook respondeu, mas não conseguiu falar com o ESP32.
class PonteSemMaquete implements Exception {
  const PonteSemMaquete();
}
