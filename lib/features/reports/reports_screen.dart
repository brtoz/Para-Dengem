import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../core/date/local_date.dart';
import '../../core/money/money.dart';
import '../../data/db/tables.dart';
import '../../data/repositories/models.dart';
import 'advice_section.dart';
import 'charts.dart';

typedef _Range = ({YearMonth from, YearMonth to});

final _monthsProvider = StreamProvider.autoDispose.family<List<MonthTotals>, _Range>(
    (ref, r) => ref.watch(reportRepoProvider).watchMonths(r.from, r.to));

final _categoriesProvider = StreamProvider.autoDispose
    .family<List<CategoryTotal>, ({_Range range, CategoryKind kind})>((ref, a) =>
        ref.watch(reportRepoProvider).watchCategories(a.range.from, a.range.to, a.kind));

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key, this.month});

  /// Açılışta seçili ay; boşsa içinde bulunulan ay.
  final YearMonth? month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.repTitle)),
      body: AsyncView(
        value: ref.watch(hasAnyTxProvider),
        builder: (context, any) => any
            ? _Report(month)
            : EmptyState(
                icon: Icons.bar_chart,
                message: l.repNoData,
                actionLabel: l.navAddTransaction,
                onAction: () => context.push(Routes.txNew()),
              ),
      ),
    );
  }
}

class _Report extends ConsumerStatefulWidget {
  const _Report(this.month);
  final YearMonth? month;

  @override
  ConsumerState<_Report> createState() => _ReportState();
}

class _ReportState extends ConsumerState<_Report> {
  bool _yearly = false;

  /// Yıl görünümünde yalnızca yılı kullanılır; aya dönünce seçili ay kaybolmaz.
  late YearMonth _month = widget.month ?? ref.read(todayProvider).yearMonth;
  AsyncValue<List<MonthTotals>>? _last;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final year = (from: YearMonth(_month.year, 1), to: YearMonth(_month.year, 12));
    final period = _yearly ? year : (from: _month, to: _month);
    final chart = _yearly ? year : (from: _month.addMonths(-5), to: _month);

    var months = ref.watch(_monthsProvider(chart));
    // Dönem değişirken eski içerik kalır; ekran bir an boşalıp zıplamaz.
    if (months.isLoading && !months.hasValue && _last != null) months = _last!;
    _last = months;

    return ListView(
      padding: EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.xxl + MediaQuery.paddingOf(context).bottom),
      children: [
        _Switch(
          options: {false: l.repMonth, true: l.repYear},
          selected: _yearly,
          onChanged: (v) => setState(() => _yearly = v),
        ),
        const SizedBox(height: Gap.sm),
        if (_yearly)
          _YearSelector(
            year: _month.year,
            onChanged: (y) => setState(() => _month = YearMonth(y, _month.month)),
          )
        else
          MonthSelector(month: _month, onChanged: (m) => setState(() => _month = m)),
        const SizedBox(height: Gap.sm),
        AsyncView(
          value: months,
          builder: (context, list) {
            final inPeriod = _yearly ? list : [list.last];
            final income = inPeriod.fold(0, (s, m) => s + m.income);
            final expense = inPeriod.fold(0, (s, m) => s + m.expense);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (income == 0 && expense == 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Gap.xl),
                    child: Text(l.repEmptyPeriod,
                        textAlign: TextAlign.center,
                        style: context.text.bodyLarge!
                            .copyWith(color: context.colors.secondaryText)),
                  )
                else ...[
                  _Summary(income: income, expense: expense),
                  const SizedBox(height: Gap.sm),
                  _Categories(range: period),
                  if (!_yearly) AdviceSection(_month),
                ],
                if (list.any(_hasData)) ...[
                  const SizedBox(height: Gap.sm),
                  SectionHeader(_yearly ? l.repMonthByMonth : l.repLastSixMonths),
                  SectionCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        MonthBars(months: list),
                        const SizedBox(height: Gap.md),
                        for (final m in list) ...[const Divider(), _MonthRow(m)],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

bool _hasData(MonthTotals m) => m.income != 0 || m.expense != 0;

class _Switch<T extends Object> extends StatelessWidget {
  const _Switch({required this.options, required this.selected, required this.onChanged});
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: SegmentedButton<T>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(minimumSize: const Size(48, 48)),
          segments: [
            for (final MapEntry(:key, :value) in options.entries)
              ButtonSegment(value: key, label: Text(value)),
          ],
          selected: {selected},
          onSelectionChanged: (s) => onChanged(s.single),
        ),
      );
}

class _YearSelector extends StatelessWidget {
  const _YearSelector({required this.year, required this.onChanged});
  final int year;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: context.l10n.repPreviousYear,
            icon: const Icon(Icons.chevron_left),
            onPressed: () => onChanged(year - 1),
          ),
          Semantics(liveRegion: true, child: Text('$year', style: context.text.titleMedium)),
          IconButton(
            tooltip: context.l10n.repNextYear,
            icon: const Icon(Icons.chevron_right),
            onPressed: () => onChanged(year + 1),
          ),
        ],
      );
}

class _Summary extends StatelessWidget {
  const _Summary({required this.income, required this.expense});
  final int income;
  final int expense;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final label = context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.commonNet, style: label),
                AmountText(income - expense, style: context.text.displaySmall),
              ],
            ),
          ),
          const SizedBox(height: Gap.md),
          Wrap(
            spacing: Gap.xl,
            runSpacing: Gap.sm,
            children: [
              for (final (name, amount, kind) in [
                (l.commonIncome, income, TxKind.income),
                (l.commonExpense, expense, TxKind.expense),
              ])
                MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [Text(name, style: label), _SignedAmount(amount, kind)],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Yön ikonu + işaretli, renkli tutar.
class _SignedAmount extends StatelessWidget {
  const _SignedAmount(this.amount, this.kind, {this.style});
  final int amount;
  final TxKind kind;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final income = kind == TxKind.income;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(income ? AppIcons.income : AppIcons.expense,
            size: 16, color: income ? context.colors.income : context.colors.expense),
        const SizedBox(width: Gap.xs),
        Flexible(child: AmountText.tx(amount, kind, style: style)),
      ],
    );
  }
}

/// Büyük yazıda satır düzeni alt alta ve sola yaslı olur (§6.3).
bool _largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 22;

/// Solda ad, sağda değer; sığmazsa ya da büyük yazıda alt alta.
class _Spread extends StatelessWidget {
  const _Spread(this.children);
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _largeText(context)
      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: children)
      : Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Gap.md,
          children: children,
        );
}

class _MonthRow extends StatelessWidget {
  const _MonthRow(this.m);
  final MonthTotals m;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final secondary = context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);
    if (!_hasData(m)) {
      return MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Gap.md),
          child: _Spread([
              Text(m.month.label, style: context.text.bodyLarge),
              Text(l.repNoRecord, style: secondary),
            ],
          ),
        ),
      );
    }
    return Semantics(
      label: monthSpoken(l, m),
      container: true,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Gap.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Spread([
                Text(m.month.label, style: context.text.bodyLarge),
                Text.rich(TextSpan(children: [
                  TextSpan(text: '${l.commonNet} ', style: secondary),
                  TextSpan(text: Money.format(m.net), style: context.text.titleMedium),
                ])),
              ],
            ),
            const SizedBox(height: Gap.xs),
            _Spread([
                _SignedAmount(m.income, TxKind.income, style: context.text.bodyMedium),
                _SignedAmount(m.expense, TxKind.expense, style: context.text.bodyMedium),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Categories extends ConsumerStatefulWidget {
  const _Categories({required this.range});
  final _Range range;

  @override
  ConsumerState<_Categories> createState() => _CategoriesState();
}

class _CategoriesState extends ConsumerState<_Categories> {
  CategoryKind _kind = CategoryKind.expense;
  AsyncValue<List<CategoryTotal>>? _last;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final income = _kind == CategoryKind.income;
    var totals = ref.watch(_categoriesProvider((range: widget.range, kind: _kind)));
    if (totals.isLoading && !totals.hasValue && _last != null) totals = _last!;
    _last = totals;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(l.repByCategory),
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Switch(
                options: {
                  CategoryKind.expense: l.commonExpense,
                  CategoryKind.income: l.commonIncome,
                },
                selected: _kind,
                onChanged: (k) => setState(() => _kind = k),
              ),
              const SizedBox(height: Gap.xl),
              AsyncView(
                value: totals,
                builder: (context, list) => list.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: Gap.lg),
                        child: Text(income ? l.repNoIncome : l.repNoExpense,
                            textAlign: TextAlign.center,
                            style: context.text.bodyLarge!
                                .copyWith(color: context.colors.secondaryText)),
                      )
                    : _Distribution(totals: list, income: income),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Distribution extends StatelessWidget {
  const _Distribution({required this.totals, required this.income});
  final List<CategoryTotal> totals;
  final bool income;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final slices = pieSlices(totals);
    final colorOf = {
      for (final s in slices)
        for (final t in s.totals) t.category.id: s.color,
    };
    final sum = totals.fold(0, (s, t) => s + t.amount);
    String share(PieSlice s) => Money.percent(Money.perMille(s.amount, sum));
    final items = [
      for (final s in slices)
        l.repShare(s.isOther ? l.repOther : s.totals.single.category.name,
            Money.spoken(s.amount), share(s)),
    ].join('. ');
    final other = slices.last.isOther && slices.last.totals.length > 1 ? slices.last : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CategoryPie(
          slices: slices,
          semanticLabel: income ? l.repIncomeShares(items) : l.repExpenseShares(items),
        ),
        if (other != null) ...[
          const SizedBox(height: Gap.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.circle, size: 12, color: context.colors.named(other.color)),
              const SizedBox(width: Gap.sm),
              Flexible(
                child: Text(l.repOtherSlice(other.totals.length, share(other)),
                    style: context.text.bodyMedium),
              ),
            ],
          ),
        ],
        const SizedBox(height: Gap.md),
        for (final t in totals) ...[
          const Divider(),
          _CategoryRow(total: t, color: colorOf[t.category.id]!),
        ],
      ],
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.total, required this.color});
  final CategoryTotal total;

  /// Pastadaki dilimin rengi.
  final String color;

  @override
  Widget build(BuildContext context) {
    final percent = Money.percent(total.perMille);
    return Semantics(
      label: context.l10n.repShare(total.category.name, Money.spoken(total.amount), percent),
      container: true,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Gap.sm),
        child: Row(
          children: [
            IconBubble(icon: total.category.icon, color: color),
            const SizedBox(width: Gap.md),
            Expanded(
              child: _Spread([
                  Text(total.category.name, style: context.text.bodyLarge),
                  Column(
                    crossAxisAlignment: _largeText(context)
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AmountText(total.amount),
                      Text(percent,
                          style: context.text.bodyMedium!
                              .copyWith(color: context.colors.secondaryText)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
