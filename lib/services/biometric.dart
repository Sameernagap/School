import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

enum BioResult { ok, cancelled, lockedOut, unavailable }

/// Fingerprint / face unlock with the phone's own prompt (the phone PIN or pattern also works).
class Biometric {
  Biometric._();

  static final LocalAuthentication _auth = LocalAuthentication();

  static bool _running = false;
  static DateTime? _closedAt;

  /// True while the phone's prompt is open, and for a moment after it closes (the app goes to the
  /// background behind the prompt, so this tells the lock not to count that as leaving the app).
  static bool get busy =>
      _running || (_closedAt != null && DateTime.now().difference(_closedAt!) < const Duration(seconds: 2));

  /// True when the phone has a fingerprint or face saved in its settings.
  static Future<bool> available() async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      if (!await _auth.canCheckBiometrics) return false;
      final enrolled = await _auth.getAvailableBiometrics();
      return enrolled.isNotEmpty;
    } catch (error) {
      debugPrint('Biometric check failed: $error');
      return false;
    }
  }

  static Future<BioResult> authenticate(String reason) async {
    if (_running) return BioResult.cancelled;
    _running = true;
    try {
      final ok = await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
      return ok ? BioResult.ok : BioResult.cancelled;
    } on LocalAuthException catch (error) {
      if (error.code == LocalAuthExceptionCode.temporaryLockout ||
          error.code == LocalAuthExceptionCode.biometricLockout) {
        return BioResult.lockedOut;
      }
      if (error.code == LocalAuthExceptionCode.noBiometricHardware) return BioResult.unavailable;
      debugPrint('Biometric prompt closed: ${error.code}');
      return BioResult.cancelled;
    } on PlatformException catch (error) {
      debugPrint('Biometric prompt failed: $error');
      return BioResult.unavailable;
    } finally {
      _running = false;
      _closedAt = DateTime.now();
    }
  }
}
