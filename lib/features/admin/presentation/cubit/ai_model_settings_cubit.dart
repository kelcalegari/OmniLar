import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/failures.dart';
import '../../data/datasources/ai_model_settings_datasource.dart';
import '../../domain/entities/ai_model_settings.dart';

class AiModelSettingsState extends Equatable {
  final bool loading;
  final bool saving;
  final bool testing;
  final AiModelSettings? settings;

  /// Escolha em edição (ainda não salva). Nulo = padrão do app.
  final String? draftDefault;
  final Map<AiFeature, String> draftFeatures;
  final AiModelTestResult? lastTest;
  final String? lastTestModel;
  final String? errorMessage;

  const AiModelSettingsState({
    this.loading = false,
    this.saving = false,
    this.testing = false,
    this.settings,
    this.draftDefault,
    this.draftFeatures = const {},
    this.lastTest,
    this.lastTestModel,
    this.errorMessage,
  });

  bool get hasChanges =>
      settings != null &&
      (draftDefault != settings!.defaultModel || !_sameMap(draftFeatures, settings!.featureModels));

  static bool _sameMap(Map<AiFeature, String> a, Map<AiFeature, String> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  AiModelSettingsState copyWith({
    bool? loading,
    bool? saving,
    bool? testing,
    AiModelSettings? settings,
    String? Function()? draftDefault,
    Map<AiFeature, String>? draftFeatures,
    AiModelTestResult? Function()? lastTest,
    String? Function()? lastTestModel,
    String? errorMessage,
  }) =>
      AiModelSettingsState(
        loading: loading ?? this.loading,
        saving: saving ?? this.saving,
        testing: testing ?? this.testing,
        settings: settings ?? this.settings,
        draftDefault: draftDefault != null ? draftDefault() : this.draftDefault,
        draftFeatures: draftFeatures ?? this.draftFeatures,
        lastTest: lastTest != null ? lastTest() : this.lastTest,
        lastTestModel: lastTestModel != null ? lastTestModel() : this.lastTestModel,
        errorMessage: errorMessage,
      );

  @override
  List<Object?> get props =>
      [loading, saving, testing, settings, draftDefault, draftFeatures, lastTest, lastTestModel, errorMessage];
}

/// Seção "Modelo da IA" do painel: carrega, edita, testa e salva.
class AiModelSettingsCubit extends Cubit<AiModelSettingsState> {
  final AiModelSettingsDataSource _dataSource;

  AiModelSettingsCubit(this._dataSource) : super(const AiModelSettingsState());

  static String _message(Object e) => e is Failure ? e.message : e.toString();

  /// [refresh] busca a lista no Google de novo, sem perder o que está em edição.
  Future<void> load({bool refresh = false}) async {
    emit(state.copyWith(loading: true));
    try {
      final settings = await _dataSource.load(refresh: refresh);
      final keepDraft = refresh && state.settings != null;
      emit(state.copyWith(
        loading: false,
        settings: settings,
        draftDefault: keepDraft ? null : () => settings.defaultModel,
        draftFeatures: keepDraft ? null : Map.of(settings.featureModels),
      ));
    } catch (e) {
      emit(state.copyWith(loading: false, errorMessage: _message(e)));
    }
  }

  void setDefault(String? model) => emit(state.copyWith(draftDefault: () => model));

  void setFeature(AiFeature feature, String? model) {
    final next = Map.of(state.draftFeatures);
    if (model == null || model.isEmpty) {
      next.remove(feature);
    } else {
      next[feature] = model;
    }
    emit(state.copyWith(draftFeatures: next));
  }

  /// Devolve se gravou; a mensagem do erro fica em errorMessage.
  Future<bool> save() async {
    emit(state.copyWith(saving: true));
    try {
      await _dataSource.save(defaultModel: state.draftDefault, featureModels: state.draftFeatures);
      final settings = await _dataSource.load();
      emit(state.copyWith(
        saving: false,
        settings: settings,
        draftDefault: () => settings.defaultModel,
        draftFeatures: Map.of(settings.featureModels),
      ));
      return true;
    } catch (e) {
      emit(state.copyWith(saving: false, errorMessage: _message(e)));
      return false;
    }
  }

  Future<void> test(String model) async {
    emit(state.copyWith(testing: true, lastTest: () => null, lastTestModel: () => model));
    try {
      final result = await _dataSource.test(model);
      emit(state.copyWith(testing: false, lastTest: () => result));
    } catch (e) {
      emit(state.copyWith(testing: false, lastTest: () => AiModelTestResult(ok: false, error: _message(e))));
    }
  }
}
