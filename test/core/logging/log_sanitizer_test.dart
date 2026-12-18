import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/logging/log_sanitizer.dart';

void main() {
  group('LogSanitizer', () {
    test('tira tokens, chaves e senhas', () {
      const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcdefghijklmnop';
      final out = LogSanitizer.clean('Authorization: Bearer $jwt apikey=sb_publishable_123456789 password: segredo123');
      expect(out, isNot(contains(jwt)));
      expect(out, isNot(contains('sb_publishable_123456789')));
      expect(out, isNot(contains('segredo123')));
    });

    test('tira e-mail, CPF, cartão, telefone e valores', () {
      final out = LogSanitizer.clean(
        'ana.souza@exemplo.com cpf 123.456.789-09 cartão 4111 1111 1111 1111 tel (11) 98765-4321 '
        'valor R\$ 1.234,56 amount_cents: 5000',
      );
      expect(out, isNot(contains('ana.souza@exemplo.com')));
      expect(out, isNot(contains('123.456.789-09')));
      expect(out, isNot(contains('4111 1111 1111 1111')));
      expect(out, isNot(contains('98765-4321')));
      expect(out, isNot(contains('1.234,56')));
      expect(out, isNot(contains('5000')));
      expect(out, contains('[e-mail]'));
      expect(out, contains(r'R$ [valor]'));
    });

    test('tira parâmetros de endereço e mantém o caminho', () {
      final out = LogSanitizer.clean(
        'GET https://x.supabase.co/rest/v1/house_expenses?select=*&house_id=eq.123 falhou',
      );
      expect(out, contains('https://x.supabase.co/rest/v1/house_expenses?[…]'));
      expect(out, isNot(contains('house_id=eq.123')));
    });

    test('mantém ids, horários e caminhos de tela', () {
      const text = '/suporte/9fd636ad-7751-4298-9594-793cef536974 às 2026-12-18T10:00:00Z';
      expect(LogSanitizer.clean(text), text);
    });

    test('corta mensagens muito longas', () {
      expect(LogSanitizer.clean('a' * 5000).length, LogSanitizer.maxLength + 1);
    });
  });
}
