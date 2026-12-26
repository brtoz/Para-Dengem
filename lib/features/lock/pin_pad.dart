import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/security/lock_store.dart';
import 'lock_controller.dart';

/// Başlık, hane göstergesi, ileti ve sayı tuşları. Küçük ekranda ve büyük yazıda kayar.
class PinLayout extends StatelessWidget {
  const PinLayout({
    super.key,
    this.header,
    required this.title,
    this.subtitle,
    required this.pin,
    required this.slots,
    required this.onChanged,
    this.message,
    this.messageIsError = true,
    this.enabled = true,
    this.sideKey,
    this.footer,
  });

  final Widget? header;
  final String title;
  final String? subtitle;
  final String pin;

  /// Gösterilen ve girilebilen en çok hane sayısı.
  final int slots;
  final ValueChanged<String> onChanged;
  final String? message;
  final bool messageIsError;
  final bool enabled;

  /// Sol alt köşedeki tuş (parmak izi).
  final Widget? sideKey;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget digit(int n) => PinKey(
          label: '$n',
          onPressed: enabled && pin.length < slots ? () => onChanged('$pin$n') : null,
          child: Text('$n', style: context.text.headlineSmall),
        );
    final secondary = context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Gap.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (header != null) ...[header!, const SizedBox(height: Gap.xl)],
              Semantics(
                header: true,
                child: Text(title,
                    style: context.text.titleMedium, textAlign: TextAlign.center),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: Gap.xs),
                Text(subtitle!, style: secondary, textAlign: TextAlign.center),
              ],
              const SizedBox(height: Gap.lg),
              Semantics(
                container: true,
                liveRegion: true,
                label: l.lockPinProgress(pin.length, slots),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < slots; i++)
                      Container(
                        width: 16,
                        height: 16,
                        margin: const EdgeInsets.symmetric(horizontal: Gap.sm),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < pin.length ? context.scheme.primary : null,
                          border: Border.all(
                              width: 1.5,
                              color: i < pin.length
                                  ? context.scheme.primary
                                  : context.colors.inputBorder),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.sm),
              // Sabit alan: ileti gelince tuşlar parmağın altından kaymasın.
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Center(
                  heightFactor: 1,
                  child: message == null
                      ? null
                      : Text(message!,
                          textAlign: TextAlign.center,
                          style: messageIsError
                              ? secondary.copyWith(color: context.scheme.error)
                              : secondary),
                ),
              ),
              const SizedBox(height: Gap.sm),
              for (final row in const [
                [1, 2, 3],
                [4, 5, 6],
                [7, 8, 9],
              ])
                _KeyRow([for (final n in row) digit(n)]),
              _KeyRow([
                sideKey ?? const SizedBox.square(dimension: PinKey.size),
                digit(0),
                PinKey(
                  label: l.lockBackspace,
                  flat: true,
                  onPressed: enabled && pin.isNotEmpty
                      ? () => onChanged(pin.substring(0, pin.length - 1))
                      : null,
                  child: const Icon(Icons.backspace_outlined),
                ),
              ]),
              ?footer,
            ],
          ),
        ),
      ),
    );
  }
}

class _KeyRow extends StatelessWidget {
  const _KeyRow(this.keys);
  final List<Widget> keys;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Gap.md),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: keys),
      );
}

/// Tooltip kullanmaz: kilit ekranının üzerinde Overlay yoktur.
class PinKey extends StatelessWidget {
  const PinKey(
      {super.key,
      required this.label,
      required this.onPressed,
      required this.child,
      this.flat = false});
  static const double size = 72;

  final String label;
  final VoidCallback? onPressed;
  final Widget child;
  final bool flat;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onPressed != null,
        label: label,
        onTap: onPressed,
        excludeSemantics: true,
        child: Opacity(
          opacity: onPressed == null ? .4 : 1,
          child: Material(
            color: flat ? Colors.transparent : context.scheme.surfaceContainerHighest,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox.square(dimension: size, child: Center(child: child)),
            ),
          ),
        ),
      );
}

/// Mevcut PIN'i sorar; hatalı deneme ve bekleme süresini gösterir.
class CurrentPinEntry extends ConsumerStatefulWidget {
  const CurrentPinEntry({
    super.key,
    this.header,
    required this.onSubmit,
    this.notice,
    this.sideKey,
    this.footer,
  });
  final Widget? header;

  /// PIN doğruysa `true` döner.
  final Future<bool> Function(String pin) onSubmit;

  /// Hata yokken gösterilen bilgi.
  final String? notice;
  final Widget? sideKey;
  final Widget? footer;

  @override
  ConsumerState<CurrentPinEntry> createState() => _CurrentPinEntryState();
}

class _CurrentPinEntryState extends ConsumerState<CurrentPinEntry> {
  Timer? _timer;
  String _pin = '';
  bool _busy = false;
  bool _failed = false;
  Duration _wait = Duration.zero;

  LockController get _lock => ref.read(lockProvider.notifier);

  @override
  void initState() {
    super.initState();
    _updateWait();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _updateWait() {
    _wait = _lock.waitRemaining();
    if (_wait == Duration.zero) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(
          const Duration(milliseconds: 500), (_) => setState(_updateWait));
    }
  }

  Future<void> _change(String pin) async {
    final length = ref.read(lockProvider).requireValue.config!.pinLength;
    setState(() {
      _pin = pin;
      _failed = false;
    });
    if (pin.length < length) return;
    setState(() => _busy = true);
    var ok = false;
    var failed = false;
    try {
      ok = await widget.onSubmit(pin);
    } on Exception {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = failed;
      if (!ok) _pin = '';
      _updateWait();
    });
  }

  String? _message(BuildContext context) {
    final l = context.l10n;
    if (_busy) return l.lockChecking;
    if (_wait > Duration.zero) {
      final s = (_wait.inMilliseconds / 1000).ceil();
      return l.lockWait('${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}');
    }
    if (_failed) return l.lockCheckError;
    final n = _lock.failedAttempts;
    if (_pin.isNotEmpty || n == 0) return widget.notice;
    return n < LockAttempts.limit ? l.lockWrongPin(LockAttempts.limit - n) : l.lockWrongPinAgain;
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(lockProvider).value?.config;
    final message = _message(context);
    return PinLayout(
      header: widget.header,
      title: context.l10n.lockEnterPin,
      pin: _pin,
      slots: config?.pinLength ?? LockStore.minPinLength,
      onChanged: _change,
      enabled: !_busy && _wait == Duration.zero,
      message: message,
      messageIsError: !_busy && message != widget.notice,
      sideKey: widget.sideKey,
      footer: widget.footer,
    );
  }
}
