import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/amount.dart';
import '../../../app/widgets/common.dart';
import '../../../core/date/local_date.dart';
import '../../../core/money/money.dart';
import '../../../data/db/tables.dart';
import '../../../data/repositories/models.dart';
import '../../../l10n/app_localizations.dart';

extension TxFilterEdit on TxFilter {
  /// Boşaltılabilen alanlar ikili olarak verilir: `range: (null, null)` tarihi kaldırır.
  TxFilter edit({
    String? text,
    Set<TxKind>? kinds,
    Set<String>? categoryIds,
    Set<String>? accountIds,
    (LocalDate?, LocalDate?)? range,
    (int?, int?)? amounts,
  }) {
    final (from, to) = range ?? (this.from, this.to);
    final (min, max) = amounts ?? (minAmount, maxAmount);
    return TxFilter(
      text: text ?? this.text,
      kinds: kinds ?? this.kinds,
      categoryIds: categoryIds ?? this.categoryIds,
      accountIds: accountIds ?? this.accountIds,
      from: from,
      to: to,
      minAmount: min,
      maxAmount: max,
    );
  }

  bool get hasRange => from != null || to != null;
  bool get hasAmounts => minAmount != null || maxAmount != null;

  int get activeCount =>
      kinds.length +
      categoryIds.length +
      accountIds.length +
      (hasRange ? 1 : 0) +
      (hasAmounts ? 1 : 0);
}

String txKindLabel(L10n l, TxKind k) => switch (k) {
      TxKind.income => l.commonIncome,
      TxKind.expense => l.commonExpense,
      TxKind.transfer => l.commonTransfer,
    };

/// Uygulanan filtreyi döner; kapatılırsa `null`.
Future<TxFilter?> showTxFilterSheet(BuildContext context, TxFilter current) =>
    showModalBottomSheet<TxFilter>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      builder: (_) => _FilterSheet(current),
    );

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet(this.initial);
  final TxFilter initial;

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late TxFilter _f = widget.initial;
  late final _min = TextEditingController(text: amountFieldText(_f.minAmount ?? 0));
  late final _max = TextEditingController(text: amountFieldText(_f.maxAmount ?? 0));

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  /// Boş ya da 0 "sınır yok" demektir.
  static int? _bound(TextEditingController c) => switch (Money.parse(c.text)) {
        null || 0 => null,
        final v => v,
      };

  bool get _amountsValid {
    final min = _bound(_min), max = _bound(_max);
    return min == null || max == null || min <= max;
  }

  static Set<T> _toggle<T>(Set<T> set, T v) => set.contains(v) ? ({...set}..remove(v)) : {...set, v};

  void _toggleKind(TxKind k) {
    final kinds = _toggle(_f.kinds, k);
    // Görünmeyen bir türün kategorisi seçili kalırsa sonuç nedensiz boş çıkar.
    final hidden = {
      for (final c in CategoryKind.values)
        if (!_showsCategories(kinds, c))
          for (final e in ref.read(allCategoriesProvider(c)).value ?? const []) e.id,
    };
    setState(() =>
        _f = _f.edit(kinds: kinds, categoryIds: _f.categoryIds.difference(hidden)));
  }

  static bool _showsCategories(Set<TxKind> kinds, CategoryKind c) =>
      kinds.isEmpty || kinds.any((k) => k.name == c.name);

  Future<void> _pickDate({required bool start}) async {
    final picked = await pickDate(
      context,
      initial: (start ? _f.from : _f.to) ?? _f.from ?? _f.to ?? ref.read(todayProvider),
      first: start ? null : _f.from,
      last: start ? _f.to : null,
    );
    if (picked == null || !mounted) return;
    setState(() => _f = _f.edit(range: start ? (picked, _f.to) : (_f.from, picked)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final accounts = ref.watch(allBalancesProvider).value ?? const [];
    String name(String name, bool archived) => archived ? l.txListArchived(name) : name;

    Widget chips(List<Widget> children) =>
        Wrap(spacing: Gap.sm, runSpacing: Gap.xs, children: children);

    Widget date({required bool start}) {
      final value = start ? _f.from : _f.to;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.calendar_today_outlined),
        title: Text(start ? l.txListFrom : l.txListTo),
        subtitle: Text(value?.long ?? l.txListAnyDate),
        trailing: value == null
            ? null
            : IconButton(
                tooltip: start ? l.txListClearFrom : l.txListClearTo,
                icon: const Icon(Icons.close),
                onPressed: () => setState(
                    () => _f = _f.edit(range: start ? (null, _f.to) : (_f.from, null))),
              ),
        onTap: () => _pickDate(start: start),
      );
    }

    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: Gap.screen,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                      header: true, child: Text(l.txListFilter, style: context.text.titleLarge)),
                  SectionHeader(l.txListKind),
                  chips([
                    for (final k in const [TxKind.expense, TxKind.income, TxKind.transfer])
                      FilterChip(
                        label: Text(txKindLabel(l, k)),
                        selected: _f.kinds.contains(k),
                        onSelected: (_) => _toggleKind(k),
                      ),
                  ]),
                  SectionHeader(l.txListDateRange),
                  Text(l.txListRangeHint, style: context.text.bodySmall),
                  date(start: true),
                  date(start: false),
                  SectionHeader(l.commonAmount),
                  AmountField(
                    controller: _min,
                    label: l.txListMin,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: Gap.md),
                  AmountField(
                    controller: _max,
                    label: l.txListMax,
                    errorText: _amountsValid ? null : l.txListAmountOrder,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                  ),
                  for (final (kind, title) in [
                    (CategoryKind.expense, l.txListExpenseCategories),
                    (CategoryKind.income, l.txListIncomeCategories),
                  ])
                    if (_showsCategories(_f.kinds, kind)) ...[
                      SectionHeader(title),
                      chips([
                        for (final c in ref.watch(allCategoriesProvider(kind)).value ?? const [])
                          FilterChip(
                            label: Text(name(c.name, c.isArchived)),
                            selected: _f.categoryIds.contains(c.id),
                            onSelected: (_) => setState(() =>
                                _f = _f.edit(categoryIds: _toggle(_f.categoryIds, c.id))),
                          ),
                      ]),
                    ],
                  if (accounts.isNotEmpty) ...[
                    SectionHeader(l.txListAccounts),
                    chips([
                      for (final a in accounts.map((b) => b.account))
                        FilterChip(
                          label: Text(name(a.name, a.isArchived)),
                          selected: _f.accountIds.contains(a.id),
                          onSelected: (_) => setState(
                              () => _f = _f.edit(accountIds: _toggle(_f.accountIds, a.id))),
                        ),
                    ]),
                  ],
                  const SizedBox(height: Gap.lg),
                ],
              ),
            ),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(Gap.lg),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => setState(() {
                      _f = TxFilter(text: _f.text);
                      _min.clear();
                      _max.clear();
                    }),
                    child: Text(l.txListClear),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: FilledButton(
                    onPressed: _amountsValid
                        ? () => Navigator.pop(
                            context, _f.edit(amounts: (_bound(_min), _bound(_max))))
                        : null,
                    child: Text(l.txListApply),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
