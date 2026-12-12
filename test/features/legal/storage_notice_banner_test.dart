import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/features/legal/storage_notice/storage_notice_banner.dart';
import 'package:omni_lar/features/legal/storage_notice/storage_notice_store.dart';

void main() {
  Widget host(StorageNoticeStore store, {VoidCallback? onLearnMore}) => MaterialApp(
        home: StorageNoticeBanner(
          store: store,
          onLearnMore: onLearnMore ?? () {},
          child: const Scaffold(body: Text('conteúdo')),
        ),
      );

  testWidgets('mostra o aviso enquanto não foi fechado', (tester) async {
    await tester.pumpWidget(host(MemoryStorageNoticeStore()));
    expect(find.byKey(const Key('storage_notice_banner')), findsOneWidget);
    expect(find.textContaining('Não usamos cookies de publicidade'), findsOneWidget);
    expect(find.text('conteúdo'), findsOneWidget);
  });

  testWidgets('"Entendi" fecha o aviso e grava que foi visto', (tester) async {
    final store = MemoryStorageNoticeStore();
    await tester.pumpWidget(host(store));
    await tester.tap(find.byKey(const Key('storage_notice_ok')));
    await tester.pump();
    expect(find.byKey(const Key('storage_notice_banner')), findsNothing);
    expect(store.shouldShow, isFalse);
  });

  testWidgets('não aparece se já foi visto (ou fora da web)', (tester) async {
    await tester.pumpWidget(host(MemoryStorageNoticeStore(show: false)));
    expect(find.byKey(const Key('storage_notice_banner')), findsNothing);
    expect(find.text('conteúdo'), findsOneWidget);
  });

  testWidgets('o link abre a Política de privacidade sem fechar o aviso', (tester) async {
    var opened = 0;
    final store = MemoryStorageNoticeStore();
    await tester.pumpWidget(host(store, onLearnMore: () => opened++));
    await tester.tap(find.byKey(const Key('storage_notice_learn_more')));
    await tester.pump();
    expect(opened, 1);
    expect(store.shouldShow, isTrue);
  });

  test('fora da web a plataforma nunca mostra o aviso', () {
    expect(StorageNoticeStore.platform().shouldShow, isFalse);
  });
}
