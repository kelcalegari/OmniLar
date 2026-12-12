import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/widgets/demo_mode_banner.dart';
import 'package:omni_lar/features/auth/data/datasources/mock_auth_datasource.dart';
import 'package:omni_lar/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:omni_lar/features/auth/presentation/cubit/auth_cubit.dart';

void main() {
  late MockAuthDataSource dataSource;
  late AuthCubit cubit;

  setUp(() {
    dataSource = MockAuthDataSource(startAuthenticated: false);
    cubit = AuthCubit(AuthRepositoryImpl(dataSource));
  });

  tearDown(() {
    cubit.close();
    dataSource.dispose();
  });

  Future<void> pump(WidgetTester tester, {required bool demo}) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          home: DemoModeBanner(
            isDemoMode: () => demo,
            child: const Scaffold(body: Text('conteúdo')),
          ),
        ),
      ),
    );
  }

  testWidgets('mostra a faixa na demonstração', (tester) async {
    await tester.runAsync(() => cubit.signInDemo());
    await pump(tester, demo: true);
    expect(find.textContaining('Você está na demonstração'), findsOneWidget);
    expect(find.text('O que testar'), findsOneWidget);
    expect(find.text('Sair da demonstração'), findsOneWidget);
    expect(find.text('conteúdo'), findsOneWidget);
  });

  testWidgets('não mostra a faixa numa conta de verdade nem deslogado', (tester) async {
    await pump(tester, demo: true);
    expect(find.textContaining('demonstração'), findsNothing);

    await tester.runAsync(() => cubit.signInWithEmailPassword('carlos@omnilar.com', '123456'));
    await pump(tester, demo: false);
    expect(find.textContaining('demonstração'), findsNothing);
  });

  test('o roteiro aponta para telas que existem', () {
    const routes = {'/casa', '/casa/fechamento', '/casa/importar', '/pessoal', '/relatorios', '/agenda'};
    expect(kDemoTour.map((s) => s.route).toSet(), routes);
  });
}
