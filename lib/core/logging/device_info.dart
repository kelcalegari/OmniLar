import 'package:flutter/foundation.dart';

import 'device_info_stub.dart'
    if (dart.library.js_interop) 'device_info_web.dart'
    if (dart.library.io) 'device_info_io.dart'
    as impl;

/// Aparelho e build, para o chamado de suporte saber onde o problema aconteceu.
class DeviceInfo {
  DeviceInfo._();

  /// Commit do build (a CI passa `--dart-define=BUILD_SHA=...`). O pubspec fica
  /// sempre em 1.0.0+1, então é o commit que diferencia uma versão da outra.
  static const buildSha = String.fromEnvironment('BUILD_SHA');

  static String get appBuild {
    final sha = buildSha.isEmpty ? 'local' : buildSha.substring(0, buildSha.length < 10 ? buildSha.length : 10);
    return '${kReleaseMode ? 'release' : 'debug'} $sha';
  }

  /// web, android, ios, windows...
  static String get platform => kIsWeb ? 'web' : defaultTargetPlatform.name;

  /// Sistema e versão (ou navegador, na web), no máximo 200 caracteres.
  static String get device {
    final text = impl.describeDevice();
    return text.length > 200 ? text.substring(0, 200) : text;
  }
}
