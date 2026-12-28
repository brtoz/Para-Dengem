import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers.dart';
import '../../../app/router.dart';
import '../../../app/theme/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/amount.dart';
import '../../../app/widgets/common.dart';
import '../../../app/widgets/tx_tile.dart';
import '../../../core/date/local_date.dart';
import '../../../core/money/money.dart';
import '../../../data/db/tables.dart';
import '../../../data/repositories/models.dart';
import 'filter_sheet.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  static const _firstPage = 200;

  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;

  /// `null`: içinde bulunulan ay.
  YearMonth? _month;
  var _filter = const TxFilter();
  var _limit = _firstPage;

  /// Yeni sorgu gelene kadar ekranda kalan son sonuç; liste yanıp sönmesin diye.
  List<TxView>? _rows;
  var _items = const <_Item>[];
  var _hasMore = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _query(VoidCallback change) {
    setState(() {
      change();
      _limit = _firstPage;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => _applySearch(text));
  }

  void _applySearch(String text) {
    _debounce?.cancel();
    if (text.trim() == _filter.text) return;
    _query(() => _filter = _filter.edit(text: text.trim()));
  }

  void _clearSearch() {
    _search.clear();
    _applySearch('');
  }

  void _clearAll() {
    _debounce?.cancel();
    _search.clear();
    _query(() => _filter = const TxFilter());
  }

  Future<void> _openFilter() async {
    FocusScope.of(context).unfocus();
    // Bekleyen arama uygulanmadan açılırsa sayfa onu eski filtreyle ezerdi.
    _applySearch(_search.text);
    final f = await showTxFilterSheet(context, _filter);
    if (f != null && mounted) _query(() => _filter = f);
  }

  /// Her seferinde iki katı istenir: sona kadar kaydırmanın toplam maliyeti doğrusal kalır.
  bool _onScroll(ScrollNotification n) {
    if (_hasMore &&
        n is ScrollUpdateNotification &&
        n.depth == 0 && n.metrics.extentAfter < 1000) {
      setState(() {
        _hasMore = false;
        _limit *= 2;
      });
    }
    return false;
  }

  void _accept(List<TxView> rows) {
    if (identical(rows, _rows)) return;
    _rows = rows;
    _hasMore = rows.length >= _limit;
    _items = _group(rows, truncated: _hasMore);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final month = _month ?? ref.watch(todayProvider).yearMonth;
    final allMonths = _filter.text.isNotEmpty || _filter.hasRange;
    final query =
        allMonths ? _filter : _filter.edit(range: (month.firstDay, month.lastDay));
    final result = ref.watch(txListProvider((filter: query, limit: _limit)));
    if (result.value case final rows?) _accept(rows);
    final filtered = _filter.text.isNotEmpty || _filter.activeCount > 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(l.navTransactions),
        actions: [
          IconButton(
            tooltip: _filter.activeCount == 0
                ? l.txListFilter
                : l.txListFilterActive(_filter.activeCount),
            onPressed: _openFilter,
            icon: Badge(
              isLabelVisible: _filter.activeCount > 0,
              backgroundColor: context.scheme.primary,
              textColor: context.scheme.onPrimary,
              // Büyük yazıda rozet ikonu örtüp ekrandan taşar; sayı ipucunda da var.
              label: Text('${_filter.activeCount}', textScaler: TextScaler.noScaling),
              child: const Icon(Icons.tune),
            ),
          ),
          const SizedBox(width: Gap.xs),
        ],
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: CustomScrollView(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            PinnedHeaderSliver(
              child: ColoredBox(
                color: context.scheme.surface,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.xs, Gap.lg, Gap.sm),
                      child: _searchField(context),
                    ),
                    if (allMonths)
                      _Scope(_filter.hasRange ? l.txListRangeScope : l.txListAllMonths)
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Gap.xs),
                        child: MonthSelector(
                            month: month, onChanged: (m) => _query(() => _month = m)),
                      ),
                  ],
                ),
              ),
            ),
            if (_filter.activeCount > 0)
              SliverToBoxAdapter(
                child: _ActiveFilters(
                  filter: _filter,
                  onChanged: (f) => _query(() => _filter = f),
                ),
              ),
            if (result.hasError && !result.hasValue)
              _fill(EmptyState(message: l.commonLoadError, icon: AppIcons.warning))
            else if (_rows == null)
              _fill(const Center(child: CircularProgressIndicator()))
            else if (_items.isEmpty)
              _fill(filtered
                  ? EmptyState(
                      icon: Icons.search_off,
                      message: l.txListNoResult,
                      actionLabel: l.txListClearFilter,
                      onAction: _clearAll)
                  : EmptyState(
                      icon: Icons.receipt_long_outlined,
                      message: l.txListEmptyMonth,
                      actionLabel: l.commonAdd,
                      onAction: () => context.push(Routes.txNew())))
            else ...[
              SliverList.builder(
                itemCount: _items.length,
                itemBuilder: (context, i) => switch (_items[i]) {
                  _Day() && final d => _DayHeader(d),
                  _Row(:final view) => TxTile(
                      view,
                      key: ValueKey(view.tx.id),
                      onTap: () => context.push(Routes.tx(view.tx.id)),
                    ),
                },
              ),
              if (_hasMore || (_limit > _firstPage && result.isLoading))
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(Gap.lg),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
              // "+" düğmesi son satırı örtmesin.
              const SliverToBoxAdapter(child: SizedBox(height: 88)),
            ],
          ],
        ),
      ),
    );
  }

  static Widget _fill(Widget child) => SliverFillRemaining(hasScrollBody: false, child: child);

  Widget _searchField(BuildContext context) => ValueListenableBuilder(
        valueListenable: _search,
        builder: (context, value, _) => TextField(
          controller: _search,
          onChanged: _onSearch,
          onSubmitted: _applySearch,
          onTapOutside: (_) => FocusScope.of(context).unfocus(),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            isDense: true,
            hintText: context.l10n.txListSearchHint,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: context.l10n.txListSearchClear,
                    icon: const Icon(Icons.close),
                    onPressed: _clearSearch,
                  ),
          ),
        ),
      );
}

sealed class _Item {
  const _Item();
}

class _Row extends _Item {
  const _Row(this.view);
  final TxView view;
}

class _Day extends _Item {
  _Day(this.date);
  final LocalDate date;

  /// Gelir eksi gider. Yalnızca transfer olan ya da tamamı yüklenmemiş günde `null`.
  int? net;
}

/// Sıralı satırların arasına gün başlıklarını koyar.
List<_Item> _group(List<TxView> rows, {required bool truncated}) {
  final out = <_Item>[];
  _Day? day;
  for (final v in rows) {
    final t = v.tx;
    if (day?.date != t.occurredOn) out.add(day = _Day(t.occurredOn));
    if (t.kind != TxKind.transfer) {
      day!.net = (day.net ?? 0) + (t.kind == TxKind.income ? t.amount : -t.amount);
    }
    out.add(_Row(v));
  }
  // Son günün kalan satırları sonraki sayfada olabilir; eksik toplam gösterilmez.
  if (truncated) day?.net = null;
  return out;
}

class _DayHeader extends StatelessWidget {
  const _DayHeader(this.day);
  final _Day day;

  @override
  Widget build(BuildContext context) {
    final style = context.text.titleSmall!.copyWith(color: context.colors.secondaryText);
    final net = day.net;
    return Semantics(
      header: true,
      container: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, Gap.xs),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: Gap.md,
          children: [
            Text(day.date.long, style: style),
            if (net != null)
              Semantics(
                label: context.l10n.txListDayNet(Money.spoken(net)),
                excludeSemantics: true,
                child: AmountText(net, style: style, color: style.color),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ay seçicinin yerinde durur; sonuçların tek aya ait olmadığını söyler.
class _Scope extends StatelessWidget {
  const _Scope(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.xs),
        alignment: Alignment.centerLeft,
        child: Semantics(
          liveRegion: true,
          child: Row(
            children: [
              Icon(Icons.date_range_outlined, size: 20, color: context.colors.secondaryText),
              const SizedBox(width: Gap.sm),
              Expanded(child: Text(text, style: context.text.titleSmall)),
            ],
          ),
        ),
      );
}

class _ActiveFilters extends ConsumerWidget {
  const _ActiveFilters({required this.filter, required this.onChanged});
  final TxFilter filter;
  final ValueChanged<TxFilter> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final f = filter;
    final categories = [
      for (final k in CategoryKind.values) ...?ref.watch(allCategoriesProvider(k)).value,
    ];
    final accounts = ref.watch(allBalancesProvider).value ?? const [];

    Widget chip(String label, TxFilter without) => InputChip(
          label: Text(label),
          onDeleted: () => onChanged(without),
          deleteButtonTooltipMessage: l.txListRemoveFilter,
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.xs, Gap.lg, 0),
      child: Wrap(
        spacing: Gap.sm,
        runSpacing: Gap.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final k in f.kinds)
            chip(txKindLabel(l, k), f.edit(kinds: {...f.kinds}..remove(k))),
          for (final c in categories)
            if (f.categoryIds.contains(c.id))
              chip(c.name, f.edit(categoryIds: {...f.categoryIds}..remove(c.id))),
          for (final a in accounts.map((b) => b.account))
            if (f.accountIds.contains(a.id))
              chip(a.name, f.edit(accountIds: {...f.accountIds}..remove(a.id))),
          if (f.hasRange)
            chip(
              switch ((f.from, f.to)) {
                (final from?, final to?) => '${from.short} – ${to.short}',
                (final from?, _) => l.txListRangeSince(from.short),
                (_, final to) => l.txListRangeUntil(to!.short),
              },
              f.edit(range: (null, null)),
            ),
          if (f.hasAmounts)
            chip(
              switch ((f.minAmount, f.maxAmount)) {
                (final min?, final max?) => '${Money.format(min)} – ${Money.format(max)}',
                (final min?, _) => l.txListAmountMin(Money.format(min)),
                (_, final max) => l.txListAmountMax(Money.format(max!)),
              },
              f.edit(amounts: (null, null)),
            ),
          if (f.activeCount > 1)
            ActionChip(
              onPressed: () => onChanged(TxFilter(text: f.text)),
              label: Text(l.txListClearAll),
            ),
        ],
      ),
    );
  }
}
