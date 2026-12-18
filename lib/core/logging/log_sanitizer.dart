/// Limpeza dos registros técnicos antes de guardar no aparelho e de enviar
/// num chamado de suporte (LGPD): tira tokens, chaves, e-mails, CPF, cartões,
/// telefones, valores em reais e parâmetros de endereços. Ids (uuid) e
/// horários ficam, porque são o que ajuda a achar o erro.
class LogSanitizer {
  LogSanitizer._();

  /// Tamanho máximo de uma mensagem guardada.
  static const maxLength = 1200;

  static final _rules = <(RegExp, String Function(Match))>[
    // JWT (três partes base64url começando por eyJ)
    (RegExp(r'eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}'), (_) => '[token]'),
    // Bearer, apikey, token=, key=, password=...
    (
      RegExp(
        r'\b(bearer|apikey|api_key|access_token|refresh_token|token|password|senha|secret|key)(\s*[:=]\s*|\s+)("?)[^\s",;&]{6,}',
        caseSensitive: false,
      ),
      (m) => '${m[1]}${m[2]}${m[3]}[oculto]',
    ),
    // Parâmetros de endereço (?a=b&c=d): só o caminho interessa
    (RegExp(r'(https?://[^\s?#]+)\?[^\s#]*'), (m) => '${m[1]}?[…]'),
    // E-mail
    (RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'), (_) => '[e-mail]'),
    // Chave Pix aleatória é um uuid e fica; linha digitável de boleto (47/48 dígitos) sai
    (RegExp(r'\b\d{5}[. ]?\d{5}\s?\d{5}[. ]?\d{6}\s?\d{5}[. ]?\d{6}\s?\d\s?\d{14}\b'), (_) => '[boleto]'),
    (RegExp(r'\b\d{44,48}\b'), (_) => '[código]'),
    // Cartão (13 a 19 dígitos, com ou sem separadores)
    (RegExp(r'\b(?:\d{4}[ -]?){3}\d{1,7}\b'), (_) => '[cartão]'),
    // CPF e CNPJ
    (RegExp(r'\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b'), (_) => '[cpf]'),
    (RegExp(r'\b\d{2}\.?\d{3}\.?\d{3}/?\d{4}-?\d{2}\b'), (_) => '[cnpj]'),
    // Telefone com DDD
    (RegExp(r'\(\d{2}\)\s?9?\d{4}-?\d{4}\b|\b\d{2}\s9?\d{4}-\d{4}\b'), (_) => '[telefone]'),
    // Valores em reais
    (RegExp(r'R\$\s?-?[\d.]+(,\d{1,2})?'), (_) => r'R$ [valor]'),
    // Campos de valor em centavos (amount_cents: 5000, "total": 120.5)
    (
      RegExp(
        r'''\b(\w*(?:cents|amount|valor|total|balance|saldo)\w*)("?\s*[:=]\s*)-?\d+([.,]\d+)?''',
        caseSensitive: false,
      ),
      (m) => '${m[1]}${m[2]}[valor]',
    ),
  ];

  static String clean(String input) {
    var out = input;
    for (final (pattern, replace) in _rules) {
      out = out.replaceAllMapped(pattern, replace);
    }
    if (out.length > maxLength) out = '${out.substring(0, maxLength)}…';
    return out;
  }
}
