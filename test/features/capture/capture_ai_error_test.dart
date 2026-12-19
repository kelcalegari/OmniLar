import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/features/capture/domain/services/capture_service.dart';

void main() {
  group('CaptureAiError.fromServer', () {
    test('429 por minuto traz a espera sugerida pelo servidor', () {
      final e = CaptureAiError.fromServer(429, {
        'scope': 'minute',
        'retry_after_s': 35,
        'error': 'Muitos pedidos neste minuto.',
      })!;
      expect(e.scope, CaptureAiScope.minute);
      expect(e.retryAfterSeconds, 35);
      expect(e.canRetry, isTrue);
    });

    test('429 por dia não promete espera', () {
      final e = CaptureAiError.fromServer(429, {
        'scope': 'day',
        'retry_after_s': 35,
        'error': 'Cota diária atingida.',
      })!;
      expect(e.scope, CaptureAiScope.day);
      expect(e.retryAfterSeconds, isNull);
      expect(e.canRetry, isFalse);
    });

    test('IA desligada no painel (scope off) não promete espera nem tenta de novo', () {
      final e = CaptureAiError.fromServer(503, {
        'scope': 'off',
        'code': 'ai_disabled',
        'error': 'A IA do Omni Lar está pausada no momento. Você pode preencher o lançamento à mão.',
      })!;
      expect(e.scope, CaptureAiScope.off);
      expect(e.retryAfterSeconds, isNull);
      expect(e.canRetry, isFalse);
      expect(e.message, contains('à mão'));
    });

    test('503 sem escopo vira instabilidade do servidor com espera padrão', () {
      final e = CaptureAiError.fromServer(503, null)!;
      expect(e.scope, CaptureAiScope.server);
      expect(e.retryAfterSeconds, 30);
    });

    test('recusa (4xx) não vale tentar de novo: segue para preencher à mão', () {
      expect(CaptureAiError.fromServer(400, {'error': 'x'}), isNull);
      expect(CaptureAiError.fromServer(413, {'error': 'x'}), isNull);
    });

    test('servidor fora do ar (500, 502, 504) guarda a foto para tentar depois', () {
      for (final status in [500, 502, 504]) {
        final e = CaptureAiError.fromServer(status, {'error': 'x'})!;
        expect(e.scope, CaptureAiScope.server, reason: '$status');
        expect(e.canRetry, isTrue);
      }
    });

    test('sem internet pode tentar de novo quando a conexão voltar', () {
      final e = CaptureAiError.offline();
      expect(e.scope, CaptureAiScope.offline);
      expect(e.canRetry, isTrue);
      expect(e.retryAfterSeconds, 30);
    });
  });
}
