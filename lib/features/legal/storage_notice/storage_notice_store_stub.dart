import 'storage_notice_store.dart';

/// Android, iOS e desktop não usam cookies: o aviso nunca aparece.
StorageNoticeStore createStore() => MemoryStorageNoticeStore(show: false);
