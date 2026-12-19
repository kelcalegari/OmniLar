import 'package:equatable/equatable.dart';

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// Usos de IA do app que o painel deixa ajustar um a um (migration 0131).
enum AiFeature {
  support('support', 'IA do suporte'),
  assistant('assistant', 'Assistente'),
  capture('capture', 'Leitura de fotos e comprovantes'),
  import('import', 'Importação de faturas e extratos'),
  nfce('nfce', 'Nota fiscal (QR code)');

  final String value;
  final String label;

  const AiFeature(this.value, this.label);

  static AiFeature? fromValue(String? v) => values.where((f) => f.value == v).firstOrNull;
}

/// Um modelo do Gemini que a chave do app pode usar hoje (lista do Google).
class GeminiModelOption extends Equatable {
  final String id;
  final String displayName;
  final String? description;
  final int? inputTokenLimit;

  /// Prévia ou experimental: pode mudar ou sumir sem aviso.
  final bool preview;

  const GeminiModelOption({
    required this.id,
    required this.displayName,
    this.description,
    this.inputTokenLimit,
    this.preview = false,
  });

  factory GeminiModelOption.fromJson(Map<String, dynamic> j) => GeminiModelOption(
        id: j['id'] as String,
        displayName: (j['displayName'] as String?) ?? (j['id'] as String),
        description: j['description'] as String?,
        inputTokenLimit: (j['inputTokenLimit'] as num?)?.toInt(),
        preview: j['preview'] == true,
      );

  @override
  List<Object?> get props => [id, displayName, description, inputTokenLimit, preview];
}

/// Troca automática registrada pelas Edge Functions: o modelo escolhido saiu
/// do ar e a IA passou a usar outro sozinha.
class AiModelFallback extends Equatable {
  final String from;
  final String to;
  final AiFeature? feature;
  final DateTime? at;

  const AiModelFallback({required this.from, required this.to, this.feature, this.at});

  static AiModelFallback? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final from = raw['from'];
    final to = raw['to'];
    if (from is! String || to is! String) return null;
    return AiModelFallback(
      from: from,
      to: to,
      feature: AiFeature.fromValue(raw['feature'] as String?),
      at: _date(raw['at']),
    );
  }

  @override
  List<Object?> get props => [from, to, feature, at];
}

/// O que o painel mostra e edita na seção "Modelo da IA".
class AiModelSettings extends Equatable {
  /// Modelo padrão escolhido pelo admin. Nulo = padrão do código ([codeDefaultModel]).
  final String? defaultModel;

  /// Modelo próprio de cada uso; o que não está aqui segue o padrão.
  final Map<AiFeature, String> featureModels;

  /// Padrão do código, usado quando o admin não escolheu nada.
  final String codeDefaultModel;
  final List<GeminiModelOption> models;
  final DateTime? modelsFetchedAt;

  /// A lista do Google não veio agora (mostra a última guardada, se houver).
  final String? modelsError;
  final AiModelFallback? lastFallback;
  final DateTime? updatedAt;
  final String? updatedByName;

  const AiModelSettings({
    this.defaultModel,
    this.featureModels = const {},
    required this.codeDefaultModel,
    this.models = const [],
    this.modelsFetchedAt,
    this.modelsError,
    this.lastFallback,
    this.updatedAt,
    this.updatedByName,
  });

  factory AiModelSettings.fromJson(Map<String, dynamic> j) {
    final s = Map<String, dynamic>.from((j['settings'] as Map?) ?? const {});
    final rawFeatures = Map<String, dynamic>.from((s['featureModels'] as Map?) ?? const {});
    return AiModelSettings(
      defaultModel: s['defaultModel'] as String?,
      featureModels: {
        for (final e in rawFeatures.entries)
          if (AiFeature.fromValue(e.key) != null && e.value is String && (e.value as String).isNotEmpty)
            AiFeature.fromValue(e.key)!: e.value as String,
      },
      codeDefaultModel: (j['codeDefaultModel'] as String?) ?? '',
      models: [
        for (final m in (j['models'] as List?) ?? const [])
          if (m is Map && m['id'] is String) GeminiModelOption.fromJson(Map<String, dynamic>.from(m)),
      ],
      modelsFetchedAt: _date(j['modelsFetchedAt']),
      modelsError: j['modelsError'] as String?,
      lastFallback: AiModelFallback.fromJson(s['lastFallback']),
      updatedAt: _date(s['updatedAt']),
      updatedByName: s['updatedByName'] as String?,
    );
  }

  /// Modelo que vale hoje para o uso (próprio, padrão do admin ou do código).
  String effectiveModel(AiFeature feature) => featureModels[feature] ?? defaultModel ?? codeDefaultModel;

  /// O modelo está na lista atual do Google? (Sem lista, não dá para dizer que não.)
  bool isAvailable(String model) => models.isEmpty || models.any((m) => m.id == model);

  @override
  List<Object?> get props => [
        defaultModel,
        featureModels,
        codeDefaultModel,
        models,
        modelsFetchedAt,
        modelsError,
        lastFallback,
        updatedAt,
        updatedByName,
      ];
}

/// Resultado do botão "Testar": o modelo respondeu e em quanto tempo.
class AiModelTestResult extends Equatable {
  final bool ok;
  final int? elapsedMs;
  final String? error;

  const AiModelTestResult({required this.ok, this.elapsedMs, this.error});

  @override
  List<Object?> get props => [ok, elapsedMs, error];
}
