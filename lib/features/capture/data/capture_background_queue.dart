import 'package:clock/clock.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../finance/domain/services/receipt_attachment_service.dart';
import '../../notifications/domain/entities/app_notification.dart';
import '../../notifications/presentation/cubit/notifications_cubit.dart';
import '../domain/entities/capture_proposal.dart';
import '../domain/services/capture_draft_codec.dart';
import '../domain/services/capture_service.dart';
import 'capture_draft_store.dart';

/// Estado de um job em segundo plano de leitura por IA.
enum BackgroundCaptureStatus { idle, waiting, processing, ready, failed }

class BackgroundCaptureEvent {
  final BackgroundCaptureStatus status;
  final CaptureDraft? draft;
  final String? message;
  final int? secondsLeft;

  const BackgroundCaptureEvent({
    required this.status,
    this.draft,
    this.message,
    this.secondsLeft,
  });
}

/// Processa em segundo plano uma captura que encontrou limite por minuto (429),
/// instabilidade do Gemini ou falta de internet (RN14, RN17, RN20).
///
/// Sem internet, as tentativas não se esgotam: o intervalo cresce até 5 min e
/// [retryNow] (app voltou ao primeiro plano) tenta na hora. O arquivo fica
/// guardado no aparelho e a leitura recomeça ao abrir o app ([restorePending]).
///
/// Quando a leitura fica pronta:
/// - grava o rascunho no [CaptureDraftStore] (ou avisa a tela aberta se a
///   pessoa já estiver editando manualmente, para não sobrescrever, RN17);
/// - registra uma notificação sem valor nem estabelecimento no sino (RN20) e
///   emite um evento para a faixa global do app abrir direto a revisão.
class CaptureBackgroundQueue {
  final CaptureService captureService;
  final CaptureDraftStore draftStore;
  final NotificationsCubit? Function()? getNotificationsCubit;

  CaptureBackgroundQueue({
    required this.captureService,
    required this.draftStore,
    this.getNotificationsCubit,
  });

  final ValueNotifier<BackgroundCaptureEvent> state = ValueNotifier(
    const BackgroundCaptureEvent(status: BackgroundCaptureStatus.idle),
  );

  Timer? _countdownTimer;
  int _activeToken = 0;

  /// Tentativas sem internet antes de desistir (~4 h com o intervalo máximo).
  static const maxOfflineAttempts = 50;
  static const _maxOfflineDelaySeconds = 300;

  /// Job em andamento, para [retryNow].
  ({Uint8List bytes, String fileName, String mimeType, int attempt, int maxAttempts, int offlineAttempts})? _job;

  /// Verdadeiro enquanto a tela de revisão está aberta para edição manual;
  /// nesse caso a resposta tardia não sobrescreve o store sozinha (RN17).
  bool isEditingInForeground = false;

  bool get isActive =>
      state.value.status == BackgroundCaptureStatus.waiting ||
      state.value.status == BackgroundCaptureStatus.processing;

  /// Enfileira o documento para nova tentativa em segundo plano após
  /// [initialDelaySeconds]. Faz até [maxAttempts] tentativas.
  void enqueue({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    int initialDelaySeconds = 30,
    int maxAttempts = 3,
  }) {
    cancel();
    final token = ++_activeToken;
    unawaited(draftStore.savePendingRead(PendingCaptureRead(
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
      savedAt: clock.now(),
    )));
    _scheduleAttempt(
      token: token,
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
      delaySeconds: initialDelaySeconds,
      attempt: 1,
      maxAttempts: maxAttempts,
    );
  }

  /// Leitura que ficou guardada (app fechado sem internet): recomeça.
  Future<void> restorePending() async {
    if (isActive) return;
    final pending = await draftStore.loadPendingRead();
    if (pending == null || isActive) return;
    enqueue(
      bytes: pending.bytes,
      fileName: pending.fileName,
      mimeType: pending.mimeType,
      initialDelaySeconds: 3,
    );
  }

  /// Tenta já, sem esperar a contagem (ex.: o app voltou ao primeiro plano).
  void retryNow() {
    final job = _job;
    if (job == null || state.value.status != BackgroundCaptureStatus.waiting) return;
    _countdownTimer?.cancel();
    unawaited(_executeAttempt(
      token: _activeToken,
      bytes: job.bytes,
      fileName: job.fileName,
      mimeType: job.mimeType,
      attempt: job.attempt,
      maxAttempts: job.maxAttempts,
      offlineAttempts: job.offlineAttempts,
    ));
  }

  void _scheduleAttempt({
    required int token,
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required int delaySeconds,
    required int attempt,
    required int maxAttempts,
    int offlineAttempts = 0,
  }) {
    if (token != _activeToken) return;
    _job = (
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
      attempt: attempt,
      maxAttempts: maxAttempts,
      offlineAttempts: offlineAttempts,
    );
    var remaining = delaySeconds < 1 ? 1 : delaySeconds;
    final waitingMessage = offlineAttempts > 0
        ? 'Sem internet: "$fileName" será lido quando a conexão voltar.'
        : 'Aguardando para ler "$fileName" em segundo plano...';
    state.value = BackgroundCaptureEvent(
      status: BackgroundCaptureStatus.waiting,
      secondsLeft: remaining,
      message: waitingMessage,
    );

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (token != _activeToken) {
        timer.cancel();
        return;
      }
      remaining--;
      if (remaining <= 0) {
        timer.cancel();
        unawaited(
          _executeAttempt(
            token: token,
            bytes: bytes,
            fileName: fileName,
            mimeType: mimeType,
            attempt: attempt,
            maxAttempts: maxAttempts,
            offlineAttempts: offlineAttempts,
          ),
        );
      } else {
        state.value = BackgroundCaptureEvent(
          status: BackgroundCaptureStatus.waiting,
          secondsLeft: remaining,
          message: waitingMessage,
        );
      }
    });
  }

  Future<void> _executeAttempt({
    required int token,
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required int attempt,
    required int maxAttempts,
    int offlineAttempts = 0,
  }) async {
    if (token != _activeToken) return;
    state.value = BackgroundCaptureEvent(
      status: BackgroundCaptureStatus.processing,
      message: 'Lendo "$fileName" em segundo plano...',
    );

    final attachment = ReceiptAttachmentFile(
      name: fileName,
      bytes: bytes,
      sizeBytes: bytes.length,
      contentType: mimeType,
    );

    try {
      final proposal = await captureService.processDocumentFile(
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
      );
      if (token != _activeToken) return;
      await _onProposalReady(proposal, attachment);
    } on CaptureAiError catch (e) {
      if (token != _activeToken) return;
      // Sem internet não gasta tentativa: espera a conexão, cada vez mais espaçado
      if (e.scope == CaptureAiScope.offline && offlineAttempts < maxOfflineAttempts) {
        final delay = 30 * (1 << (offlineAttempts < 4 ? offlineAttempts : 4));
        _scheduleAttempt(
          token: token,
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          delaySeconds: delay > _maxOfflineDelaySeconds ? _maxOfflineDelaySeconds : delay,
          attempt: attempt,
          maxAttempts: maxAttempts,
          offlineAttempts: offlineAttempts + 1,
        );
        return;
      }
      if (e.canRetry && attempt < maxAttempts) {
        _scheduleAttempt(
          token: token,
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          delaySeconds: e.retryAfterSeconds ?? 30,
          attempt: attempt + 1,
          maxAttempts: maxAttempts,
        );
        return;
      }
      await _onFinalFailure(fileName, attachment, e.message);
    } catch (_) {
      if (token != _activeToken) return;
      await _onFinalFailure(
        fileName,
        attachment,
        'Não foi possível ler esta captura automaticamente.',
      );
    }
  }

  Future<void> _onProposalReady(
    CaptureProposal proposal,
    ReceiptAttachmentFile attachment,
  ) async {
    _job = null;
    await draftStore.clearPendingRead();
    final isBoleto = proposal.documentType == DocumentType.boleto;
    final itemsSum = proposal.items.fold<int>(0, (sum, i) => sum + i.totalPrice.cents);
    final draft = CaptureDraft(
      savedAt: clock.now(),
      proposal: proposal,
      titleText: proposal.title,
      amountText: proposal.totalAmount.cents > 0
          ? (proposal.totalAmount.cents / 100).toStringAsFixed(2)
          : '',
      originalAmountCents: itemsSum > 0 ? itemsSum : proposal.totalAmount.cents,
      originalItems: proposal.items,
      dueDate: isBoleto ? proposal.dueDate : null,
      alreadyPaid: !isBoleto,
      documentDate: proposal.date,
      paidOn: clock.now(),
      attachmentFile: attachment,
    );

    // RN17: se a pessoa estiver editando na tela agora, não sobrescreve o store;
    // a tela aberta recebe o evento `ready` e oferece aplicar só nos campos vazios.
    if (!isEditingInForeground) {
      await draftStore.save(draft);
    }

    // RN20: notificação genérica sem valor nem nome do estabelecimento
    _pushSafeNotification(
      id: 'notif_capture_ready_${clock.now().millisecondsSinceEpoch}',
      type: 'capture_ready',
      title: 'Uma captura está pronta para revisar',
      body: 'Toque para conferir os dados antes de confirmar o lançamento.',
    );

    state.value = BackgroundCaptureEvent(
      status: BackgroundCaptureStatus.ready,
      draft: draft,
      message: 'Uma captura está pronta para revisar.',
    );
  }

  Future<void> _onFinalFailure(
    String fileName,
    ReceiptAttachmentFile attachment,
    String errorMessage,
  ) async {
    _job = null;
    await draftStore.clearPendingRead();
    final manual = CaptureService.manualProposal(fileName);
    final draft = CaptureDraft(
      savedAt: clock.now(),
      proposal: manual,
      titleText: manual.title,
      amountText: '',
      originalAmountCents: 0,
      originalItems: const [],
      alreadyPaid: manual.documentType != DocumentType.boleto,
      documentDate: manual.date,
      paidOn: clock.now(),
      attachmentFile: attachment,
    );

    if (!isEditingInForeground) {
      await draftStore.save(draft);
    }

    _pushSafeNotification(
      id: 'notif_capture_failed_${clock.now().millisecondsSinceEpoch}',
      type: 'capture_failed',
      title: 'Captura salva para preenchimento manual',
      body: 'Não foi possível ler automaticamente. Sua foto está guardada para revisar.',
    );

    state.value = BackgroundCaptureEvent(
      status: BackgroundCaptureStatus.failed,
      draft: draft,
      message: errorMessage,
    );
  }

  void _pushSafeNotification({
    required String id,
    required String type,
    required String title,
    required String body,
  }) {
    final cubit = getNotificationsCubit?.call();
    cubit?.pushLocalNotification(
      AppNotification(
        id: id,
        type: type,
        category: NotificationCategory.despesas,
        title: title,
        body: body,
        deeplink: '/captura/revisar',
        isEssential: true,
        createdAt: clock.now(),
      ),
    );
  }

  /// Limpa o aviso de conclusão depois que o usuário abriu ou dispensou.
  void acknowledge() {
    if (!isActive) {
      state.value = const BackgroundCaptureEvent(status: BackgroundCaptureStatus.idle);
    }
  }

  /// Para a leitura (a pessoa lançou à mão ou descartou). Também esquece o
  /// arquivo guardado, a menos que [keepPending].
  void cancel({bool keepPending = true}) {
    _job = null;
    if (!keepPending) unawaited(draftStore.clearPendingRead());
    _activeToken++;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    state.value = const BackgroundCaptureEvent(status: BackgroundCaptureStatus.idle);
  }
}
