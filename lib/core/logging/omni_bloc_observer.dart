import 'package:clock/clock.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app_log.dart';

/// Observador global de Cubits e Blocs para capturar exceções não tratadas
/// e transições de estado para erro, encaminhando-as ao Sentry.
///
/// Privacidade: o Sentry fica fora do Brasil, então nunca mandamos o conteúdo
/// do estado (o `toString()` de um estado Equatable traz despesas, valores e
/// nomes). Vai só o tipo do estado e a mensagem de erro.
class OmniBlocObserver extends BlocObserver {
  /// O que vai ao Sentry para descrever um estado: só o nome do tipo.
  static String describeState(Object? state) => state.runtimeType.toString();

  BlocBase? _lastErrorBloc;
  DateTime? _lastErrorTime;

  @override
  void onError(BlocBase bloc, Object error, StackTrace stackTrace) {
    super.onError(bloc, error, stackTrace);
    AppLog.instance.error('bloc:${bloc.runtimeType}', error, stackTrace);
    _lastErrorBloc = bloc;
    _lastErrorTime = clock.now();

    Sentry.captureException(
      error,
      stackTrace: stackTrace,
      withScope: (scope) {
        scope.setTag('bloc', bloc.runtimeType.toString());
        scope.setContexts('bloc_state', {'state_type': describeState(bloc.state)});
      },
    );
  }

  @override
  void onChange(BlocBase bloc, Change change) {
    super.onChange(bloc, change);

    final next = change.nextState;
    final typeName = next.runtimeType.toString();
    final isErrorState = typeName.endsWith('Error') || typeName.endsWith('Failure') || typeName.endsWith('Exception');

    _recordForSupport(bloc, change.currentState, next, isErrorState);

    if (!isErrorState) return;

    // Se já foi reportado via onError nos últimos 1.5s pelo mesmo bloc,
    // não duplica o alerta no Sentry, apenas adiciona breadcrumb.
    final now = clock.now();
    final recentlyReported =
        _lastErrorBloc == bloc && _lastErrorTime != null && now.difference(_lastErrorTime!).inMilliseconds < 1500;

    if (recentlyReported) {
      Sentry.addBreadcrumb(
        Breadcrumb(
          category: 'bloc.state',
          message: '${bloc.runtimeType} mudou para estado de erro: ${describeState(next)}',
          level: SentryLevel.info,
        ),
      );
      return;
    }

    // Se o cubit tratou a exceção com try/catch mas emitiu um estado de erro sem chamar addError(),
    // capturamos aqui para garantir que o Sentry registre no dashboard de incidentes!
    dynamic dynState = next;
    String? message;
    try {
      message = dynState.message as String?;
    } catch (_) {}

    final alertMessage = message != null && message.isNotEmpty
        ? '[${bloc.runtimeType}] $message'
        : '[${bloc.runtimeType}] Transição para estado de erro: ${describeState(next)}';

    Sentry.captureMessage(
      alertMessage,
      level: SentryLevel.error,
      withScope: (scope) {
        scope.setTag('bloc', bloc.runtimeType.toString());
        scope.setTag('state_type', typeName);
        scope.setContexts('bloc_transition', {
          'previous_state_type': describeState(change.currentState),
          'next_state_type': describeState(change.nextState),
          if (message != null) 'error_message': message,
        });
      },
    );
  }

  /// Registro local para o suporte (AppLog): troca de tipo de estado e
  /// mensagens de erro novas, como `errorMessage` em estados com status.
  /// Fica só no aparelho até a pessoa anexar a um chamado.
  static void _recordForSupport(BlocBase bloc, Object? previous, Object? next, bool isErrorState) {
    final name = bloc.runtimeType.toString();
    final nextType = describeState(next);
    final previousError = _errorText(previous, includeMessage: isErrorState);
    final nextError = _errorText(next, includeMessage: isErrorState);
    if (isErrorState || (nextError != null && nextError != previousError)) {
      AppLog.instance.warning('bloc:$name', '$nextType: ${nextError ?? 'estado de erro'}');
    } else if (describeState(previous) != nextType) {
      AppLog.instance.info('bloc:$name', '${describeState(previous)} → $nextType');
    }
  }

  static String? _errorText(Object? state, {bool includeMessage = false}) {
    if (state == null) return null;
    final dynamic dyn = state;
    for (final read in <String? Function()>[
      () => dyn.errorMessage as String?,
      () => dyn.error as String?,
      if (includeMessage) () => dyn.message as String?,
    ]) {
      try {
        final value = read();
        if (value != null && value.isNotEmpty) return value;
      } catch (_) {}
    }
    return null;
  }
}
