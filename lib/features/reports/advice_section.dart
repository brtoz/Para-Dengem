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
import '../../l10n/app_localizations.dart';
import 'month_advice.dart';

final _monthsProvider = StreamProvider.autoDispose.family<List<MonthTotals>, YearMonth>(
    (ref, m) => ref.watch(reportRepoProvider).watchMonths(m.addMonths(-3), m));

final _expensesProvider = StreamProvider.autoDispose.family<List<CategoryTotal>, YearMonth>(
    (ref, m) => ref.watch(reportRepoProvider).watchCategories(m, m, CategoryKind.expense));

final _savedProvider = StreamProvider.autoDispose.family<int, YearMonth>((ref, m) =>
    ref.watch(reportRepoProvider).watchSaved(m.firstDay, ref.watch(todayProvider)));

final _plannedProvider = StreamProvider.autoDispose<int>(
    (ref) => ref.watch(reportRepoProvider).watchPlanned(ref.watch(todayProvider)));

/// Ayın önerileri; kaydı olmayan ay için `null` değer.
final monthAdviceProvider =
    Provider.autoDispose.family<AsyncValue<MonthAdvice?>, YearMonth>((ref, m) {
  final months = ref.watch(_monthsProvider(m));
  final now = ref.watch(_expensesProvider(m));
  final before = ref.watch(_expensesProvider(m.addMonths(-1)));
  final budgets = ref.watch(budgetsProvider(m));
  final accounts = ref.watch(balancesProvider);
  final cards = ref.watch(cardsProvider);
  final saved = ref.watch(_savedProvider(m));
  final planned = ref.watch(_plannedProvider);
  for (final v in <AsyncValue<Object?>>[
    months, now, before, budgets, accounts, cards, saved, planned, //
  ]) {
    if (v.hasValue) continue;
    return v.hasError
        ? AsyncError(v.error!, v.stackTrace ?? StackTrace.empty)
        : const AsyncLoading();
  }
  return AsyncData(monthAdvice(
    today: ref.watch(todayProvider),
    months: months.requireValue,
    categories: now.requireValue,
    previousCategories: before.requireValue,
    budgets: budgets.requireValue,
    accounts: accounts.requireValue,
    cards: cards.requireValue,
    saved: saved.requireValue,
    planned: planned.requireValue,
  ));
});

typedef _Content = ({IconData icon, String title, String body, String? action, VoidCallback? onTap});

_Content _content(BuildContext context, Advice a) {
  final l = context.l10n;
  final amount = Money.format(a.amount);
  void push(String route) => context.push(route);
  return switch (a.kind) {
    AdviceKind.noIncome => (
        icon: Icons.info_outline,
        title: l.advNoIncomeTitle,
        body: l.advNoIncomeBody,
        action: l.advNoIncomeAction,
        onTap: () => push(Routes.txNew(kind: TxKind.income)),
      ),
    AdviceKind.deficit => (
        icon: AppIcons.warning,
        title: l.advDeficitTitle(amount),
        body: a.name == null || a.saving == 0
            ? l.advDeficitBody
            : l.advDeficitCut(a.name!, Money.format(a.saving)),
        action: null,
        onTap: null,
      ),
    AdviceKind.cardDebt => (
        icon: Icons.credit_card,
        title: l.advCardTitle(a.name!),
        body: l.advCardBody(amount, a.date!.dayMonth),
        action: l.advCardAction,
        onTap: () => push(Routes.card(a.accountId!)),
      ),
    AdviceKind.pace => (
        icon: Icons.today_outlined,
        title: l.advPaceTitle(amount),
        body: l.advPaceBody(a.days),
        action: null,
        onTap: null,
      ),
    AdviceKind.save => (
        icon: Icons.savings_outlined,
        title: l.advSaveTitle(amount),
        body: [l.advSaveBody, _cover(l, a)].join(' '),
        action: a.accountId == null ? l.advSaveNewAccount : l.advSaveAction,
        onTap: () => push(a.accountId == null
            ? Routes.accountNew(type: AccountType.savings)
            : Routes.txNew(kind: TxKind.transfer, toAccountId: a.accountId, amount: a.amount)),
      ),
    AdviceKind.increase => (
        icon: Icons.trending_up,
        title: l.advIncreaseTitle(a.name!),
        body: l.advIncreaseBody(amount),
        action: null,
        onTap: null,
      ),
    AdviceKind.budgetExceeded => (
        icon: AppIcons.warning,
        title: switch (a.overruns) {
          [(name: null, amount: _)] => l.advBudgetTotalTitle,
          [(name: final String name, amount: _)] => l.advBudgetTitle(name),
          final all => l.advBudgetManyTitle(all.length),
        },
        body: a.overruns.length == 1
            ? l.advBudgetBody(Money.format(a.overruns.single.amount))
            : [
                for (final o in a.overruns)
                  l.advBudgetLine(o.name ?? l.budTotal, Money.format(o.amount)),
                l.advBudgetManyBody,
              ].join('\n'),
        action: l.advBudgetAction,
        onTap: () => context.go(Routes.budgets),
      ),
  };
}

String _cover(L10n l, Advice a) {
  final tenths = a.coveredMonths;
  if (a.accountId == null) return l.advSaveNoAccount;
  if (tenths == null) return l.advSaveGoal;
  if (tenths >= 30) return l.advSaveEnough;
  return l.advSaveCovers('${tenths ~/ 10},${tenths % 10}');
}

/// Raporlardaki tam bölüm: kalan para, payı ve bütün öneriler.
class AdviceSection extends ConsumerWidget {
  const AdviceSection(this.month, {super.key});
  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final value = ref.watch(monthAdviceProvider(month));
    if (value.hasValue && value.value == null) return const SizedBox.shrink();
    final secondary = context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(l.advTitle),
        AsyncView(
          value: value,
          builder: (context, advice) => SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(advice!.finished ? l.advLeftFinal : l.advLeftNow, style: secondary),
                      AmountText(advice.totals.net, style: context.text.headlineSmall),
                      if (advice.keptPerMille case final kept?)
                        Text(l.advKept(Money.percent(kept)), style: secondary),
                    ],
                  ),
                ),
                if (advice.items.isEmpty) ...[
                  const SizedBox(height: Gap.md),
                  Text(l.advNone, style: context.text.bodyLarge),
                ],
                for (final a in advice.items) ...[
                  const SizedBox(height: Gap.md),
                  const Divider(),
                  const SizedBox(height: Gap.md),
                  _AdviceRow(_content(context, a)),
                ],
                const SizedBox(height: Gap.lg),
                Text(l.advDisclaimer,
                    style: context.text.bodySmall!.copyWith(color: context.colors.secondaryText)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AdviceRow extends StatelessWidget {
  const _AdviceRow(this.c, {this.showAction = true});
  final _Content c;
  final bool showAction;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(c.icon,
              color: c.icon == AppIcons.warning ? context.colors.warning : context.scheme.primary),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.title, style: context.text.titleMedium),
                      const SizedBox(height: Gap.xs),
                      Text(c.body, style: context.text.bodyMedium),
                    ],
                  ),
                ),
                if (showAction && c.action != null)
                  TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: c.onTap,
                    child: Text(c.action!),
                  ),
              ],
            ),
          ),
        ],
      );
}

/// Özet'teki kısa hâli: sayfada olmayan en önemli öneri ve analize giden bağlantı. Ayın ilk günlerinde
/// biten ayı gösterir.
class AdviceCard extends ConsumerWidget {
  const AdviceCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final today = ref.watch(todayProvider);
    MonthAdvice? advice;
    if (today.day <= 5) {
      final last = ref.watch(monthAdviceProvider(today.yearMonth.addMonths(-1)));
      if (last.isLoading && !last.hasValue) return const SizedBox.shrink();
      advice = last.value;
    }
    if (advice?.highlight == null) {
      advice = ref.watch(monthAdviceProvider(today.yearMonth)).value;
    }
    final first = advice?.highlight;
    // Yüklenirken ya da hatada sessiz kalır; aynı bilgi Raporlar'da hata iletisiyle vardır.
    if (advice == null || first == null) return const SizedBox.shrink();
    final month = advice.totals.month;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          l.advDashTitle(month.label),
          action: TextButton(
            onPressed: () => context.push(Routes.reportsOf(month)),
            child: Text(l.advDashAction, semanticsLabel: l.advDashActionSpoken),
          ),
        ),
        MergeSemantics(
          child: SectionCard(
            onTap: () => context.push(Routes.reportsOf(month)),
            child: _AdviceRow(_content(context, first), showAction: false),
          ),
        ),
      ],
    );
  }
}
