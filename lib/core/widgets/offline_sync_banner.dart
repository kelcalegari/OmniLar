import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../di/service_locator.dart';
import '../network/offline_queue.dart';
import '../network/offline_sync_service.dart';
import '../theme/app_colors.dart';
import '../../features/calendar/presentation/cubit/calendar_cubit.dart';
import '../../features/finance/presentation/cubit/finance_cubit.dart';
import '../../features/capture/data/capture_background_queue.dart';
import '../../features/capture/presentation/pages/smart_scanner_page.dart';
import '../../features/shopping/presentation/cubit/shopping_cubit.dart';

/// Envolve o conteúdo do app: mostra uma faixa enquanto houver alterações
/// guardadas sem conexão e tenta reenviá-las ao abrir, ao voltar para o app e
/// periodicamente enquanto a fila não estiver vazia.
class OfflineSyncHost extends StatefulWidget {
  final Widget child;

  const OfflineSyncHost({super.key, required this.child});

  @override
  State<OfflineSyncHost> createState() => _OfflineSyncHostState();
}

class _OfflineSyncHostState extends State<OfflineSyncHost> with WidgetsBindingObserver {
  static const _retryInterval = Duration(seconds: 30);

  OfflineSyncService? _sync;
  CaptureBackgroundQueue? _captureQueue;
  StreamSubscription<List<OfflineQueuedAction>>? _queueSubscription;
  Timer? _retryTimer;
  bool _sending = false;
  int _lastPendingCount = 0;

  @override
  void initState() {
    super.initState();
    if (sl.isRegistered<CaptureBackgroundQueue>()) {
      _captureQueue = sl<CaptureBackgroundQueue>();
      _captureQueue!.state.addListener(_onCaptureQueueChanged);
      // Leitura por IA guardada sem internet (app fechado no meio): recomeça
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_captureQueue?.restorePending());
      });
    }
    if (!sl.isRegistered<OfflineSyncService>()) return;

    _sync = sl<OfflineSyncService>();
    _lastPendingCount = _pendingCount;
    WidgetsBinding.instance.addObserver(this);
    _queueSubscription = _sync!.queue.queueStream.listen((_) => _onQueueChanged());
    WidgetsBinding.instance.addPostFrameCallback((_) => _onQueueChanged(sendNow: true));
  }

  @override
  void dispose() {
    _captureQueue?.state.removeListener(_onCaptureQueueChanged);
    if (_sync != null) WidgetsBinding.instance.removeObserver(this);
    _queueSubscription?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  void _onCaptureQueueChanged() {
    final queue = _captureQueue;
    if (!mounted || queue == null) return;
    final event = queue.state.value;
    if (event.status == BackgroundCaptureStatus.ready &&
        !queue.isEditingInForeground) {
      queue.acknowledge();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: const Text('Uma captura está pronta para revisar.'),
          action: SnackBarAction(
            label: 'Revisar',
            onPressed: () {
              if (mounted) SmartScannerPage.show(context);
            },
          ),
        ),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _send();
    // Voltou ao app: a leitura que esperava a internet tenta já (ou recomeça)
    _captureQueue?.retryNow();
    unawaited(_captureQueue?.restorePending());
  }

  int get _pendingCount => _sync?.pendingForCurrentScope.length ?? 0;

  void _onQueueChanged({bool sendNow = false}) {
    if (!mounted) return;
    final pending = _pendingCount;
    final hasPending = pending > 0;

    // Algo acabou de ir para a fila: a tela de origem pode já ter dito que deu
    // certo, então este aviso troca aquela mensagem pela situação real.
    if (pending > _lastPendingCount) {
      ScaffoldMessenger.maybeOf(context)
        ?..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Sem conexão: a alteração ficou guardada neste aparelho e será enviada quando a rede voltar.',
            ),
          ),
        );
    }
    _lastPendingCount = pending;

    // O timer só existe enquanto há algo para enviar
    if (hasPending && _retryTimer == null) {
      _retryTimer = Timer.periodic(_retryInterval, (_) => _send());
    } else if (!hasPending) {
      _retryTimer?.cancel();
      _retryTimer = null;
    }

    setState(() {});
    if (sendNow && hasPending) _send();
  }

  Future<void> _send() async {
    final sync = _sync;
    if (sync == null || _sending || _pendingCount == 0) return;

    setState(() => _sending = true);
    final result = await sync.drain();
    if (!mounted) return;
    setState(() => _sending = false);

    if (result.synced > 0) {
      // As telas passam a mostrar o que acabou de chegar ao servidor
      context.read<FinanceCubit>().loadCycleData();
      context.read<ShoppingCubit>().loadShoppingData();
      context.read<CalendarCubit>().loadCalendarData();
    }

    if (result.synced > 0 || result.discarded > 0) {
      final parts = [
        if (result.synced > 0)
          result.synced == 1 ? '1 alteração enviada' : '${result.synced} alterações enviadas',
        if (result.discarded > 0)
          result.discarded == 1
              ? '1 alteração foi recusada pelo servidor e descartada'
              : '${result.discarded} alterações foram recusadas pelo servidor e descartadas',
      ];
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('${parts.join('; ')}.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pendingCount;
    if (pending == 0) return widget.child;

    return Column(
      children: [
        Material(
          color: AppColors.accent.withValues(alpha: 0.15),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      pending == 1
                          ? '1 alteração aguardando conexão'
                          : '$pending alterações aguardando conexão',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: _sending ? null : _send,
                    child: Text(_sending ? 'Enviando...' : 'Enviar agora'),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}
