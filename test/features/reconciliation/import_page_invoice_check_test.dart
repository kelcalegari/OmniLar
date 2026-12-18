import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/di/service_locator.dart';
import 'package:omni_lar/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:omni_lar/features/finance/presentation/cubit/finance_cubit.dart';
import 'package:omni_lar/features/p2p/presentation/cubit/p2p_cubit.dart';
import 'package:omni_lar/features/reconciliation/presentation/pages/import_page.dart';

void main() {
  setUpAll(() async {
    if (!sl.isRegistered<AuthCubit>()) {
      await initServiceLocator();
    }
    await sl<AuthCubit>().signInDemo(memberId: 'member_carlos');
    await sl<FinanceCubit>().loadCycleData();
  });

  testWidgets('a mesma fatura importada de novo é conferida com a importação anterior', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<FinanceCubit>.value(value: sl<FinanceCubit>()),
          BlocProvider<P2PCubit>.value(value: sl<P2PCubit>()),
        ],
        child: const MaterialApp(home: ImportPage(initialSourceId: 'pm_card_carlos')),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> importSample() async {
      await tester.tap(find.text('Usar fatura de exemplo'));
      await tester.pumpAndSettle();
      // Todas são compras novas, mesmo a parecida com uma despesa da casa demo
      while (find.text('É a mesma').evaluate().isNotEmpty) {
        final row = find.ancestor(of: find.text('É a mesma').first, matching: find.byType(Wrap)).first;
        await tester.tap(find.descendant(of: row, matching: find.text('São diferentes')));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.byKey(const Key('import_confirm')));
      await tester.tap(find.byKey(const Key('import_confirm')));
      await tester.pumpAndSettle();
    }

    // A "prévia" e depois a "fatura fechada" (o mesmo arquivo)
    await importSample();
    expect(find.text('Conferir'), findsNothing);
    await importSample();

    // Nada lançado duas vezes: as compras já vieram e não foram lançadas de novo
    expect(find.textContaining('bate com a prévia'), findsOneWidget);

    // A importação mais recente da fatura abre a conferência pelo histórico
    await tester.ensureVisible(find.text('Conferir'));
    await tester.tap(find.text('Conferir'));
    await tester.pumpAndSettle();
    expect(find.text('Fatura fechada × prévia'), findsOneWidget);
    expect(find.byKey(const Key('invoice_check_ok')), findsOneWidget);
  });
}
