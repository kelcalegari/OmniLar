/// Pix copia-e-cola (BR Code estático) gerado no próprio app.
///
/// Segue o padrão EMV QRCPS-MPM do Manual de Padrões para Iniciação do Pix
/// (Banco Central): sem PSP, sem API de banco e sem taxa. O payload leva a
/// chave Pix de quem recebe e o valor do Super Pix; o app do banco de quem
/// paga lê o QR (ou o texto colado) e já abre a transferência preenchida.
class PixBrCode {
  const PixBrCode._();

  static const _gui = 'br.gov.bcb.pix';
  static const _maxNameLength = 25;
  static const _maxCityLength = 15;
  static const _maxTxidLength = 25;

  /// Monta o payload copia-e-cola.
  ///
  /// [amountCents] em centavos; zero ou nulo gera um Pix sem valor (quem paga
  /// digita). [merchantName] e [merchantCity] são obrigatórios no padrão; o
  /// banco mostra o nome do titular da chave de qualquer forma, então aqui
  /// eles só precisam ser válidos (ASCII, até 25 e 15 caracteres).
  static String build({
    required String pixKey,
    int? amountCents,
    required String merchantName,
    String merchantCity = 'BRASIL',
    String txid = '***',
  }) {
    final key = normalizeKey(pixKey);
    if (key.isEmpty) {
      throw ArgumentError.value(pixKey, 'pixKey', 'Chave Pix vazia');
    }
    if (amountCents != null && amountCents < 0) {
      throw ArgumentError.value(amountCents, 'amountCents', 'Valor negativo');
    }

    final name = _fit(_ascii(merchantName), _maxNameLength, fallback: 'OMNI LAR');
    final city = _fit(_ascii(merchantCity), _maxCityLength, fallback: 'BRASIL');
    final cleanTxid = txid == '***'
        ? txid
        : _fit(txid.replaceAll(RegExp(r'[^A-Za-z0-9]'), ''), _maxTxidLength, fallback: '***');

    final buffer = StringBuffer()
      ..write(_field('00', '01'))
      ..write(_field('26', _field('00', _gui) + _field('01', key)))
      ..write(_field('52', '0000'))
      ..write(_field('53', '986'));
    if (amountCents != null && amountCents > 0) {
      buffer.write(_field('54', formatAmount(amountCents)));
    }
    buffer
      ..write(_field('58', 'BR'))
      ..write(_field('59', name))
      ..write(_field('60', city))
      ..write(_field('62', _field('05', cleanTxid)))
      ..write('6304');

    final withoutCrc = buffer.toString();
    return withoutCrc + crc16(withoutCrc);
  }

  /// Valor com ponto decimal e duas casas, como o campo 54 pede ("1234.50").
  static String formatAmount(int cents) {
    final reais = cents ~/ 100;
    final rest = (cents % 100).toString().padLeft(2, '0');
    return '$reais.$rest';
  }

  /// CRC16-CCITT (polinômio 0x1021, valor inicial 0xFFFF), em 4 dígitos hex
  /// maiúsculos, calculado sobre todo o payload até "6304" inclusive.
  static String crc16(String payload) {
    var crc = 0xFFFF;
    for (final byte in payload.codeUnits) {
      crc ^= (byte & 0xFF) << 8;
      for (var i = 0; i < 8; i++) {
        crc = (crc & 0x8000) != 0 ? ((crc << 1) ^ 0x1021) : (crc << 1);
        crc &= 0xFFFF;
      }
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }

  /// Confere se o CRC no fim de um payload bate com o conteúdo.
  static bool hasValidCrc(String payload) {
    if (payload.length < 8) return false;
    final body = payload.substring(0, payload.length - 4);
    if (!body.endsWith('6304')) return false;
    return crc16(body) == payload.substring(payload.length - 4).toUpperCase();
  }

  /// Põe a chave no formato que o DICT espera.
  ///
  /// A chave é digitada à mão no cadastro, com ou sem máscara. E-mail e chave
  /// aleatória vão em minúsculas; CPF e CNPJ só com dígitos; telefone no
  /// formato +55DDDNÚMERO. Onze dígitos sem máscara são CPF quando o dígito
  /// verificador fecha e celular quando não fecha.
  static String normalizeKey(String raw) {
    final key = raw.trim();
    if (key.isEmpty) return key;

    if (key.contains('@')) return key.toLowerCase();

    final evp = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (evp.hasMatch(key)) return key.toLowerCase();

    // Só formatação em volta de dígitos: CPF, CNPJ ou telefone.
    if (!RegExp(r'^[\d\s().\-/+]+$').hasMatch(key)) return key;
    final digits = key.replaceAll(RegExp(r'\D'), '');

    if (key.startsWith('+')) return '+$digits';
    if (digits.length == 14) return digits; // CNPJ
    if (digits.length == 11) {
      final looksLikePhone = key.contains('(') || RegExp(r'\d\s\d').hasMatch(key);
      final looksLikeCpf = key.contains('.');
      if (looksLikeCpf) return digits;
      if (looksLikePhone) return '+55$digits';
      return _isValidCpf(digits) ? digits : '+55$digits';
    }
    if (digits.length == 10) return '+55$digits'; // fixo com DDD
    if ((digits.length == 12 || digits.length == 13) && digits.startsWith('55')) {
      return '+$digits';
    }
    return key;
  }

  static bool _isValidCpf(String digits) {
    if (digits.length != 11 || RegExp(r'^(\d)\1{10}$').hasMatch(digits)) {
      return false;
    }
    final n = digits.split('').map(int.parse).toList();
    int check(int len) {
      var sum = 0;
      for (var i = 0; i < len; i++) {
        sum += n[i] * (len + 1 - i);
      }
      final r = (sum * 10) % 11;
      return r == 10 ? 0 : r;
    }

    return check(9) == n[9] && check(10) == n[10];
  }

  static String _field(String id, String value) {
    if (value.length > 99) {
      throw ArgumentError.value(value, id, 'Campo maior que 99 caracteres');
    }
    return '$id${value.length.toString().padLeft(2, '0')}$value';
  }

  static String _fit(String value, int max, {required String fallback}) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return fallback;
    return trimmed.length > max ? trimmed.substring(0, max).trim() : trimmed;
  }

  static const _accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a',
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
    'ç': 'c', 'ñ': 'n',
  };

  /// Tira acentos e qualquer caractere fora do ASCII imprimível, para que o
  /// tamanho de cada campo em caracteres seja o mesmo em bytes.
  static String _ascii(String value) {
    final out = StringBuffer();
    for (final rune in value.runes) {
      final ch = String.fromCharCode(rune);
      final lower = ch.toLowerCase();
      final mapped = _accents[lower];
      if (mapped != null) {
        out.write(ch == lower ? mapped : mapped.toUpperCase());
      } else if (rune >= 0x20 && rune <= 0x7E) {
        out.write(ch);
      }
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ');
  }
}
