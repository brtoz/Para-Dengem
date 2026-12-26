import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../data/vault/vault.dart';
import '../lock/lock_controller.dart';
import 'restore_flow.dart';

/// "Veriler açılamadı, yedekten geri yükle" (§5). Router dışında gösterilir.
class RecoveryScreen extends ConsumerStatefulWidget {
  const RecoveryScreen({super.key, required this.error});
  final Object error;

  @override
  ConsumerState<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends ConsumerState<RecoveryScreen> with WidgetsBindingObserver {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Bu ekranın Navigator'ı geri tuşuna bağlı değildir; açık iletişim kutusunu kapatır.
  @override
  Future<bool> didPopRoute() => Navigator.of(context).maybePop();

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await action();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _retry() async {
    final messenger = ScaffoldMessenger.of(context);
    final message = context.l10n.recoverStillFails;
    final container = ProviderScope.containerOf(context, listen: false)
      ..invalidate(databaseProvider);
    try {
      await container.read(databaseProvider.future);
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _wipe() async {
    final messenger = ScaffoldMessenger.of(context);
    final message = context.l10n.recoverWipeError;
    final database = ref.read(databaseProvider.notifier);
    final lock = ref.read(lockProvider.notifier);
    final ok = await showDialog<bool>(context: context, builder: (_) => const _WipeDialog());
    if (ok != true) return;
    try {
      await database.wipe();
      await lock.disable();
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final reason = switch (widget.error) {
      VaultException(error: VaultError.keyMissing) => l.recoverKeyMissing,
      VaultException(error: VaultError.cannotOpen) => l.recoverCannotOpen,
      _ => l.recoverUnknown,
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Gap.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(AppIcons.warning, size: 48, color: context.colors.warning),
                  const SizedBox(height: Gap.lg),
                  Semantics(
                    header: true,
                    child: Text(l.recoverTitle,
                        style: context.text.headlineSmall, textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: Gap.sm),
                  Text(reason, style: context.text.bodyLarge, textAlign: TextAlign.center),
                  const SizedBox(height: Gap.xl),
                  FilledButton(
                    onPressed: _busy ? null : () => _run(() => restoreFromBackup(context)),
                    child: Text(l.recoverRestore),
                  ),
                  const SizedBox(height: Gap.sm),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _run(_retry),
                    child: Text(l.recoverRetry),
                  ),
                  const SizedBox(height: Gap.xxl),
                  Text(l.recoverWipeHint,
                      style: context.text.bodyMedium!
                          .copyWith(color: context.colors.secondaryText),
                      textAlign: TextAlign.center),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: context.scheme.error),
                    onPressed: _busy ? null : () => _run(_wipe),
                    child: Text(l.recoverWipe),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WipeDialog extends StatefulWidget {
  const _WipeDialog();
  @override
  State<_WipeDialog> createState() => _WipeDialogState();
}

class _WipeDialogState extends State<_WipeDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(l.recoverWipeTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l.recoverWipeMessage),
          const SizedBox(height: Gap.md),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(l.recoverWipeUnderstood, style: context.text.bodyMedium),
            value: _understood,
            onChanged: (v) => setState(() => _understood = v!),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: context.scheme.error, foregroundColor: context.scheme.onError),
          onPressed: _understood ? () => Navigator.pop(context, true) : null,
          child: Text(l.recoverWipeConfirm),
        ),
      ],
    );
  }
}
