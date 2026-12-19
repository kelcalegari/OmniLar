import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/failures.dart';
import '../../domain/entities/ai_model_settings.dart';

/// Modelo da IA escolhido no painel (Edge Function ai-models, migration 0131).
abstract class AiModelSettingsDataSource {
  /// Escolha atual e a lista de modelos do Google ([refresh] força buscar de novo).
  Future<AiModelSettings> load({bool refresh = false});

  /// Nulo no padrão = padrão do app; uso fora do mapa segue o padrão.
  Future<void> save({String? defaultModel, Map<AiFeature, String> featureModels = const {}});

  Future<AiModelTestResult> test(String model);
}

class SupabaseAiModelSettingsDataSource implements AiModelSettingsDataSource {
  final SupabaseClient client;

  SupabaseAiModelSettingsDataSource({required this.client});

  Future<Map<String, dynamic>> _invoke(Map<String, dynamic> body, String failure) async {
    try {
      final response = await client.functions.invoke('ai-models', body: body);
      final data = response.data;
      if (data is Map && data['success'] == true) return Map<String, dynamic>.from(data);
      throw ServerFailure((data is Map ? data['error'] as String? : null) ?? failure);
    } on FunctionException catch (e) {
      final details = e.details;
      throw ServerFailure((details is Map ? details['error'] as String? : null) ?? failure);
    } catch (e) {
      if (e is Failure) rethrow;
      throw ServerFailure('$failure: $e');
    }
  }

  @override
  Future<AiModelSettings> load({bool refresh = false}) async => AiModelSettings.fromJson(
        await _invoke({'action': 'get', 'refresh': refresh}, 'Não foi possível carregar o modelo da IA'),
      );

  @override
  Future<void> save({String? defaultModel, Map<AiFeature, String> featureModels = const {}}) async {
    await _invoke({
      'action': 'save',
      'defaultModel': defaultModel,
      'featureModels': {for (final e in featureModels.entries) e.key.value: e.value},
    }, 'Não foi possível salvar o modelo da IA');
  }

  @override
  Future<AiModelTestResult> test(String model) async {
    final data = await _invoke({'action': 'test', 'model': model}, 'Não foi possível testar o modelo');
    return AiModelTestResult(
      ok: data['ok'] == true,
      elapsedMs: (data['elapsedMs'] as num?)?.toInt(),
      error: data['error'] as String?,
    );
  }
}

/// Modo demo: lista fixa, nada sai do aparelho.
class MockAiModelSettingsDataSource implements AiModelSettingsDataSource {
  static const _models = [
    GeminiModelOption(id: 'gemini-3.5-flash', displayName: 'Gemini 3.5 Flash'),
    GeminiModelOption(id: 'gemini-3.1-flash-lite', displayName: 'Gemini 3.1 Flash-Lite'),
    GeminiModelOption(id: 'gemini-flash-latest', displayName: 'Gemini Flash Latest'),
    GeminiModelOption(id: 'gemini-3.6-pro-preview', displayName: 'Gemini 3.6 Pro Preview', preview: true),
  ];

  String? _default;
  Map<AiFeature, String> _features = const {};
  DateTime? _updatedAt;

  @override
  Future<AiModelSettings> load({bool refresh = false}) async => AiModelSettings(
        defaultModel: _default,
        featureModels: _features,
        codeDefaultModel: 'gemini-3.1-flash-lite',
        models: _models,
        modelsFetchedAt: DateTime.now(),
        updatedAt: _updatedAt,
        updatedByName: _updatedAt == null ? null : 'Carlos Demo',
      );

  @override
  Future<void> save({String? defaultModel, Map<AiFeature, String> featureModels = const {}}) async {
    final ids = {for (final m in _models) m.id};
    final missing = [defaultModel, ...featureModels.values].whereType<String>().where((m) => !ids.contains(m));
    if (missing.isNotEmpty) {
      throw ServerFailure('O Google não oferece mais: ${missing.join(', ')}. Atualize a lista e escolha outro.');
    }
    _default = defaultModel;
    _features = Map.unmodifiable(featureModels);
    _updatedAt = DateTime.now();
  }

  @override
  Future<AiModelTestResult> test(String model) async => const AiModelTestResult(ok: true, elapsedMs: 420);
}

class DynamicAiModelSettingsDataSource implements AiModelSettingsDataSource {
  final AiModelSettingsDataSource remote;
  final AiModelSettingsDataSource mock;
  final bool Function() isDemoMode;

  DynamicAiModelSettingsDataSource({required this.remote, required this.mock, required this.isDemoMode});

  AiModelSettingsDataSource get _active => isDemoMode() ? mock : remote;

  @override
  Future<AiModelSettings> load({bool refresh = false}) => _active.load(refresh: refresh);

  @override
  Future<void> save({String? defaultModel, Map<AiFeature, String> featureModels = const {}}) =>
      _active.save(defaultModel: defaultModel, featureModels: featureModels);

  @override
  Future<AiModelTestResult> test(String model) => _active.test(model);
}
