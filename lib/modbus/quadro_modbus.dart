/// Montagem e leitura das mensagens ModBus TCP (sem rede: só bytes).
///
/// Uma mensagem ModBus TCP tem duas partes:
///
/// ```text
/// | MBAP (7 bytes)                                  | PDU                     |
/// | transação (2) | protocolo (2) | tamanho (2) | unidade (1) | função (1) | dados |
/// ```
///
/// * transação: número que o cliente escolhe; a resposta repete o mesmo número.
/// * protocolo: sempre 0 (ModBus).
/// * tamanho: quantos bytes vêm depois dele (unidade + função + dados).
/// * função: o que se quer fazer (ler coils, escrever um coil...).
///
/// Todos os números de 16 bits são big-endian (byte mais significativo primeiro).
library;

import 'dart:typed_data';

/// Códigos de função usados pelo Lúmina.
abstract final class FuncaoModbus {
  static const int lerCoils = 0x01;
  static const int lerEntradasDiscretas = 0x02;
  static const int lerRegistradoresEntrada = 0x04;
  static const int escreverCoil = 0x05;
  static const int escreverCoils = 0x0F;
}

/// Códigos de exceção definidos pela norma ModBus.
abstract final class ExcecaoModbus {
  static const int funcaoIlegal = 0x01;
  static const int enderecoIlegal = 0x02;
  static const int valorIlegal = 0x03;
  static const int falhaNoDispositivo = 0x04;

  static String descricao(int codigo) => switch (codigo) {
        funcaoIlegal => 'função ilegal',
        enderecoIlegal => 'endereço ilegal',
        valorIlegal => 'valor ilegal',
        falhaNoDispositivo => 'falha no dispositivo',
        _ => 'exceção $codigo',
      };
}

/// Valor que liga um coil na função 05 (0x0000 desliga).
const int coilLigado = 0xFF00;

/// Tamanho do cabeçalho MBAP.
const int tamanhoMbap = 7;

/// Erro devolvido pelo servidor ModBus (resposta de exceção).
class ErroModbus implements Exception {
  final int funcao;
  final int codigo;
  const ErroModbus(this.funcao, this.codigo);

  @override
  String toString() => 'ErroModbus(função $funcao: ${ExcecaoModbus.descricao(codigo)})';
}

/// Uma mensagem ModBus TCP completa (cabeçalho + PDU).
class QuadroModbus {
  final int transacao;
  final int unidade;
  final int funcao;
  final Uint8List dados;

  QuadroModbus({
    required this.transacao,
    required this.unidade,
    required this.funcao,
    required List<int> dados,
  }) : dados = Uint8List.fromList(dados);

  /// true quando é uma resposta de exceção (bit mais alto da função ligado).
  bool get ehExcecao => funcao & 0x80 != 0;

  Uint8List paraBytes() {
    final bytes = BytesBuilder(copy: false)
      ..add(u16(transacao))
      ..add(u16(0)) // protocolo ModBus
      ..add(u16(dados.length + 2)) // unidade + função + dados
      ..addByte(unidade)
      ..addByte(funcao)
      ..add(dados);
    return bytes.toBytes();
  }

  /// Tenta tirar uma mensagem completa do começo de [buffer].
  /// Devolve a mensagem e quantos bytes ela ocupou, ou null se ainda faltam bytes.
  /// Lança [FormatException] se os bytes não forem ModBus TCP.
  static (QuadroModbus, int)? lerDe(List<int> buffer) {
    if (buffer.length < tamanhoMbap + 1) return null;
    final protocolo = lerU16(buffer, 2);
    final tamanho = lerU16(buffer, 4);
    if (protocolo != 0 || tamanho < 2 || tamanho > 254) {
      throw const FormatException('Mensagem que não é ModBus TCP');
    }
    final total = 6 + tamanho;
    if (buffer.length < total) return null;
    final quadro = QuadroModbus(
      transacao: lerU16(buffer, 0),
      unidade: buffer[6],
      funcao: buffer[7],
      dados: buffer.sublist(8, total),
    );
    return (quadro, total);
  }
}

// ---------------------------------------------------------------------
// Pedidos (o que o cliente envia)
// ---------------------------------------------------------------------

/// Pedido de leitura (funções 01, 02, 03, 04): endereço inicial + quantidade.
List<int> dadosLeitura(int endereco, int quantidade) => [...u16(endereco), ...u16(quantidade)];

/// Pedido da função 05: endereço + 0xFF00 (ligar) ou 0x0000 (desligar).
List<int> dadosEscreverCoil(int endereco, bool valor) =>
    [...u16(endereco), ...u16(valor ? coilLigado : 0x0000)];

/// Pedido da função 15: endereço + quantidade + bytes com os bits.
List<int> dadosEscreverCoils(int endereco, List<bool> valores) {
  final bits = empacotarBits(valores);
  return [...u16(endereco), ...u16(valores.length), bits.length, ...bits];
}

// ---------------------------------------------------------------------
// Bits e números
// ---------------------------------------------------------------------

/// Junta bits em bytes, do bit menos significativo para o mais significativo
/// (o primeiro coil fica no bit 0 do primeiro byte), como manda a norma.
List<int> empacotarBits(List<bool> valores) {
  final bytes = List<int>.filled((valores.length + 7) ~/ 8, 0);
  for (var i = 0; i < valores.length; i++) {
    if (valores[i]) bytes[i ~/ 8] |= 1 << (i % 8);
  }
  return bytes;
}

/// Separa [quantidade] bits de [bytes] (inverso de [empacotarBits]).
List<bool> desempacotarBits(List<int> bytes, int quantidade) => [
      for (var i = 0; i < quantidade; i++) (bytes[i ~/ 8] >> (i % 8)) & 1 == 1,
    ];

int lerU16(List<int> bytes, int posicao) => (bytes[posicao] << 8) | bytes[posicao + 1];

/// Número de 16 bits em dois bytes, big-endian.
List<int> u16(int valor) => [(valor >> 8) & 0xFF, valor & 0xFF];
