import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../data/backup/backup_service.dart';
import '../../data/backup/sealed_box.dart';
import '../../l10n/app_localizations.dart';

String backupErrorText(L10n l, BackupError e) => switch (e) {
      BackupError.notABackup => l.backupErrNotABackup,
      BackupError.wrongPasswordOrCorrupt => l.backupErrWrongPassword,
      BackupError.newerVersion => l.backupErrNewerVersion,
    };

/// Yeni yedek için parola belirletir; hazırlanan yedeği döndürür.
class CreateBackupDialog extends StatefulWidget {
  const CreateBackupDialog({super.key, required this.create});
  final Future<Uint8List> Function(String password) create;

  @override
  State<CreateBackupDialog> createState() => _CreateBackupDialogState();
}

class _CreateBackupDialogState extends State<CreateBackupDialog> {
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  String? _passwordError, _repeatError, _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final l = context.l10n;
    final short = _password.text.length < BackupService.minPasswordLength;
    setState(() {
      _error = null;
      _passwordError =
          short ? l.backupPasswordTooShort(BackupService.minPasswordLength) : null;
      _repeatError =
          !short && _repeat.text != _password.text ? l.backupPasswordMismatch : null;
      _busy = _passwordError == null && _repeatError == null;
    });
    if (!_busy) return;
    try {
      final data = await widget.create(_password.text);
      if (mounted) Navigator.pop(context, data);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l.backupCreateError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return _BusyDialog(
      title: l.backupCreate,
      busyLabel: _busy ? l.backupPreparing : null,
      error: _error,
      submitLabel: l.backupCreateSubmit,
      onSubmit: _submit,
      children: [
        Text(l.backupPasswordWarning, style: context.text.bodyMedium),
        const SizedBox(height: Gap.lg),
        PasswordField(
          controller: _password,
          label: l.backupPassword,
          helper: l.backupPasswordTooShort(BackupService.minPasswordLength),
          error: _passwordError,
          enabled: !_busy,
          autofocus: true,
        ),
        const SizedBox(height: Gap.md),
        PasswordField(
          controller: _repeat,
          label: l.backupPasswordRepeat,
          error: _repeatError,
          enabled: !_busy,
          onSubmitted: _submit,
        ),
      ],
    );
  }
}

/// Yedeğin parolasını sorar ve doğrular; doğrulanan yedeği döndürür.
class OpenBackupDialog extends StatefulWidget {
  const OpenBackupDialog({super.key, required this.verify});
  final Future<OpenedBackup> Function(String password) verify;

  @override
  State<OpenBackupDialog> createState() => _OpenBackupDialogState();
}

class _OpenBackupDialogState extends State<OpenBackupDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final l = context.l10n;
    if (_password.text.isEmpty) {
      setState(() => _error = l.backupPasswordRequired);
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final opened = await widget.verify(_password.text);
      if (mounted) {
        Navigator.pop(context, opened);
      } else {
        opened.discard();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is BackupException ? backupErrorText(l, e.error) : l.backupReadError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return _BusyDialog(
      title: l.backupPasswordTitle,
      busyLabel: _busy ? l.backupVerifying : null,
      submitLabel: l.commonContinue,
      onSubmit: _submit,
      children: [
        Text(l.backupPasswordPrompt, style: context.text.bodyMedium),
        const SizedBox(height: Gap.lg),
        PasswordField(
          controller: _password,
          label: l.backupPassword,
          error: _error,
          enabled: !_busy,
          autofocus: true,
          onSubmitted: _submit,
        ),
      ],
    );
  }
}

/// İş sürerken kapatılamayan iletişim kutusu.
class _BusyDialog extends StatelessWidget {
  const _BusyDialog({
    required this.title,
    required this.children,
    required this.busyLabel,
    required this.submitLabel,
    required this.onSubmit,
    this.error,
  });
  final String title;
  final List<Widget> children;
  final String? busyLabel;
  final String submitLabel;
  final VoidCallback onSubmit;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final busy = busyLabel != null;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...children,
            if (busy || error != null) ...[
              const SizedBox(height: Gap.lg),
              Semantics(
                liveRegion: true,
                child: Text(busyLabel ?? error!,
                    style: context.text.bodyMedium!
                        .copyWith(color: busy ? null : context.scheme.error)),
              ),
            ],
            if (busy) ...[
              const SizedBox(height: Gap.sm),
              const LinearProgressIndicator(),
            ],
          ],
        ),
        actions: [
          TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(context.l10n.commonCancel)),
          FilledButton(onPressed: busy ? null : onSubmit, child: Text(submitLabel)),
        ],
      ),
    );
  }
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.helper,
    this.error,
    this.enabled = true,
    this.autofocus = false,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String label;
  final String? helper;
  final String? error;
  final bool enabled;
  final bool autofocus;

  /// Verilmezse klavye sonraki alana geçer.
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        enabled: widget.enabled,
        autofocus: widget.autofocus,
        obscureText: !_visible,
        enableSuggestions: false,
        autocorrect: false,
        keyboardType: TextInputType.visiblePassword,
        textInputAction:
            widget.onSubmitted == null ? TextInputAction.next : TextInputAction.done,
        onSubmitted: widget.onSubmitted == null ? null : (_) => widget.onSubmitted!(),
        decoration: InputDecoration(
          labelText: widget.label,
          helperText: widget.helper,
          errorText: widget.error,
          suffixIcon: IconButton(
            tooltip: _visible ? context.l10n.backupHidePassword : context.l10n.backupShowPassword,
            icon: Icon(_visible ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => setState(() => _visible = !_visible),
          ),
        ),
      );
}
