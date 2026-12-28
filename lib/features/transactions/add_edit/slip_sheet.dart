import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/amount.dart';
import '../../../app/widgets/common.dart';
import '../../../core/date/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/text/slip_parser.dart';
import '../../../l10n/app_localizations.dart';

typedef SlipTotal = ({int kurus, LocalDate? date});

/// Yapıştırılan banka mesajı ya da dijital slipten toplam harcamayı seçtirir.
/// Metin yalnızca bu sayfa açıkken bellekte durur; kaydedilmez.
Future<SlipTotal?> showSlipSheet(BuildContext context) {
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<SlipTotal>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _SlipSheet(),
  );
}

class _SlipSheet extends ConsumerStatefulWidget {
  const _SlipSheet();
  @override
  ConsumerState<_SlipSheet> createState() => _SlipSheetState();
}

class _SlipSheetState extends ConsumerState<_SlipSheet> {
  final _text = TextEditingController();
  SlipResult _result = const SlipResult([]);
  Set<int> _picked = {};

  /// Kullanıcının elle verdiği kararlar; metin değişince kaybolmaz.
  final _choices = <(int, int, String), bool>{};
  bool _clipboardEmpty = false;

  int get _total => _picked.fold(0, (sum, i) => sum + _result.amounts[i].kurus);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _parse() => setState(() {
        _clipboardEmpty = false;
        _result = parseSlip(_text.text, today: ref.read(todayProvider));
        _picked = {
          for (final (i, a) in _result.amounts.indexed)
            if (_choices[_choiceKey(i, a)] ?? a.skip == null) i,
        };
      });

  static (int, int, String) _choiceKey(int i, SlipAmount a) => (i, a.kurus, a.excerpt);

  /// Var olan metnin altına ekler; mesajlar tek tek kopyalanıp toplanabilir.
  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final pasted = data?.text?.trim() ?? '';
    if (pasted.isEmpty) {
      setState(() => _clipboardEmpty = true);
      return;
    }
    FocusScope.of(context).unfocus();
    final old = _text.text.trimRight();
    _text.text = old.isEmpty ? pasted : '$old\n\n$pasted';
    _parse();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final secondary = context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);
    final amounts = _result.amounts;
    final total = _total;
    return Padding(
      padding: EdgeInsets.only(
          bottom: Gap.lg + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: Gap.screen,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(header: true, child: Text(l.slipTitle, style: context.text.titleLarge)),
                  const SizedBox(height: Gap.xs),
                  Text(l.slipInfo, style: secondary),
                  const SizedBox(height: Gap.lg),
                  TextField(
                    controller: _text,
                    decoration: InputDecoration(
                      labelText: l.slipMessage,
                      alignLabelWithHint: true,
                    ),
                    keyboardType: TextInputType.multiline,
                    minLines: 3,
                    maxLines: 5,
                    inputFormatters: [LengthLimitingTextInputFormatter(20000)],
                    onChanged: (_) => _parse(),
                  ),
                  const SizedBox(height: Gap.sm),
                  OutlinedButton.icon(
                    onPressed: _paste,
                    icon: const Icon(Icons.content_paste),
                    label: Text(l.slipPaste),
                  ),
                  if (_clipboardEmpty) ...[
                    const SizedBox(height: Gap.sm),
                    Semantics(
                        liveRegion: true, child: Text(l.slipClipboardEmpty, style: secondary)),
                  ],
                  if (amounts.isNotEmpty) ...[
                    const SizedBox(height: Gap.lg),
                    Text(l.slipFound, style: context.text.titleSmall),
                    Material(
                      type: MaterialType.transparency,
                      child: Column(
                        children: [
                          for (final (i, a) in amounts.indexed)
                            CheckboxListTile(
                              value: _picked.contains(i),
                              onChanged: (on) => setState(() {
                                _choices[_choiceKey(i, a)] = on!;
                                on ? _picked.add(i) : _picked.remove(i);
                              }),
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: EdgeInsets.zero,
                              title: AmountText(a.kurus),
                              subtitle: Text(
                                a.skip == null ? a.excerpt : '${_reason(l, a.skip!)} · ${a.excerpt}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (_text.text.trim().isNotEmpty && amounts.isEmpty) ...[
                    const SizedBox(height: Gap.lg),
                    Semantics(liveRegion: true, child: Text(l.slipNone, style: secondary)),
                  ],
                  if (_result.hasForeign) ...[
                    const SizedBox(height: Gap.sm),
                    Text(l.slipForeign, style: secondary),
                  ],
                  const SizedBox(height: Gap.md),
                ],
              ),
            ),
          ),
          if (amounts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.md),
              child: Semantics(
                liveRegion: true,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(l.slipTotal(_picked.length), style: context.text.bodyLarge),
                    AmountText(total, style: context.text.titleLarge),
                  ],
                ),
              ),
            ),
          Padding(
            padding: Gap.screen,
            child: FilledButton(
              onPressed: total > 0 && total <= Money.max
                  ? () => Navigator.pop(context, (kurus: total, date: _result.date))
                  : null,
              child: Text(l.slipApply),
            ),
          ),
        ],
      ),
    );
  }

  static String _reason(L10n l, SlipSkip skip) => switch (skip) {
        SlipSkip.balance => l.slipSkipBalance,
        SlipSkip.points => l.slipSkipPoints,
        SlipSkip.tax => l.slipSkipTax,
        SlipSkip.discount => l.slipSkipDiscount,
        SlipSkip.refund => l.slipSkipRefund,
        SlipSkip.incoming => l.slipSkipIncoming,
        SlipSkip.password => l.slipSkipPassword,
        SlipSkip.notSpent => l.slipSkipNotSpent,
        SlipSkip.installment => l.slipSkipInstallment,
        SlipSkip.partOfTotal => l.slipSkipPart,
        SlipSkip.repeated => l.slipSkipRepeated,
      };
}
