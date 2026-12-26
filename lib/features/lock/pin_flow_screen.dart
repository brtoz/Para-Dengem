import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/security/lock_store.dart';
import 'lock_controller.dart';
import 'pin_pad.dart';

enum PinFlow { enable, change, disable }

enum _Step { current, choose, repeat }

/// PIN belirleme, değiştirme ve kilidi kapatma. Tamamlanınca `true` ile kapanır.
class PinFlowScreen extends ConsumerStatefulWidget {
  const PinFlowScreen({super.key, required this.flow});
  final PinFlow flow;

  static Future<bool> open(BuildContext context, PinFlow flow) async =>
      await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => PinFlowScreen(flow: flow))) ??
      false;

  @override
  ConsumerState<PinFlowScreen> createState() => _PinFlowScreenState();
}

class _PinFlowScreenState extends ConsumerState<PinFlowScreen> {
  late _Step _step = widget.flow == PinFlow.enable ? _Step.choose : _Step.current;
  String _pin = '';
  String _first = '';
  String? _error;
  bool _busy = false;

  LockController get _lock => ref.read(lockProvider.notifier);

  Future<bool> _checkCurrent(String pin) async {
    if (!await _lock.checkPin(pin)) return false;
    if (widget.flow == PinFlow.disable) {
      await _lock.disable();
      if (mounted) Navigator.pop(context, true);
    } else if (mounted) {
      setState(() => _step = _Step.choose);
    }
    return true;
  }

  void _next() => setState(() {
        _first = _pin;
        _pin = '';
        _error = null;
        _step = _Step.repeat;
      });

  Future<void> _repeat(String pin) async {
    setState(() {
      _pin = pin;
      _error = null;
    });
    if (pin.length < _first.length) return;
    if (pin != _first) {
      setState(() {
        _pin = '';
        _first = '';
        _error = context.l10n.lockPinMismatch;
        _step = _Step.choose;
      });
      return;
    }
    setState(() => _busy = true);
    try {
      await _lock.setPin(pin);
      if (mounted) Navigator.pop(context, true);
    } on Exception {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _pin = '';
        _error = context.l10n.lockSaveError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(switch (widget.flow) {
            PinFlow.enable => l.lockSetPin,
            PinFlow.change => l.lockChangePin,
            PinFlow.disable => l.lockDisable,
          }),
        ),
        body: SafeArea(
          child: switch (_step) {
            _Step.current => CurrentPinEntry(onSubmit: _checkCurrent),
            _Step.choose => PinLayout(
                title: l.lockChoosePin,
                subtitle: l.lockPinLengthHint,
                pin: _pin,
                slots: LockStore.maxPinLength,
                message: _error,
                onChanged: (p) => setState(() {
                  _pin = p;
                  _error = null;
                }),
                footer: Padding(
                  padding: const EdgeInsets.only(top: Gap.sm),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _pin.length >= LockStore.minPinLength ? _next : null,
                      child: Text(l.commonContinue),
                    ),
                  ),
                ),
              ),
            _Step.repeat => PinLayout(
                title: l.lockRepeatPin,
                pin: _pin,
                slots: _first.length,
                enabled: !_busy,
                message: _busy ? l.lockSaving : _error,
                messageIsError: !_busy,
                onChanged: _repeat,
              ),
          },
        ),
      ),
    );
  }
}
