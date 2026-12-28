import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/security/biometrics.dart';
import '../../core/security/lock_store.dart';
import '../lock/lock_controller.dart';
import '../lock/pin_flow_screen.dart';

final _biometricsAvailableProvider =
    FutureProvider.autoDispose((ref) => ref.watch(biometricsProvider).available());

/// Uygulama kilidi ve ekran gizliliği (US-13).
class SecurityScreen extends ConsumerStatefulWidget {
  const SecurityScreen({super.key});

  @override
  ConsumerState<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends ConsumerState<SecurityScreen> {
  bool _busy = false;

  LockController get _lock => ref.read(lockProvider.notifier);

  Future<void> _flow(PinFlow flow, String done) async {
    if (await PinFlowScreen.open(context, flow) && mounted) showMessage(context, done);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on Exception {
      if (mounted) showMessage(context, context.l10n.lockSaveError);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _setBiometrics(bool on) => _run(() async {
        if (!on) return _lock.disableBiometrics();
        final l = context.l10n;
        final result = await _lock.enableBiometrics(
            title: l.lockBiometricTitle, reason: l.lockBiometricReason, cancel: l.commonCancel);
        if (result == BiometricResult.unavailable && mounted) {
          showMessage(context, l.lockBiometricNotNow);
        }
      });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final config = ref.watch(lockProvider).value?.config;
    final secure = ref.watch(settingsProvider).value?.secureScreen ?? false;
    final biometrics = ref.watch(_biometricsAvailableProvider).value ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(l.lockTitle)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xxl + MediaQuery.paddingOf(context).bottom),
        children: [
          SectionCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(l.lockEnable),
                  subtitle: Text(l.lockEnableHint),
                  value: config != null,
                  onChanged: (on) => on
                      ? _flow(PinFlow.enable, l.lockEnabledMessage)
                      : _flow(PinFlow.disable, l.lockDisabledMessage),
                ),
                if (config != null) ...[
                  const Divider(indent: Gap.lg),
                  ListTile(
                    title: Text(l.lockChangePin),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _flow(PinFlow.change, l.lockPinChangedMessage),
                  ),
                  if (biometrics) ...[
                    const Divider(indent: Gap.lg),
                    SwitchListTile(
                      title: Text(l.lockBiometrics),
                      subtitle: Text(l.lockBiometricsHint),
                      value: config.biometrics,
                      onChanged: _busy ? null : _setBiometrics,
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: Gap.md),
          _Recovery(onBackup: () => context.push(Routes.backup)),
          if (config != null) ...[
            SectionHeader(l.lockTimeoutTitle),
            SectionCard(
              padding: const EdgeInsets.symmetric(vertical: Gap.xs),
              child: RadioGroup<LockTimeout>(
                groupValue: config.timeout,
                onChanged: (t) => _run(() => _lock.setTimeout(t!)),
                child: Column(
                  children: [
                    for (final t in LockTimeout.values)
                      RadioListTile(
                        value: t,
                        title: Text(t == LockTimeout.immediate
                            ? l.lockTimeoutNow
                            : l.lockTimeoutMinutes(t.duration.inMinutes)),
                      ),
                  ],
                ),
              ),
            ),
          ],
          SectionHeader(l.lockScreenSection),
          SectionCard(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              title: Text(l.lockSecureScreen),
              subtitle: Text(l.lockSecureScreenHint),
              value: secure,
              onChanged: (v) =>
                  _run(() => ref.read(settingsRepoProvider).setSecureScreen(v)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Unutulan PIN'in sonucu, kilit açılmadan önce de görünür.
class _Recovery extends StatelessWidget {
  const _Recovery({required this.onBackup});
  final VoidCallback onBackup;

  @override
  Widget build(BuildContext context) => SectionCard(
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, Gap.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, color: context.colors.secondaryText),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.l10n.lockForgetWarning, style: context.text.bodyMedium),
                  TextButton(
                    style: TextButton.styleFrom(
                        padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                    onPressed: onBackup,
                    child: Text(context.l10n.lockGoToBackup),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}
