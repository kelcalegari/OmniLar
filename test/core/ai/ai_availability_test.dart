import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/ai/ai_availability.dart';

void main() {
  group('AiAvailability (public_ai_status, migration 0134)', () {
    test('lê o JSON do banco e ignora recurso desconhecido', () {
      final a = AiAvailability.fromJson({
        'reason': 'budget',
        'disabled_features': ['support_ask', 'xx'],
        'own_key_when_off': false,
      });
      expect(a.reason, AiOffReason.budget);
      expect(a.disabled, {AiUse.supportAsk});
      expect(a.ownKeyWhenOff, isFalse);
      expect(AiAvailability.fromJson(const {}).reason, isNull);
    });

    test('tudo ligado libera todos os usos', () {
      for (final use in AiUse.values) {
        expect(AiAvailability.allOn.isOn(use), isTrue);
      }
    });

    test('IA desligada: chave própria passa só nos usos que aceitam e se o admin deixou', () {
      const off = AiAvailability(reason: AiOffReason.off);
      expect(off.isOn(AiUse.capture), isFalse);
      expect(off.isOn(AiUse.capture, ownKey: true), isTrue);
      expect(off.isOn(AiUse.supportAsk, ownKey: true), isFalse);
      const strict = AiAvailability(reason: AiOffReason.off, ownKeyWhenOff: false);
      expect(strict.isOn(AiUse.capture, ownKey: true), isFalse);
    });

    test('teto atingido: chave própria sempre passa; o suporte para', () {
      const budget = AiAvailability(reason: AiOffReason.budget, ownKeyWhenOff: false);
      expect(budget.isOn(AiUse.import), isFalse);
      expect(budget.isOn(AiUse.import, ownKey: true), isTrue);
      expect(budget.isOn(AiUse.supportAnswer), isFalse);
      expect(budget.pausedMessage, contains('limite'));
    });

    test('recurso desligado afeta só ele', () {
      const a = AiAvailability(disabled: {AiUse.supportAsk});
      expect(a.isOn(AiUse.supportAsk), isFalse);
      expect(a.isOn(AiUse.supportAnswer), isTrue);
      expect(a.pausedMessage, contains('pausada'));
    });

    test('sem servidor (demo ou sem conexão) considera tudo ligado', () async {
      final service = AiAvailabilityService(getClient: () => null, isDemoMode: () => false);
      expect((await service.current()).reason, isNull);
    });
  });
}
