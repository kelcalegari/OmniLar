import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/logging/app_log.dart';

class _MemoryStore implements AppLogStore {
  String? value;
  int writes = 0;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String v) async {
    value = v;
    writes++;
  }

  @override
  Future<void> delete() async => value = null;
}

void main() {
  group('AppLog', () {
    test('guarda só a janela de tempo e o máximo de registros', () {
      var now = DateTime(2026, 12, 18, 10);
      withClock(Clock(() => now), () {
        final log = AppLog(window: const Duration(minutes: 30), maxEntries: 3);
        log.info('a', 'antigo');
        now = now.add(const Duration(minutes: 31));
        log.info('b', '1');
        log.info('b', '2');
        log.warning('b', '3');
        log.error('b', Exception('4'));
        final recent = log.recent();
        expect(recent.map((e) => e.message), ['2', '3', 'Exception: 4']);
        expect(recent.last.level, AppLogLevel.error);
      });
    });

    test('limpa a mensagem antes de guardar', () {
      final log = AppLog();
      log.info('auth', 'login de ana@exemplo.com');
      expect(log.recent().single.message, 'login de [e-mail]');
    });

    test('erro leva as primeiras linhas da pilha', () {
      final log = AppLog();
      log.error('x', StateError('quebrou'), StackTrace.fromString('#0 a\n#1 b\n#2 c'));
      expect(log.recent().single.message, contains('#0 a\n#1 b'));
    });

    test('grava no aparelho com atraso e recupera ao abrir', () async {
      final store = _MemoryStore();
      final log = AppLog(persistDelay: const Duration(milliseconds: 50));
      await log.attachStore(store);
      log.info('tela', '/casa');
      log.info('tela', '/ajustes');
      expect(store.writes, 0);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(store.writes, 1);
      final saved = jsonDecode(store.value!) as List;
      expect(saved.length, 2);

      final reopened = AppLog();
      await reopened.attachStore(store);
      expect(reopened.recent().map((e) => e.message), ['/casa', '/ajustes']);
    });

    test('clear apaga a memória e o aparelho', () async {
      final store = _MemoryStore()..value = '[]';
      final log = AppLog();
      await log.attachStore(store);
      log.info('a', 'b');
      await log.clear();
      expect(log.recent(), isEmpty);
      expect(store.value, isNull);
    });

    test('toJson e fromJson ida e volta', () {
      final e = AppLogEntry(
        time: DateTime.utc(2026, 12, 18, 13),
        level: AppLogLevel.warning,
        category: 'c',
        message: 'm',
      );
      final back = AppLogEntry.fromJson(e.toJson());
      expect(back.level, AppLogLevel.warning);
      expect(back.time.toUtc(), e.time);
      expect(e.toJson()['t'], '2026-12-18T13:00:00.000Z');
    });
  });
}
