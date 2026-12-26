import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/security/biometrics.dart';
import 'lock_controller.dart';
import 'lock_gate.dart';
import 'pin_pad.dart';

/// Biyometrik istem kendiliğinden açılır; vazgeçilirse PIN klavyesi kalır (US-13).
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> with WidgetsBindingObserver {
  bool _available = false;
  bool _prompting = false;
  bool _unavailable = false;
  bool _help = false;

  /// Öne gelince istem açılsın mı? İstemin kendisi uygulamayı arka plana attıysa
  /// hayır; yoksa vazgeçen kullanıcı sonsuz döngüye girer.
  bool _promptOnResume = false;
  bool _away = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final now = WidgetsBinding.instance.lifecycleState;
    if (now == null || now == AppLifecycleState.resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _prompt());
    } else {
      _away = _promptOnResume = true;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) {
      // Dönüşte `hidden` bir kez daha gelir; karar yalnızca ayrılırken verilir.
      if (!_away) _promptOnResume = !_prompting;
      _away = true;
    } else if (state == AppLifecycleState.resumed) {
      _away = false;
      if (_promptOnResume) _prompt();
      _promptOnResume = false;
    }
  }

  Future<void> _prompt() async {
    if (!mounted || _prompting) return;
    if (ref.read(lockProvider).value?.config?.biometrics != true) return;
    _prompting = true;
    try {
      final available = await ref.read(biometricsProvider).available();
      if (!mounted) return;
      setState(() => _available = available);
      if (!available) return;
      final l = context.l10n;
      final result = await ref.read(lockProvider.notifier).unlockWithBiometrics(
          title: l.lockBiometricTitle, reason: l.lockBiometricReason, cancel: l.lockUsePin);
      if (mounted) setState(() => _unavailable = result == BiometricResult.unavailable);
    } on Exception {
      if (mounted) setState(() => _unavailable = true);
    } finally {
      _prompting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return LockSurface(
      child: CurrentPinEntry(
        header: const LockBrand(),
        onSubmit: ref.read(lockProvider.notifier).unlock,
        notice: _unavailable ? l.lockBiometricUnavailable : null,
        sideKey: _available
            ? PinKey(
                label: l.lockUseBiometrics,
                flat: true,
                onPressed: _prompt,
                child: Icon(Icons.fingerprint, size: 32, color: context.scheme.primary),
              )
            : null,
        footer: Column(
          children: [
            TextButton(
              onPressed: () => setState(() => _help = !_help),
              child: Text(l.lockForgot),
            ),
            if (_help)
              Semantics(
                liveRegion: true,
                child: Text(l.lockForgotHelp,
                    style: context.text.bodyMedium, textAlign: TextAlign.center),
              ),
          ],
        ),
      ),
    );
  }
}
