import 'package:web/web.dart' as web;

import 'storage_notice_store.dart';

/// Chave no localStorage. Mudou o que o site guarda de forma relevante?
/// Troque o sufixo para mostrar o aviso de novo a todos.
const kStorageNoticeKey = 'omnilar_storage_notice_v1';

StorageNoticeStore createStore() => _WebStorageNoticeStore();

class _WebStorageNoticeStore implements StorageNoticeStore {
  bool? _cached;

  @override
  bool get shouldShow {
    return _cached ??= _read();
  }

  bool _read() {
    try {
      return web.window.localStorage.getItem(kStorageNoticeKey) == null;
    } catch (_) {
      // Navegador bloqueando o armazenamento: mostra o aviso, que pode ser fechado na sessão.
      return true;
    }
  }

  @override
  void dismiss() {
    _cached = false;
    try {
      web.window.localStorage.setItem(kStorageNoticeKey, DateTime.now().toUtc().toIso8601String());
    } catch (_) {}
  }
}
