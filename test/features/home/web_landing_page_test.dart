import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/theme/theme_cubit.dart';
import 'package:omni_lar/features/home/presentation/pages/web_landing_page.dart';

Future<void> _pumpAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    BlocProvider(
      create: (_) => ThemeCubit(),
      child: const MaterialApp(home: WebLandingPage()),
    ),
  );
  await tester.pump();
}

void main() {
  for (final entry in {'celular': const Size(390, 844), 'computador': const Size(1366, 900)}.entries) {
    testWidgets('landing cabe na tela do ${entry.key}, sem estouro', (tester) async {
      await _pumpAt(tester, entry.value);
      expect(tester.takeException(), isNull);
      expect(find.text('As contas da casa divididas de um jeito justo e acertadas com um Pix só'), findsOneWidget);

      // Rola até o fim: nenhuma seção pode estourar a largura
      await tester.dragUntilVisible(
        find.text('Política de privacidade'),
        find.byType(SingleChildScrollView),
        const Offset(0, -400),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('landing não promete o que o app não faz e tem os links legais', (tester) async {
    await _pumpAt(tester, const Size(1366, 900));
    expect(find.textContaining('juros'), findsNothing);
    expect(find.textContaining('Offline-First'), findsNothing);
    expect(find.textContaining('perfeitamente mesmo sem internet'), findsNothing);
    expect(find.text('Termos de uso'), findsOneWidget);
    expect(find.text('Central de ajuda'), findsOneWidget);
    expect(find.text('Política de privacidade'), findsOneWidget);
    expect(find.text('Baixar para Android'), findsWidgets);
  });
}
