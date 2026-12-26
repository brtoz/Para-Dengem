import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../core/date/local_date.dart';
import '../../core/money/money.dart';
import '../../data/db/database.dart';
import '../../data/repositories/models.dart';
import 'budget_sheet.dart';

/// Son satırın "+" düğmesinin altında kalmaması için alt boşluk.
const _body = EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, 96);

final _averageProvider = FutureProvider.autoDispose.family<int?, YearMonth>((ref, m) {
  ref.watch(budgetsProvider(m)); // İşlemler değişince yeniden hesaplansın.
  return ref.watch(budgetRepoProvider).suggestion(month: m);
});

class BudgetsScreen extends ConsumerStatefulWidget {
  const BudgetsScreen({super.key});

  @override
  ConsumerState<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends ConsumerState<BudgetsScreen> {
  /// `null` iken içinde bulunulan ay; gece yarısı ay değişirse ekran da izler.
  YearMonth? _picked;
  AsyncValue<List<BudgetStatus>>? _last;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final month = _picked ?? ref.watch(todayProvider).yearMonth;
    var budgets = ref.watch(budgetsProvider(month));
    // Ay değişirken eski içerik kalır; ekran bir an boşalıp zıplamaz.
    if (budgets.isLoading && !budgets.hasValue && _last != null) budgets = _last!;
    _last = budgets;

    return Scaffold(
      appBar: AppBar(title: Text(l.navBudgets)),
      body: ListView(
        padding: _body,
        children: [
          MonthSelector(month: month, onChanged: (m) => setState(() => _picked = m)),
          const SizedBox(height: Gap.sm),
          AsyncView(
            value: budgets,
            builder: (_, list) => list.isEmpty
                ? _Empty(month: month)
                : _BudgetList(month: month, budgets: list),
          ),
        ],
      ),
    );
  }
}

class _BudgetList extends ConsumerWidget {
  const _BudgetList({required this.month, required this.budgets});
  final YearMonth month;
  final List<BudgetStatus> budgets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final total = budgets.where((b) => b.budget.categoryId == null).firstOrNull;
    final byCategory = budgets.where((b) => b.budget.categoryId != null).toList();
    final free = _freeCategories(ref, byCategory);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (total != null)
          _TotalCard(status: total, month: month)
        else
          OutlinedButton(
            onPressed: () => showLimitSheet(context, ref, month: month),
            child: Text(l.budSetTotal),
          ),
        if (byCategory.isNotEmpty) ...[
          const SizedBox(height: Gap.sm),
          SectionHeader(l.budCategories),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, b) in byCategory.indexed) ...[
                  if (i > 0) const Divider(indent: Gap.lg, endIndent: Gap.lg),
                  _CategoryRow(
                    status: b,
                    onTap: () => showLimitSheet(context, ref,
                        month: month, category: b.category, current: b.limit),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: Gap.md),
        if (free.isNotEmpty) _AddCategoryButton(month: month, categories: free),
        const SizedBox(height: Gap.sm),
        const _TransferHint(),
      ],
    );
  }
}

List<Category> _freeCategories(WidgetRef ref, List<BudgetStatus> budgets) {
  final used = {for (final b in budgets) b.budget.categoryId};
  final all = ref.watch(categoriesProvider(CategoryKind.expense)).value ?? const [];
  return [
    for (final c in all)
      if (!used.contains(c.id)) c,
  ];
}

class _AddCategoryButton extends ConsumerWidget {
  const _AddCategoryButton({required this.month, required this.categories});
  final YearMonth month;
  final List<Category> categories;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
        child: TextButton.icon(
          onPressed: () async {
            final picked = await showCategoryPicker(context, categories);
            if (picked != null && context.mounted) {
              await showLimitSheet(context, ref, month: month, category: picked);
            }
          },
          icon: const Icon(Icons.add),
          label: Text(context.l10n.budAddCategory),
        ),
      );
}

class _TransferHint extends StatelessWidget {
  const _TransferHint();

  @override
  Widget build(BuildContext context) => Text(
        context.l10n.budTransfersExcluded,
        textAlign: TextAlign.center,
        style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText),
      );
}

class _Empty extends ConsumerWidget {
  const _Empty({required this.month});
  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final average = ref.watch(_averageProvider(month)).value ?? 0;
    final free = _freeCategories(ref, const []);
    return Padding(
      padding: const EdgeInsets.only(top: Gap.xxl),
      child: Column(
        children: [
          Icon(Icons.savings_outlined, size: 40, color: context.colors.secondaryText),
          const SizedBox(height: Gap.md),
          Text(l.budEmpty, style: context.text.bodyLarge, textAlign: TextAlign.center),
          if (average > 0) ...[
            const SizedBox(height: Gap.xl),
            MergeSemantics(
              child: Column(
                children: [
                  Text(l.budAverage,
                      textAlign: TextAlign.center,
                      style: context.text.bodyMedium!
                          .copyWith(color: context.colors.secondaryText)),
                  AmountText(average,
                      style: context.text.headlineMedium, textAlign: TextAlign.center),
                ],
              ),
            ),
          ],
          const SizedBox(height: Gap.xl),
          FilledButton(
            onPressed: () => showLimitSheet(context, ref, month: month),
            child: Text(l.budCreate),
          ),
          const SizedBox(height: Gap.xs),
          if (free.isNotEmpty) _AddCategoryButton(month: month, categories: free),
          const SizedBox(height: Gap.lg),
          const _TransferHint(),
        ],
      ),
    );
  }
}

class _TotalCard extends ConsumerWidget {
  const _TotalCard({required this.status, required this.month});
  final BudgetStatus status;
  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final daily = status.dailyAllowance;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.xs, Gap.xs, Gap.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                    header: true, child: Text(l.budTotal, style: context.text.titleSmall)),
              ),
              IconButton(
                tooltip: l.budEditTotal,
                icon: const Icon(Icons.edit_outlined),
                onPressed: () =>
                    showLimitSheet(context, ref, month: month, current: status.limit),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: Gap.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Remaining(status, amountStyle: context.text.displaySmall!),
                const SizedBox(height: Gap.md),
                _BudgetBar(status),
                const SizedBox(height: Gap.sm),
                _SpentAndLimit(status),
                _LevelNote(status),
                if (daily != null) ...[
                  const Divider(height: Gap.xl),
                  MergeSemantics(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: Gap.md,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(l.budDaily, style: context.text.bodyMedium),
                        AmountText(daily),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.status, required this.onTap});
  final BudgetStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = status.category!;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(Gap.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBubble(icon: c.icon, color: c.color),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: Gap.md,
                        children: [
                          Text(c.name, style: context.text.bodyLarge),
                          _Remaining(status, amountStyle: context.text.titleMedium!),
                        ],
                      ),
                      const SizedBox(height: Gap.sm),
                      _BudgetBar(status),
                      const SizedBox(height: Gap.sm),
                      _SpentAndLimit(status),
                      _LevelNote(status),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Color? _levelColor(BuildContext context, BudgetLevel level) => switch (level) {
      BudgetLevel.ok => null,
      BudgetLevel.warning => context.colors.warning,
      BudgetLevel.exceeded => context.colors.expense,
    };

/// "1.000,00 ₺ kaldı" / "250,00 ₺ aşıldı".
class _Remaining extends StatelessWidget {
  const _Remaining(this.status, {required this.amountStyle});
  final BudgetStatus status;
  final TextStyle amountStyle;

  @override
  Widget build(BuildContext context) {
    final over = status.level == BudgetLevel.exceeded;
    final word = over ? context.l10n.budOver : context.l10n.budLeft;
    final amount = status.remaining.abs();
    final color = over ? context.colors.expense : null;
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: Money.format(amount), style: amountStyle.copyWith(color: color)),
        TextSpan(text: ' $word', style: context.text.bodyLarge!.copyWith(color: color)),
      ]),
      semanticsLabel: '${Money.spoken(amount)} $word',
    );
  }
}

class _SpentAndLimit extends StatelessWidget {
  const _SpentAndLimit(this.status);
  final BudgetStatus status;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget part(String label, int amount) => Text(
          '$label ${Money.format(amount)}',
          semanticsLabel: '$label ${Money.spoken(amount)}',
          style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText),
        );
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: Gap.md,
      children: [part(l.budSpent, status.spent), part(l.budLimit, status.limit)],
    );
  }
}

/// Renge ek olarak ⚠ ve metin (§6.1/3).
class _LevelNote extends StatelessWidget {
  const _LevelNote(this.status);
  final BudgetStatus status;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final color = _levelColor(context, status.level);
    if (color == null) return const SizedBox.shrink();
    final text = switch (status.level) {
      BudgetLevel.exceeded => l.budExceeded,
      _ => status.remaining == 0 ? l.budFull : l.budNear,
    };
    return Padding(
      padding: const EdgeInsets.only(top: Gap.sm),
      child: Row(
        children: [
          Icon(AppIcons.warning, size: 20, color: color),
          const SizedBox(width: Gap.xs),
          Expanded(child: Text(text, style: context.text.labelLarge!.copyWith(color: color))),
        ],
      ),
    );
  }
}

/// Soldan sağa dolar. Değeri yanındaki metin verdiği için okuyucudan gizlidir.
class _BudgetBar extends StatelessWidget {
  const _BudgetBar(this.status);
  final BudgetStatus status;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: status.ratio.clamp(0, 1)),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          builder: (context, value, _) => ClipRRect(
            borderRadius: BorderRadius.circular(Gap.xs),
            child: ColoredBox(
              color: context.colors.divider,
              child: SizedBox(
                height: Gap.sm,
                child: FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: value,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: _levelColor(context, status.level) ?? context.scheme.primary,
                      borderRadius: BorderRadius.circular(Gap.xs),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
