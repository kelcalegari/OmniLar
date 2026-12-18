import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/di/service_locator.dart';
import 'package:omni_lar/features/auth/presentation/pages/archived_house_page.dart';
import 'package:omni_lar/features/auth/data/datasources/mock_auth_datasource.dart';
import 'package:omni_lar/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:omni_lar/features/auth/presentation/cubit/archived_houses_cubit.dart';
import 'package:omni_lar/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:omni_lar/features/auth/presentation/cubit/auth_state.dart';
import 'package:omni_lar/features/notifications/domain/entities/app_notification.dart';

void main() {
  group('Casa arquivada por quem criou', () {
    late MockAuthDataSource dataSource;
    late AuthRepositoryImpl repository;
    late AuthCubit auth;
    late StreamController<List<AppNotification>> notifications;
    late ArchivedHousesCubit archived;

    setUp(() {
      dataSource = MockAuthDataSource(startAuthenticated: false);
      repository = AuthRepositoryImpl(dataSource);
      auth = AuthCubit(repository);
      notifications = StreamController<List<AppNotification>>.broadcast();
      archived = ArchivedHousesCubit(
        repository,
        auth,
        notifications: notifications.stream,
        listenAppLifecycle: false,
      );
    });

    tearDown(() async {
      await archived.close();
      await notifications.close();
      await auth.close();
      dataSource.dispose();
    });

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

    AppNotification archivedNotification(String id) => AppNotification(
          id: id,
          type: 'house_archived',
          category: NotificationCategory.casa,
          title: 'Casa arquivada',
          body: 'Carlos arquivou a casa "Nossa Casa".',
          deeplink: '/casa-arquivada?id=house_nossa_casa',
          isEssential: true,
          createdAt: DateTime(2026, 12, 18),
        );

    test('morador com outra casa vai para ela e vê o aviso uma vez só', () async {
      await auth.signInWithEmailPassword('marina@omnilar.com', '123456');
      await auth.createHouse(name: 'Casa da Marina');
      await auth.switchHouse('house_nossa_casa');
      await settle();
      expect(auth.state.house?.id, 'house_nossa_casa');
      expect(archived.state.notice, isNull);

      // Carlos arquiva; o aviso do sino chega em tempo real
      dataSource.archiveHouseByCreator('house_nossa_casa');
      notifications.add([archivedNotification('n1')]);
      await settle();

      expect(auth.state.status, AuthStatus.authenticatedWithHouse);
      expect(auth.state.house?.name, 'Casa da Marina');
      expect(auth.state.userHouses.any((h) => h.id == 'house_nossa_casa'), isFalse);
      expect(archived.state.notice?.id, 'house_nossa_casa');
      expect(archived.state.houses.map((h) => h.id), ['house_nossa_casa']);

      await archived.acknowledge();
      expect(archived.state.notice, isNull);

      // Não volta a aparecer depois de uma nova conferência
      await archived.refresh(reloadHouses: true);
      expect(archived.state.notice, isNull);
      expect(archived.state.houses, hasLength(1));
    });

    test('morador sem outra casa fica sem casa, mas vê o aviso antes', () async {
      await auth.signInWithEmailPassword('marina@omnilar.com', '123456');
      await settle();

      dataSource.archiveHouseByCreator('house_nossa_casa');
      await archived.refresh(reloadHouses: true);
      await settle();

      expect(auth.state.status, AuthStatus.authenticatedNoHouse);
      expect(auth.state.house, isNull);
      expect(repository.currentHouse, isNull);
      expect(archived.state.notice?.name, 'Nossa Casa');
    });

    test('quem arquivou não recebe o aviso, mas vê a casa entre as arquivadas', () async {
      await auth.signInWithEmailPassword('carlos@omnilar.com', '123456');
      await auth.createHouse(name: 'Casa de Praia');
      await auth.switchHouse('house_nossa_casa');

      expect(await auth.archiveHouse('house_nossa_casa'), isTrue);
      await settle();

      expect(auth.state.house?.name, 'Casa de Praia');
      expect(archived.state.notice, isNull);
      expect(archived.state.houses.map((h) => h.id), ['house_nossa_casa']);
    });

    test('desarquivar devolve a casa para a lista', () async {
      await auth.signInWithEmailPassword('carlos@omnilar.com', '123456');
      await auth.createHouse(name: 'Casa de Praia');
      await auth.archiveHouse('house_nossa_casa');
      await settle();

      expect(await auth.unarchiveHouse('house_nossa_casa'), isTrue);
      await archived.refresh(reloadHouses: true);

      expect(archived.state.houses, isEmpty);
      expect(auth.state.userHouses.any((h) => h.id == 'house_nossa_casa'), isTrue);
    });
  });

  testWidgets('tela de casa arquivada explica o que houve e leva para a outra casa', (tester) async {
    final dataSource = MockAuthDataSource(startAuthenticated: false);
    final repository = AuthRepositoryImpl(dataSource);
    final auth = AuthCubit(repository);
    final archived = ArchivedHousesCubit(repository, auth, listenAppLifecycle: false);
    sl.registerSingleton<AuthCubit>(auth);
    sl.registerSingleton<ArchivedHousesCubit>(archived);
    addTearDown(() async {
      sl.unregister<ArchivedHousesCubit>();
      sl.unregister<AuthCubit>();
      await archived.close();
      await auth.close();
      dataSource.dispose();
    });

    await tester.runAsync(() async {
      await auth.signInWithEmailPassword('marina@omnilar.com', '123456');
      await auth.createHouse(name: 'Casa da Marina');
      dataSource.archiveHouseByCreator('house_nossa_casa');
      await archived.refresh(reloadHouses: true);
    });

    await tester.pumpWidget(const MaterialApp(home: ArchivedHousePage()));
    await tester.pump();

    expect(find.text('A casa "Nossa Casa" foi arquivada'), findsOneWidget);
    expect(find.textContaining('Nada foi apagado'), findsOneWidget);
    expect(find.textContaining('só essa pessoa pode desarquivá-la'), findsOneWidget);
    expect(find.text('Ir para Casa da Marina'), findsOneWidget);
  });
}
