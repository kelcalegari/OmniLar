import 'package:equatable/equatable.dart';

import '../../../../core/ai/ai_availability.dart';

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
double? _num(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

/// Ações do suporte com limite diário por pessoa, e o padrão do código
/// (supabase/functions/support-ai/logic.ts, DAILY_LIMITS).
const supportLimitDefaults = {'ask': 30, 'answer': 15, 'suggest': 40, 'analyze': 200};

const supportLimitLabels = {
  'ask': 'Pergunte à IA (Central)',
  'answer': 'Resposta automática',
  'suggest': 'Sugestão no chamado',
  'analyze': 'Analisar chamado (admin)',
};

/// Uso e custo de um recurso no mês (só chave do app).
class AiFeatureSpend extends Equatable {
  /// Valor bruto do banco (capture, import, nfce, assistant, support_*).
  final String feature;
  final int calls;
  final int errors;
  final int tokensIn;
  final int tokensOut;
  final double costUsd;

  const AiFeatureSpend({
    required this.feature,
    required this.calls,
    this.errors = 0,
    this.tokensIn = 0,
    this.tokensOut = 0,
    this.costUsd = 0,
  });

  String get label => AiUse.fromValue(feature)?.label ?? feature;

  factory AiFeatureSpend.fromJson(Map<String, dynamic> j) => AiFeatureSpend(
    feature: j['feature']?.toString() ?? '?',
    calls: (j['calls'] as num?)?.toInt() ?? 0,
    errors: (j['errors'] as num?)?.toInt() ?? 0,
    tokensIn: (j['tokens_in'] as num?)?.toInt() ?? 0,
    tokensOut: (j['tokens_out'] as num?)?.toInt() ?? 0,
    costUsd: _num(j['cost_usd']) ?? 0,
  );

  @override
  List<Object?> get props => [feature, calls, errors, tokensIn, tokensOut, costUsd];
}

/// Interruptores, tetos e gasto da IA (painel › Configurações › IA, migration 0134).
class AiControls extends Equatable {
  final bool aiEnabled;
  final Set<AiUse> disabled;
  final bool ownKeyWhenOff;
  final double? dailyBudgetUsd;
  final double? monthlyBudgetUsd;

  /// Limites do suporte mudados no painel; ausente = padrão do código.
  final Map<String, int> supportLimits;

  final double spentDayUsd;
  final double spentMonthUsd;
  final int ownKeyCallsMonth;
  final List<AiFeatureSpend> byFeatureMonth;
  final DateTime? updatedAt;
  final String? updatedByName;

  const AiControls({
    this.aiEnabled = true,
    this.disabled = const {},
    this.ownKeyWhenOff = true,
    this.dailyBudgetUsd,
    this.monthlyBudgetUsd,
    this.supportLimits = const {},
    this.spentDayUsd = 0,
    this.spentMonthUsd = 0,
    this.ownKeyCallsMonth = 0,
    this.byFeatureMonth = const [],
    this.updatedAt,
    this.updatedByName,
  });

  bool get dayBudgetReached => dailyBudgetUsd != null && spentDayUsd >= dailyBudgetUsd!;
  bool get monthBudgetReached => monthlyBudgetUsd != null && spentMonthUsd >= monthlyBudgetUsd!;

  factory AiControls.fromJson(Map<String, dynamic> j) {
    final rawDisabled = j['disabled_features'];
    final rawLimits = j['support_limits'];
    final rawSpend = j['by_feature_month'];
    return AiControls(
      aiEnabled: j['ai_enabled'] != false,
      disabled: {
        if (rawDisabled is List)
          for (final v in rawDisabled) ?AiUse.fromValue(v?.toString()),
      },
      ownKeyWhenOff: j['own_key_when_off'] != false,
      dailyBudgetUsd: _num(j['daily_budget_usd']),
      monthlyBudgetUsd: _num(j['monthly_budget_usd']),
      supportLimits: {
        if (rawLimits is Map)
          for (final e in rawLimits.entries)
            if (e.value is num) e.key.toString(): (e.value as num).toInt(),
      },
      spentDayUsd: _num(j['spent_day_usd']) ?? 0,
      spentMonthUsd: _num(j['spent_month_usd']) ?? 0,
      ownKeyCallsMonth: (j['own_key_calls_month'] as num?)?.toInt() ?? 0,
      byFeatureMonth: [
        if (rawSpend is List)
          for (final r in rawSpend)
            if (r is Map) AiFeatureSpend.fromJson(Map<String, dynamic>.from(r)),
      ],
      updatedAt: _date(j['updated_at']),
      updatedByName: j['updated_by_name'] as String?,
    );
  }

  AiControls copyWith({
    bool? aiEnabled,
    Set<AiUse>? disabled,
    bool? ownKeyWhenOff,
    double? Function()? dailyBudgetUsd,
    double? Function()? monthlyBudgetUsd,
    Map<String, int>? supportLimits,
  }) => AiControls(
    aiEnabled: aiEnabled ?? this.aiEnabled,
    disabled: disabled ?? this.disabled,
    ownKeyWhenOff: ownKeyWhenOff ?? this.ownKeyWhenOff,
    dailyBudgetUsd: dailyBudgetUsd != null ? dailyBudgetUsd() : this.dailyBudgetUsd,
    monthlyBudgetUsd: monthlyBudgetUsd != null ? monthlyBudgetUsd() : this.monthlyBudgetUsd,
    supportLimits: supportLimits ?? this.supportLimits,
    spentDayUsd: spentDayUsd,
    spentMonthUsd: spentMonthUsd,
    ownKeyCallsMonth: ownKeyCallsMonth,
    byFeatureMonth: byFeatureMonth,
    updatedAt: updatedAt,
    updatedByName: updatedByName,
  );

  /// Só o que o admin edita (para saber se há mudança a salvar).
  bool sameSettingsAs(AiControls o) =>
      aiEnabled == o.aiEnabled &&
      ownKeyWhenOff == o.ownKeyWhenOff &&
      dailyBudgetUsd == o.dailyBudgetUsd &&
      monthlyBudgetUsd == o.monthlyBudgetUsd &&
      disabled.length == o.disabled.length &&
      disabled.containsAll(o.disabled) &&
      supportLimits.length == o.supportLimits.length &&
      supportLimits.entries.every((e) => o.supportLimits[e.key] == e.value);

  @override
  List<Object?> get props => [
    aiEnabled,
    disabled,
    ownKeyWhenOff,
    dailyBudgetUsd,
    monthlyBudgetUsd,
    supportLimits,
    spentDayUsd,
    spentMonthUsd,
    ownKeyCallsMonth,
    byFeatureMonth,
    updatedAt,
    updatedByName,
  ];
}
