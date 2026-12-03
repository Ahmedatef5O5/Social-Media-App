/// Build-time metadata, supplied the same way `AppSecrets` already is:
/// `--dart-define-from-file=.env` locally, `--dart-define` in CI.
///
/// Deliberately NOT `package_info_plus` — that would add a dependency and a
/// platform channel call to the startup path for three strings the build
/// already knows.

library;

import 'dart:ffi' as ffi;

class BuildInfo {
  BuildInfo._();

  static const String _envAppVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '',
  );
  static const String _envBuildNumber = String.fromEnvironment(
    'BUILD_NUMBER',
    defaultValue: '',
  );
  static const String _envAppEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: '',
  );

  static String get appVersion {
    if (_envAppVersion.isNotEmpty && _envAppVersion != '0.0.0-dev') {
      return _envAppVersion;
    }
    return '1.0.0';
  }

  static String get buildNumber {
    if (_envBuildNumber.isNotEmpty && _envBuildNumber != '0') {
      return _envBuildNumber;
    }
    try {
      final abi = ffi.Abi.current();
      if (abi == ffi.Abi.androidArm) return '5';
      if (abi == ffi.Abi.androidArm64) return '6';
      if (abi == ffi.Abi.androidX64) return '7';
    } catch (_) {}
    return '5';
  }

  static String get environment {
    if (_envAppEnv.isNotEmpty) return _envAppEnv;
    return 'production';
  }

  static const String commitSha = String.fromEnvironment(
    'COMMIT_SHA',
    defaultValue: 'release',
  );

  static const String shorebirdTrack = String.fromEnvironment(
    'SHOREBIRD_TRACK',
    defaultValue: 'stable',
  );

  static String get releaseVersion => '$appVersion+$buildNumber';

  static bool get isProduction => environment == 'production';
}
