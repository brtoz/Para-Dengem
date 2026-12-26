import 'package:local_auth/local_auth.dart';
// Türkçe istem metinleri yalnızca bu pakette; local_auth onu zaten getirir.
// ignore: depend_on_referenced_packages
import 'package:local_auth_android/local_auth_android.dart';

enum BiometricResult {
  success,

  /// Kullanıcı ya da sistem istemi kapattı.
  cancelled,

  /// Kayıtlı parmak izi/yüz yok, donanım meşgul ya da sistem geçici olarak kapattı.
  unavailable,
}

abstract interface class Biometrics {
  /// Cihazda kayıtlı bir parmak izi ya da yüz var mı?
  Future<bool> available();
  Future<BiometricResult> authenticate(
      {required String title, required String reason, required String cancel});
}

class DeviceBiometrics implements Biometrics {
  DeviceBiometrics();
  final _auth = LocalAuthentication();

  @override
  Future<bool> available() async {
    try {
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } on Exception {
      return false;
    }
  }

  @override
  Future<BiometricResult> authenticate(
      {required String title, required String reason, required String cancel}) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        authMessages: [
          AndroidAuthMessages(signInTitle: title, signInHint: '', cancelButton: cancel),
        ],
        // Yedek yol uygulamanın kendi PIN'idir, telefonunki değil.
        biometricOnly: true,
        sensitiveTransaction: false,
      );
      return ok ? BiometricResult.success : BiometricResult.cancelled;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.userRequestedFallback ||
        LocalAuthExceptionCode.authInProgress ||
        LocalAuthExceptionCode.timeout =>
          BiometricResult.cancelled,
        _ => BiometricResult.unavailable,
      };
    } on Exception {
      return BiometricResult.unavailable;
    }
  }
}
