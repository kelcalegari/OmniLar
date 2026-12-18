import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/logging/app_log.dart';
import '../../data/datasources/support_datasource.dart';
import '../../domain/entities/support_models.dart';
import 'support_list_cubit.dart';

class SupportChatState extends Equatable {
  final SupportLoadStatus status;
  final SupportTicket? ticket;
  final List<SupportMessage> messages;
  final bool sending;

  /// Resposta automática a caminho (dúvida recém-aberta).
  final bool waitingAutoAnswer;

  // Só administração
  final List<AppLogEntry>? logs;
  final bool loadingLogs;
  final SupportAnalysis? analysis;
  final bool analyzing;

  final String? errorMessage;

  /// Aviso curto de algo que deu certo (registros enviados, chamado fechado).
  final String? notice;

  const SupportChatState({
    this.status = SupportLoadStatus.initial,
    this.ticket,
    this.messages = const [],
    this.sending = false,
    this.waitingAutoAnswer = false,
    this.logs,
    this.loadingLogs = false,
    this.analysis,
    this.analyzing = false,
    this.errorMessage,
    this.notice,
  });

  SupportChatState copyWith({
    SupportLoadStatus? status,
    SupportTicket? ticket,
    List<SupportMessage>? messages,
    bool? sending,
    bool? waitingAutoAnswer,
    List<AppLogEntry>? logs,
    bool? loadingLogs,
    SupportAnalysis? analysis,
    bool? analyzing,
    String? errorMessage,
    String? notice,
  }) => SupportChatState(
    status: status ?? this.status,
    ticket: ticket ?? this.ticket,
    messages: messages ?? this.messages,
    sending: sending ?? this.sending,
    waitingAutoAnswer: waitingAutoAnswer ?? this.waitingAutoAnswer,
    logs: logs ?? this.logs,
    loadingLogs: loadingLogs ?? this.loadingLogs,
    analysis: analysis ?? this.analysis,
    analyzing: analyzing ?? this.analyzing,
    errorMessage: errorMessage,
    notice: notice,
  );

  @override
  List<Object?> get props => [
    status,
    ticket,
    messages,
    sending,
    waitingAutoAnswer,
    logs,
    loadingLogs,
    analysis,
    analyzing,
    errorMessage,
    notice,
  ];
}

/// Conversa de um chamado. Com [staff], é a visão da administração (registros
/// técnicos e análise por IA).
class SupportChatCubit extends Cubit<SupportChatState> {
  final SupportDataSource _ds;
  final String ticketId;
  final bool staff;
  StreamSubscription<void>? _sub;

  /// Última mensagem já marcada como lida: marcar muda o chamado, o que volta
  /// pelo tempo real; sem esta trava seria um laço.
  String? _lastReadMessageId;

  SupportChatCubit(this._ds, {required this.ticketId, this.staff = false}) : super(const SupportChatState());

  Future<void> load() async {
    _sub ??= _ds.watchTicket(ticketId).listen((_) => _refresh(markRead: true));
    emit(state.copyWith(status: SupportLoadStatus.loading));
    await _refresh(markRead: true);
  }

  Future<void> _refresh({bool markRead = false}) async {
    try {
      final results = await Future.wait([_ds.getTicket(ticketId), _ds.listMessages(ticketId)]);
      if (isClosed) return;
      final ticket = results[0] as SupportTicket?;
      if (ticket == null) {
        emit(state.copyWith(status: SupportLoadStatus.failure, errorMessage: 'Chamado não encontrado.'));
        return;
      }
      final messages = results[1] as List<SupportMessage>;
      final answered = messages.any((m) => m.author != SupportAuthor.user);
      emit(
        state.copyWith(
          status: SupportLoadStatus.success,
          ticket: ticket.copyWith(unread: false),
          messages: messages,
          waitingAutoAnswer: state.waitingAutoAnswer && !answered,
        ),
      );
      final lastId = messages.isEmpty ? null : messages.last.id;
      if (markRead && lastId != null && lastId != _lastReadMessageId) {
        _lastReadMessageId = lastId;
        unawaited(_ds.markRead(ticketId));
      }
    } catch (e) {
      if (isClosed) return;
      emit(state.copyWith(status: SupportLoadStatus.failure, errorMessage: e.toString()));
    }
  }

  /// Pede a resposta automática da IA (só dúvidas, logo depois de abrir).
  Future<void> requestAutoAnswer() async {
    emit(state.copyWith(waitingAutoAnswer: true));
    await _ds.requestAutoAnswer(ticketId);
    if (isClosed) return;
    await _refresh();
    if (!isClosed) emit(state.copyWith(waitingAutoAnswer: false));
  }

  /// Manda a mensagem; devolve se deu certo (para limpar o campo).
  Future<bool> send(String body) async {
    final text = body.trim();
    if (text.isEmpty || state.sending) return false;
    emit(state.copyWith(sending: true));
    try {
      await _ds.sendMessage(ticketId, text);
      if (isClosed) return true;
      emit(state.copyWith(sending: false));
      await _refresh();
      return true;
    } catch (e) {
      if (!isClosed) emit(state.copyWith(sending: false, errorMessage: e.toString()));
      return false;
    }
  }

  /// Manda um print de tela (com o texto do campo, se houver).
  Future<bool> sendImage(SupportImage image, {String body = ''}) async {
    if (state.sending) return false;
    emit(state.copyWith(sending: true));
    try {
      await _ds.sendMessage(ticketId, body.trim(), image: image);
      if (isClosed) return true;
      emit(state.copyWith(sending: false));
      await _refresh();
      return true;
    } catch (e) {
      if (!isClosed) emit(state.copyWith(sending: false, errorMessage: e.toString()));
      return false;
    }
  }

  Future<void> setStatus(SupportStatus status) async {
    try {
      await _ds.setStatus(ticketId, status);
      if (isClosed) return;
      await _refresh();
      emit(state.copyWith(notice: status == SupportStatus.closed ? 'Chamado fechado.' : 'Chamado reaberto.'));
    } catch (e) {
      if (!isClosed) emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  /// Quem abriu manda os registros recentes depois (a equipe pediu, por exemplo).
  Future<void> attachRecentLogs(List<AppLogEntry> logs) async {
    if (logs.isEmpty) {
      emit(state.copyWith(errorMessage: 'Não há registros recentes para enviar.'));
      return;
    }
    try {
      await _ds.attachLogs(ticketId, logs);
      if (isClosed) return;
      await _refresh();
      emit(state.copyWith(notice: 'Registros enviados (${logs.length}).'));
    } catch (e) {
      if (!isClosed) emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> loadLogs() async {
    emit(state.copyWith(loadingLogs: true));
    try {
      final logs = await _ds.getLogs(ticketId);
      if (!isClosed) emit(state.copyWith(logs: logs, loadingLogs: false));
    } catch (e) {
      if (!isClosed) emit(state.copyWith(loadingLogs: false, errorMessage: e.toString()));
    }
  }

  Future<void> analyze() async {
    if (state.analyzing) return;
    emit(state.copyWith(analyzing: true));
    try {
      final analysis = await _ds.analyze(ticketId);
      if (!isClosed) emit(state.copyWith(analysis: analysis, analyzing: false));
    } catch (e) {
      if (!isClosed) emit(state.copyWith(analyzing: false, errorMessage: e.toString()));
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
