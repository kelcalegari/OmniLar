import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Texto aproximado de um PDF, extraído no aparelho, sem IA.
///
/// Não é um leitor de PDF completo: descomprime os fluxos de conteúdo
/// (FlateDecode) e junta as strings dos operadores de texto (Tj e TJ). Basta
/// para achar a linha digitável de boletos gerados por banco ou concessionária,
/// que costuma vir como texto comum. PDF escaneado (só imagem) ou com fonte
/// codificada não traz texto legível aqui; nesses casos a IA continua lendo.
class PdfText {
  const PdfText._();

  static final _stream = RegExp(r'stream\r?\n');
  static final _arrayText = RegExp(r'\[((?:\\.|[^\]\\])*)\]\s*TJ');
  static final _plainText = RegExp(r'\(((?:\\.|[^)\\])*)\)\s*(?:Tj|\x27|")');
  static final _literal = RegExp(r'\(((?:\\.|[^)\\])*)\)');

  /// O arquivo começa como PDF (%PDF-)?
  static bool looksLikePdf(Uint8List bytes) =>
      bytes.length > 4 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46;

  /// Texto do PDF, um trecho por linha. Inclui os bytes sem compressão, para
  /// PDFs que guardam o texto direto.
  static String extract(Uint8List bytes) {
    final raw = latin1.decode(bytes, allowInvalid: true);
    final chunks = <String>[];
    for (final content in [raw, ..._inflatedStreams(bytes, raw)]) {
      chunks.addAll(_textOperators(content));
    }
    return chunks.join('\n');
  }

  /// Conteúdo de cada fluxo comprimido que deu para descomprimir.
  static Iterable<String> _inflatedStreams(Uint8List bytes, String raw) sync* {
    for (final match in _stream.allMatches(raw)) {
      final start = match.end;
      final end = raw.indexOf('endstream', start);
      if (end <= start) continue;
      try {
        final inflated = const ZLibDecoder().decodeBytes(bytes.sublist(start, end));
        yield latin1.decode(inflated, allowInvalid: true);
      } catch (_) {
        // Fluxo de imagem, fonte ou outro filtro: não interessa
      }
    }
  }

  static Iterable<String> _textOperators(String content) sync* {
    for (final m in _arrayText.allMatches(content)) {
      // [(2379)-20(3.38128)] TJ: os pedaços são uma palavra só
      yield _literal.allMatches(m.group(1)!).map((p) => _unescape(p.group(1)!)).join();
    }
    for (final m in _plainText.allMatches(content)) {
      yield _unescape(m.group(1)!);
    }
  }

  static String _unescape(String text) => text.replaceAllMapped(
        RegExp(r'\\([nrtbf()\\]|[0-7]{1,3})'),
        (m) {
          final c = m.group(1)!;
          return switch (c) {
            'n' => '\n',
            'r' => '\r',
            't' => '\t',
            'b' || 'f' => ' ',
            '(' || ')' || r'\' => c,
            _ => String.fromCharCode(int.parse(c, radix: 8)),
          };
        },
      );
}
