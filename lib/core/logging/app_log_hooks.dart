import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'app_log.dart';

/// Liga as fontes de registro do [AppLog]: erros do Flutter e da plataforma,
/// `debugPrint`, telas visitadas (só o caminho, sem parâmetros) e o ciclo de
/// vida do app. Os gestores já existentes (Sentry) continuam sendo chamados.
class AppLogHooks {
  AppLogHooks._();

  static bool _installed = false;
  static AppLifecycleListener? _lifecycle;

  static void install({required GoRouter router, AppLog? log}) {
    if (_installed) return;
    _installed = true;
    final target = log ?? AppLog.instance;

    final previousFlutterError = FlutterError.onError;
    FlutterError.onError = (details) {
      target.error('flutter', details.exceptionAsString(), details.stack);
      previousFlutterError?.call(details);
    };

    final previousPlatformError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      target.error('plataforma', error, stack);
      return previousPlatformError?.call(error, stack) ?? false;
    };

    final previousDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null && message.isNotEmpty) target.info('debug', message);
      previousDebugPrint(message, wrapWidth: wrapWidth);
    };

    String? lastPath;
    void onRoute() {
      try {
        final path = router.routerDelegate.currentConfiguration.uri.path;
        if (path != lastPath) {
          lastPath = path;
          target.info('tela', path);
        }
      } catch (_) {}
    }

    router.routerDelegate.addListener(onRoute);

    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        target.info('app', state.name);
        if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) target.flush();
      },
    );
  }

  @visibleForTesting
  static void reset() {
    _lifecycle?.dispose();
    _lifecycle = null;
    _installed = false;
  }
}
