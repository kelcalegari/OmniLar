import 'storage_notice_store_stub.dart'
    if (dart.library.js_interop) 'storage_notice_store_web.dart' as impl;

/// Guarda se a pessoa já viu o aviso de armazenamento no navegador.
abstract class StorageNoticeStore {
  /// Se o aviso deve aparecer (só na versão web e só até a pessoa fechar).
  bool get shouldShow;

  /// Marca o aviso como visto neste navegador.
  void dismiss();

  /// Implementação da plataforma: localStorage na web; nos apps, nunca mostra.
  factory StorageNoticeStore.platform() => impl.createStore();
}

/// Versão em memória, para testes.
class MemoryStorageNoticeStore implements StorageNoticeStore {
  bool _show;

  MemoryStorageNoticeStore({bool show = true}) : _show = show;

  @override
  bool get shouldShow => _show;

  @override
  void dismiss() => _show = false;
}
