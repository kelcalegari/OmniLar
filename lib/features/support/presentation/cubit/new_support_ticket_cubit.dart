import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/ai/ai_consent.dart';
import '../../../../core/logging/app_log.dart';
import '../../data/datasources/support_datasource.dart';
import '../../domain/entities/support_models.dart';

class NewSupportTicketState extends Equatable {
  final SupportKind? kind;

  /// A pessoa escolheu o tipo na mão: a sugestão da IA não troca mais.
  final bool kindChosenByUser;
  final SupportSuggestion? suggestion;
  final bool suggesting;
  final bool attachLogs;
  final List<SupportImage> images;
  final bool submitting;
  final String? createdTicketId;
  final String? errorMessage;

  const NewSupportTicketState({
    this.kind,
    this.kindChosenByUser = false,
    this.suggestion,
    this.suggesting = false,
    this.attachLogs = true,
    this.images = const [],
    this.submitting = false,
    this.createdTicketId,
    this.errorMessage,
  });

  NewSupportTicketState copyWith({
    SupportKind? kind,
    bool? kindChosenByUser,
    SupportSuggestion? suggestion,
    bool? suggesting,
    bool? attachLogs,
    List<SupportImage>? images,
    bool? submitting,
    String? createdTicketId,
    String? errorMessage,
  }) => NewSupportTicketState(
    kind: kind ?? this.kind,
    kindChosenByUser: kindChosenByUser ?? this.kindChosenByUser,
    suggestion: suggestion ?? this.suggestion,
    suggesting: suggesting ?? this.suggesting,
    attachLogs: attachLogs ?? this.attachLogs,
    images: images ?? this.images,
    submitting: submitting ?? this.submitting,
    createdTicketId: createdTicketId ?? this.createdTicketId,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [
    kind,
    kindChosenByUser,
    suggestion,
    suggesting,
    attachLogs,
    images,
    submitting,
    createdTicketId,
    errorMessage,
  ];
}

/// Abrir chamado: tipo, texto, sugestão da IA e registros recentes (bug).
class NewSupportTicketCubit extends Cubit<NewSupportTicketState> {
  final SupportDataSource _ds;
  final AppLog _log;
  final String? Function() _currentHouseId;

  NewSupportTicketCubit(this._ds, {SupportKind? initialKind, AppLog? log, String? Function()? currentHouseId})
    : _log = log ?? AppLog.instance,
      _currentHouseId = currentHouseId ?? (() => null),
      super(NewSupportTicketState(kind: initialKind, kindChosenByUser: initialKind != null));

  /// Registros que iriam junto agora (para mostrar antes de enviar).
  List<AppLogEntry> get recentLogs => _log.recent();

  void chooseKind(SupportKind kind) => emit(state.copyWith(kind: kind, kindChosenByUser: true));

  void setAttachLogs(bool value) => emit(state.copyWith(attachLogs: value));

  /// Até [maxImages] prints de tela por chamado novo.
  static const maxImages = 3;

  void addImage(SupportImage image) {
    if (state.images.length >= maxImages) {
      emit(state.copyWith(errorMessage: 'Dá para anexar até $maxImages prints ao abrir. Mande outros na conversa.'));
      return;
    }
    emit(state.copyWith(images: [...state.images, image]));
  }

  void removeImage(int index) => emit(state.copyWith(images: [...state.images]..removeAt(index)));

  /// Sugestão de tipo, título e chamados parecidos. Só com o consentimento de
  /// IA já dado: aqui não se pergunta no meio da digitação.
  Future<void> suggest(String text) async {
    if (text.trim().length < 20 || state.suggesting || !AiConsent.isGiven()) return;
    emit(state.copyWith(suggesting: true));
    final suggestion = await _ds.suggest(text);
    if (isClosed) return;
    emit(
      state.copyWith(
        suggesting: false,
        suggestion: suggestion,
        kind: state.kindChosenByUser ? state.kind : suggestion?.kind ?? state.kind,
      ),
    );
  }

  Future<void> submit({required String title, required String body}) async {
    final kind = state.kind;
    if (kind == null) {
      emit(state.copyWith(errorMessage: 'Escolha o tipo do chamado.'));
      return;
    }
    final cleanBody = body.trim();
    if (cleanBody.isEmpty) {
      emit(state.copyWith(errorMessage: 'Escreva a mensagem.'));
      return;
    }
    var cleanTitle = title.trim();
    if (cleanTitle.length < 3) {
      cleanTitle = state.suggestion?.title.trim() ?? '';
    }
    if (cleanTitle.length < 3) {
      final firstLine = cleanBody.split('\n').first.trim();
      cleanTitle = firstLine.length > 80 ? '${firstLine.substring(0, 79)}…' : firstLine;
    }
    if (cleanTitle.length < 3) cleanTitle = kind.label;

    emit(state.copyWith(submitting: true));
    try {
      final id = await _ds.createTicket(
        NewSupportTicket(
          kind: kind,
          title: cleanTitle.length > 120 ? cleanTitle.substring(0, 120) : cleanTitle,
          body: cleanBody,
          houseId: _currentHouseId(),
          logs: kind == SupportKind.bug && state.attachLogs ? _log.recent() : const [],
          images: state.images,
        ),
      );
      if (!isClosed) emit(state.copyWith(submitting: false, createdTicketId: id));
    } catch (e) {
      if (!isClosed) emit(state.copyWith(submitting: false, errorMessage: e.toString()));
    }
  }
}
