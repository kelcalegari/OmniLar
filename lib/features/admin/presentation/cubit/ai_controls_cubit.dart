import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/ai/ai_availability.dart';
import '../../../../core/errors/failures.dart';
import '../../data/datasources/ai_controls_datasource.dart';
import '../../domain/entities/ai_controls.dart';

class AiControlsState extends Equatable {
  final bool loading;
  final bool saving;

  /// Como está salvo no banco.
  final AiControls? saved;

  /// Em edição (ainda não salvo).
  final AiControls? draft;
  final String? errorMessage;

  const AiControlsState({this.loading = false, this.saving = false, this.saved, this.draft, this.errorMessage});

  bool get hasChanges => saved != null && draft != null && !draft!.sameSettingsAs(saved!);

  AiControlsState copyWith({
    bool? loading,
    bool? saving,
    AiControls? saved,
    AiControls? draft,
    String? errorMessage,
  }) => AiControlsState(
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    saved: saved ?? this.saved,
    draft: draft ?? this.draft,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [loading, saving, saved, draft, errorMessage];
}

/// Seção "Uso e custo da IA" do painel.
class AiControlsCubit extends Cubit<AiControlsState> {
  final AiControlsDataSource _dataSource;

  AiControlsCubit(this._dataSource) : super(const AiControlsState());

  static String _message(Object e) => e is Failure ? e.message : e.toString();

  Future<void> load() async {
    emit(state.copyWith(loading: true));
    try {
      final controls = await _dataSource.load();
      emit(AiControlsState(saved: controls, draft: controls));
    } catch (e) {
      emit(state.copyWith(loading: false, errorMessage: _message(e)));
    }
  }

  void _edit(AiControls Function(AiControls d) change) {
    final d = state.draft;
    if (d != null) emit(state.copyWith(draft: change(d)));
  }

  void setEnabled(bool value) => _edit((d) => d.copyWith(aiEnabled: value));

  void setUse(AiUse use, bool on) => _edit((d) {
    final next = {...d.disabled};
    on ? next.remove(use) : next.add(use);
    return d.copyWith(disabled: next);
  });

  void setOwnKeyWhenOff(bool value) => _edit((d) => d.copyWith(ownKeyWhenOff: value));

  /// Nulo = sem teto.
  void setDailyBudget(double? usd) => _edit((d) => d.copyWith(dailyBudgetUsd: () => usd));

  void setMonthlyBudget(double? usd) => _edit((d) => d.copyWith(monthlyBudgetUsd: () => usd));

  /// Nulo ou igual ao padrão do código = volta ao padrão.
  void setSupportLimit(String action, int? value) => _edit((d) {
    final next = {...d.supportLimits};
    if (value == null || value == supportLimitDefaults[action]) {
      next.remove(action);
    } else {
      next[action] = value;
    }
    return d.copyWith(supportLimits: next);
  });

  void discard() {
    if (state.saved != null) emit(state.copyWith(draft: state.saved));
  }

  /// Devolve se gravou; a mensagem do erro fica em errorMessage.
  Future<bool> save() async {
    final d = state.draft;
    if (d == null) return false;
    emit(state.copyWith(saving: true));
    try {
      await _dataSource.save(d);
      final fresh = await _dataSource.load();
      emit(AiControlsState(saved: fresh, draft: fresh));
      return true;
    } catch (e) {
      emit(state.copyWith(saving: false, errorMessage: _message(e)));
      return false;
    }
  }
}
