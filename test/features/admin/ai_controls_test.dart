import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/ai/ai_availability.dart';
import 'package:omni_lar/core/di/service_locator.dart';
import 'package:omni_lar/features/admin/data/datasources/ai_controls_datasource.dart';
import 'package:omni_lar/features/admin/domain/entities/ai_controls.dart';
import 'package:omni_lar/features/admin/presentation/cubit/account_access_cubit.dart';
import 'package:omni_lar/features/admin/presentation/cubit/ai_controls_cubit.dart';
import 'package:omni_lar/features/admin/presentation/widgets/ai_controls_section.dart';

void main() {
  group('AiControls (migration 0134)', () {
    test('lê o JSON do admin_get_ai_controls', () {
      final c = AiControls.fromJson({
        'ai_enabled': false,
        'disabled_features': ['capture', 'support_ask', 'xx'],
        'own_key_when_off': false,
        'daily_budget_usd': 2,
        'monthly_budget_usd': '30.00',
        'support_limits': {'ask': 10, 'answer': 'x'},
        'spent_day_usd': 2.5,
        'spent_month_usd': 12.345678,
        'own_key_calls_month': 7,
        'by_feature_month': [
          {'feature': 'support_ask', 'calls': 400, 'errors': 2, 'tokens_in': 4000000, 'tokens_out': 100000, 'cost_usd': 1.15},
        ],
        'updated_at': '2026-12-19T15:00:00Z',
        'updated_by_name': 'Kelvynn',
      });
      expect(c.aiEnabled, isFalse);
      expect(c.disabled, {AiUse.capture, AiUse.supportAsk});
      expect(c.ownKeyWhenOff, isFalse);
      expect(c.dailyBudgetUsd, 2);
      expect(c.monthlyBudgetUsd, 30);
      expect(c.supportLimits, {'ask': 10});
      expect(c.dayBudgetReached, isTrue);
      expect(c.monthBudgetReached, isFalse);
      expect(c.byFeatureMonth.single.label, AiUse.supportAsk.label);
      expect(c.updatedAt, isNotNull);
    });

    test('parâmetros do admin_set_ai_controls', () {
      final p = aiControlsParams(const AiControls(
        aiEnabled: true,
        disabled: {AiUse.supportAsk, AiUse.capture},
        dailyBudgetUsd: 1.5,
        supportLimits: {'ask': 10},
      ));
      expect(p['p_disabled_features'], ['capture', 'support_ask']);
      expect(p['p_daily_budget_usd'], 1.5);
      expect(p['p_monthly_budget_usd'], isNull);
      expect(p['p_support_limits'], {'ask': 10});
      expect(p['p_own_key_when_off'], isTrue);
    });

    test('cubit edita, descarta e salva', () async {
      final cubit = AiControlsCubit(MockAiControlsDataSource());
      await cubit.load();
      expect(cubit.state.hasChanges, isFalse);

      cubit.setUse(AiUse.supportAsk, false);
      cubit.setDailyBudget(2);
      cubit.setSupportLimit('ask', 10);
      cubit.setSupportLimit('answer', 15); // igual ao padrão: não guarda
      expect(cubit.state.hasChanges, isTrue);
      expect(cubit.state.draft!.supportLimits, {'ask': 10});

      cubit.discard();
      expect(cubit.state.hasChanges, isFalse);

      cubit.setEnabled(false);
      cubit.setMonthlyBudget(30);
      expect(await cubit.save(), isTrue);
      expect(cubit.state.saved!.aiEnabled, isFalse);
      expect(cubit.state.saved!.monthlyBudgetUsd, 30);
      expect(cubit.state.hasChanges, isFalse);
    });
  });

  group('Seção do painel (modo demo)', () {
    setUpAll(() async {
      if (!sl.isRegistered<AccountAccessCubit>()) await initServiceLocator();
    });

    testWidgets('mostra o gasto, desliga a IA e salva', (tester) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: AiControlsSection()))));
      await tester.pumpAndSettle();

      expect(find.text('Uso e custo da IA'), findsOneWidget);
      expect(find.textContaining('Este mês: US\$ 3,42'), findsOneWidget);
      expect(find.text('Gasto do mês por recurso'), findsOneWidget);
      expect(find.text(AiUse.supportAsk.label), findsWidgets);

      await tester.tap(find.widgetWithText(SwitchListTile, 'IA ligada'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Por dia (US\$)'), '0,10');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvar IA'));
      await tester.pumpAndSettle();

      expect(find.text('Configurações da IA salvas.'), findsOneWidget);
      expect(find.text('A IA está desligada.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
