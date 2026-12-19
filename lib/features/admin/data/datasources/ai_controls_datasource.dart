import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../domain/entities/ai_controls.dart';

/// Interruptores, tetos e gasto da IA (migration 0134: admin_get_ai_controls
/// e admin_set_ai_controls).
abstract class AiControlsDataSource {
  Future<AiControls> load();
  Future<void> save(AiControls controls);
}

Map<String, dynamic> aiControlsParams(AiControls c) => {
  'p_ai_enabled': c.aiEnabled,
  'p_disabled_features': [for (final u in c.disabled) u.value]..sort(),
  'p_own_key_when_off': c.ownKeyWhenOff,
  'p_daily_budget_usd': c.dailyBudgetUsd,
  'p_monthly_budget_usd': c.monthlyBudgetUsd,
  'p_support_limits': c.supportLimits,
};

class SupabaseAiControlsDataSource implements AiControlsDataSource {
  final SupabaseClient client;

  SupabaseAiControlsDataSource({required this.client});

  @override
  Future<AiControls> load() async {
    try {
      final data = await client.rpc('admin_get_ai_controls');
      if (data is! Map) throw const ServerFailure('Resposta inesperada ao carregar a IA.');
      return AiControls.fromJson(Map<String, dynamic>.from(data));
    } on PostgrestException catch (e) {
      throw ServerFailure('Não foi possível carregar o uso da IA: ${e.message}');
    }
  }

  @override
  Future<void> save(AiControls controls) async {
    try {
      await client.rpc('admin_set_ai_controls', params: aiControlsParams(controls));
    } on PostgrestException catch (e) {
      throw ServerFailure(e.message);
    }
  }
}

/// Modo demo: guarda em memória, com um gasto de exemplo.
class MockAiControlsDataSource implements AiControlsDataSource {
  AiControls _current = const AiControls(
    spentDayUsd: 0.18,
    spentMonthUsd: 3.42,
    ownKeyCallsMonth: 12,
    byFeatureMonth: [
      AiFeatureSpend(feature: 'support_ask', calls: 410, tokensIn: 4400000, tokensOut: 190000, costUsd: 1.38),
      AiFeatureSpend(feature: 'capture', calls: 820, errors: 6, tokensIn: 1200000, tokensOut: 410000, costUsd: 0.92),
      AiFeatureSpend(feature: 'import', calls: 96, tokensIn: 390000, tokensOut: 130000, costUsd: 0.29),
      AiFeatureSpend(feature: 'assistant', calls: 640, tokensIn: 960000, tokensOut: 320000, costUsd: 0.72),
      AiFeatureSpend(feature: 'support_answer', calls: 30, tokensIn: 330000, tokensOut: 15000, costUsd: 0.11),
    ],
  );

  @override
  Future<AiControls> load() async => _current;

  @override
  Future<void> save(AiControls controls) async {
    _current = controls.copyWith();
  }
}

class DynamicAiControlsDataSource implements AiControlsDataSource {
  final AiControlsDataSource remote;
  final AiControlsDataSource mock;
  final bool Function() isDemoMode;

  DynamicAiControlsDataSource({required this.remote, required this.mock, required this.isDemoMode});

  AiControlsDataSource get _active => isDemoMode() ? mock : remote;

  @override
  Future<AiControls> load() => _active.load();

  @override
  Future<void> save(AiControls controls) => _active.save(controls);
}
