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
import '../reports/charts.dart';

bool _largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 22;

TextStyle _secondary(BuildContext context) =>
    context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);

/// Hiç işlem yokken: tek cümle, tek büyük düğme.
class FirstExpense extends StatelessWidget {
  const FirstExpense({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.xxl),
      child: Column(
        children: [
          Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.card),
              onTap: () => context.push(Routes.txNew(kind: TxKind.expense)),
              child: Padding(
                padding: const EdgeInsets.all(Gap.lg),
                child: Column(
                  children: [
                    Container(
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                          color: context.scheme.primary, shape: BoxShape.circle),
                      child: Icon(Icons.add, size: 44, color: context.scheme.onPrimary),
                    ),
                    const SizedBox(height: Gap.lg),
                    Text(l.dashEmptyAction,
                        style: context.text.titleLarge, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ),
          ),
          Text(l.dashEmptyHint, style: _secondary(context), textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// Ayın neti ana sayıdır; gelir ve gider onun altında.
class MonthCard extends StatelessWidget {
  const MonthCard(this.totals, {super.key});
  final MonthTotals totals;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final large = _largeText(context);
    Widget part(IconData icon, Color color, String label, int amount, TxKind kind) =>
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: Gap.xs),
                  Text(label, style: _secondary(context)),
                ],
              ),
              AmountText.tx(amount, kind),
            ],
          ),
        );

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.dashNet(totals.month.label), style: _secondary(context)),
                // %200'de milyonluk tutar satır ortasından kırılmasın diye bir alt rol.
                AmountText(totals.net,
                    style: large ? context.text.headlineSmall : context.text.displaySmall),
              ],
            ),
          ),
          const SizedBox(height: Gap.lg),
          Wrap(
            spacing: Gap.xxl,
            runSpacing: Gap.md,
            children: [
              part(AppIcons.income, c.income, l.commonIncome, totals.income, TxKind.income),
              part(AppIcons.expense, c.expense, l.commonExpense, totals.expense,
                  TxKind.expense),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ayın harcamaları pasta grafikte; yanında en büyük dilimlerin adı ve payı.
class SpendingCard extends StatelessWidget {
  const SpendingCard(this.month, this.totals, {super.key});
  final YearMonth month;
  final List<CategoryTotal> totals;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final slices = pieSlices(totals, max: 4);
    final spoken = l.repExpenseShares(slicesSpoken(l, slices));
    void open() => context.push(Routes.reportsOf(month));

    final pie = CategoryPie(slices: slices, semanticLabel: spoken, size: 128);
    final legend = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final s in slices)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Icon(Icons.circle, size: 12, color: context.colors.named(s.color)),
                const SizedBox(width: Gap.sm),
                Expanded(
                  child: Text(sliceName(l, s),
                      style: context.text.bodyMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: Gap.sm),
                Text(slicePercent(s, slices), style: context.text.titleSmall),
              ],
            ),
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: Semantics(
        button: true,
        label: spoken,
        onTap: open,
        excludeSemantics: true,
        child: SectionCard(
          onTap: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(l.dashSpending, style: _secondary(context))),
                  Icon(Icons.chevron_right, size: 20, color: context.colors.secondaryText),
                ],
              ),
              const SizedBox(height: Gap.md),
              if (_largeText(context)) ...[
                pie,
                const SizedBox(height: Gap.md),
                legend,
              ] else
                Row(
                  children: [
                    pie,
                    const SizedBox(width: Gap.lg),
                    Expanded(child: legend),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Toplam bütçenin durumu; bütçe yoksa oluşturmaya götüren sakin bir bağlantı.
class BudgetCard extends StatelessWidget {
  const BudgetCard(this.total, {super.key});
  final BudgetStatus? total;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final b = total;
    if (b == null) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () => context.go(Routes.budgets),
          icon: const Icon(Icons.savings_outlined, size: 20),
          label: Text(l.dashBudgetCreate),
        ),
      );
    }

    final exceeded = b.level == BudgetLevel.exceeded;
    final tint = switch (b.level) {
      BudgetLevel.ok => context.scheme.primary,
      BudgetLevel.warning => context.colors.warning,
      BudgetLevel.exceeded => context.colors.expense,
    };
    final left = b.remaining.abs();
    String text(String amount) =>
        exceeded ? l.dashBudgetExceeded(amount) : l.dashBudgetRemaining(amount);

    return SectionCard(
      onTap: () => context.go(Routes.budgets),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(exceeded ? l.dashBudgetExceededTitle : l.dashBudgetLeft,
              style: _secondary(context)),
          Row(
            children: [
              if (b.level != BudgetLevel.ok) ...[
                Icon(AppIcons.warning, color: tint),
                const SizedBox(width: Gap.sm),
              ],
              Expanded(
                child: Text(
                  text(Money.format(left)),
                  semanticsLabel: text(Money.spoken(left)),
                  style: context.text.titleLarge!.copyWith(color: exceeded ? tint : null),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.md),
          // Aynı bilgi metinlerde var; çubuk ekran okuyucuda tekrarlanmaz.
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: b.ratio.clamp(0, 1),
              color: tint,
              backgroundColor: context.scheme.surfaceContainerHighest,
              minHeight: 8,
              borderRadius: BorderRadius.circular(Gap.xs),
            ),
          ),
          const SizedBox(height: Gap.sm),
          Text(
            l.dashBudgetSpent(Money.format(b.spent), Money.format(b.limit)),
            semanticsLabel: l.dashBudgetSpent(Money.spoken(b.spent), Money.spoken(b.limit)),
            style: _secondary(context),
          ),
          if (b.dailyAllowance != null) ...[
            const SizedBox(height: Gap.md),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Gap.md,
              children: [
                Text(l.dashDaily, style: context.text.bodyLarge),
                AmountText(b.dailyAllowance!),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Kesilmiş ve ödenmemiş ekstreler, son ödeme tarihine göre.
class CardPayments extends ConsumerWidget {
  const CardPayments(this.cards, {super.key});
  final List<CardSummary> cards;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final due = [
      for (final c in cards)
        if (c.dueStatement case final s? when s.remaining > 0) (c.account, s),
    ]..sort((a, b) => a.$2.dueDate.compareTo(b.$2.dueDate));
    if (due.isEmpty) return const SizedBox.shrink();

    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(l.dashCardPayments),
        for (final (i, (account, s)) in due.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : Gap.md),
            child: SectionCard(
              onTap: () => context.push(Routes.card(account.id)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(account.name, style: context.text.bodyLarge),
                  AmountText(s.remaining, style: context.text.titleLarge),
                  const SizedBox(height: Gap.xs),
                  Text(l.dashDueOn(s.dueDate.dayMonth), style: _secondary(context)),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: Gap.md,
                    children: [
                      _DaysLeft(today.daysUntil(s.dueDate)),
                      OutlinedButton(
                        onPressed: () => context.push(Routes.txNew(
                          kind: TxKind.transfer,
                          toAccountId: account.id,
                          amount: s.remaining,
                        )),
                        child: Text(l.dashPayDebt,
                            semanticsLabel: l.dashPayDebtFor(account.name)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _DaysLeft extends StatelessWidget {
  const _DaysLeft(this.days);

  /// Negatifse gecikme.
  final int days;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final (icon, color) = switch (days) {
      < 0 => (AppIcons.warning, context.colors.expense),
      <= 3 => (AppIcons.warning, context.colors.warning),
      _ => (Icons.schedule, context.colors.secondaryText),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: Gap.xs),
        Flexible(
          child: Text(days < 0 ? l.dashOverdue(-days) : l.dashDueIn(days),
              style: context.text.titleSmall!.copyWith(color: color)),
        ),
      ],
    );
  }
}

/// Hesap bakiyeleri, yana kayan şerit. Kartta bakiye eksi borçtur.
class AccountsStrip extends StatelessWidget {
  const AccountsStrip(this.accounts, {super.key});
  final List<AccountBalance> accounts;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // Sonraki kartın ucu görünsün ki şeridin kaydığı anlaşılsın.
    final maxWidth = MediaQuery.sizeOf(context).width - 2 * Gap.lg - Gap.xxl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          l.dashAccounts,
          action: TextButton(
            onPressed: () => context.push(Routes.accounts),
            child: Text(l.dashAll, semanticsLabel: l.dashAllAccounts),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, b) in accounts.indexed)
                  Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : Gap.md),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: 144, maxWidth: maxWidth),
                      child: MergeSemantics(
                        child: SectionCard(
                          onTap: () => context.push(
                              b.isCard ? Routes.card(b.account.id) : Routes.accounts),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              IconBubble(icon: b.account.icon, color: b.account.color, size: 32),
                              const SizedBox(height: Gap.sm),
                              Text(b.account.name, style: _secondary(context)),
                              AmountText(b.balance),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
