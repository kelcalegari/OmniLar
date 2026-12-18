import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'log_sanitizer.dart';

enum AppLogLevel {
  info,
  warning,
  error;

  static AppLogLevel fromName(String? name) => values.firstWhere((l) => l.name == name, orElse: () => AppLogLevel.info);
}

/// Um registro técnico: quando, gravidade, de onde e o quê (já limpo).
class AppLogEntry extends Equatable {
  final DateTime time;
  final AppLogLevel level;
  final String category;
  final String message;

  const AppLogEntry({required this.time, required this.level, required this.category, required this.message});

  /// Formato curto que vai ao banco (support_ticket_logs.entries).
  Map<String, dynamic> toJson() => {'t': time.toUtc().toIso8601String(), 'l': level.name, 'c': category, 'm': message};

  factory AppLogEntry.fromJson(Map<String, dynamic> json) => AppLogEntry(
    time: DateTime.tryParse(json['t'] as String? ?? '')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
    level: AppLogLevel.fromName(json['l'] as String?),
    category: json['c'] as String? ?? '',
    message: json['m'] as String? ?? '',
  );

  @override
  List<Object?> get props => [time, level, category, message];
}

/// Onde os registros ficam guardados entre aberturas do app.
abstract class AppLogStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

/// Armazenamento cifrado do aparelho (no navegador, o local cifrado).
class SecureAppLogStore implements AppLogStore {
  const SecureAppLogStore([this._storage = const FlutterSecureStorage()]);

  static const _key = 'omnilar_app_log_v1';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}

/// Registros técnicos recentes do app, para anexar a um chamado de suporte.
///
/// Guarda só os últimos [window] (30 minutos) e no máximo [maxEntries]
/// registros, já limpos pelo [LogSanitizer]. Fica no aparelho (cifrado), para
/// sobreviver a um fechamento do app por causa do erro, e só sai dele quando a
/// pessoa abre um chamado e deixa anexar. Sair da conta apaga tudo.
class AppLog {
  AppLog({
    this.window = const Duration(minutes: 30),
    this.maxEntries = 500,
    this.persistDelay = const Duration(seconds: 3),
  });

  static AppLog instance = AppLog();

  final Duration window;
  final int maxEntries;
  final Duration persistDelay;

  final List<AppLogEntry> _entries = [];
  AppLogStore? _store;
  Timer? _persistTimer;

  /// Liga a gravação no aparelho e recupera o que havia antes de fechar.
  Future<void> attachStore(AppLogStore store) async {
    _store = store;
    try {
      final raw = await store.read();
      if (raw == null || raw.isEmpty) return;
      final restored = [
        for (final item in jsonDecode(raw) as List) AppLogEntry.fromJson(Map<String, dynamic>.from(item as Map)),
      ];
      _entries.insertAll(0, restored);
      _entries.sort((a, b) => a.time.compareTo(b.time));
      _trim();
    } catch (_) {
      // Cópia ilegível: começa do zero
    }
  }

  void info(String category, String message) => add(AppLogLevel.info, category, message);

  void warning(String category, String message) => add(AppLogLevel.warning, category, message);

  void error(String category, Object error, [StackTrace? stackTrace]) {
    final buffer = StringBuffer(error.toString());
    if (stackTrace != null) {
      final frames = stackTrace.toString().split('\n').where((l) => l.trim().isNotEmpty).take(8);
      if (frames.isNotEmpty) buffer.write('\n${frames.join('\n')}');
    }
    add(AppLogLevel.error, category, buffer.toString());
  }

  void add(AppLogLevel level, String category, String message) {
    _entries.add(
      AppLogEntry(time: clock.now(), level: level, category: category, message: LogSanitizer.clean(message)),
    );
    _trim();
    _schedulePersist();
  }

  /// Registros dos últimos [within] (padrão: a janela inteira), do mais antigo
  /// ao mais recente.
  List<AppLogEntry> recent({Duration? within}) {
    _trim();
    final since = clock.now().subtract(within ?? window);
    return List.unmodifiable(_entries.where((e) => e.time.isAfter(since)));
  }

  /// Apaga tudo (ao sair da conta).
  Future<void> clear() async {
    _entries.clear();
    _persistTimer?.cancel();
    try {
      await _store?.delete();
    } catch (_) {}
  }

  void _trim() {
    final since = clock.now().subtract(window);
    _entries.removeWhere((e) => e.time.isBefore(since));
    if (_entries.length > maxEntries) _entries.removeRange(0, _entries.length - maxEntries);
  }

  void _schedulePersist() {
    if (_store == null || (_persistTimer?.isActive ?? false)) return;
    _persistTimer = Timer(persistDelay, flush);
  }

  /// Grava agora (também chamado ao ir para segundo plano).
  Future<void> flush() async {
    _persistTimer?.cancel();
    final store = _store;
    if (store == null) return;
    try {
      await store.write(jsonEncode([for (final e in _entries) e.toJson()]));
    } catch (_) {}
  }
}
