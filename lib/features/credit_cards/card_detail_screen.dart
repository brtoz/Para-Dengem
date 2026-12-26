import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../app/widgets/tx_tile.dart';
import '../../core/date/local_date.dart';
import '../../data/db/database.dart';
import '../../data/repositories/models.dart';
import '../accounts/account_widgets.dart';
import 'card_providers.dart';

class CardDetailScreen extends ConsumerWidget {
  const CardDetailScreen({super.key, required this.accountId});
  final String accountId;

  Future<void> _edit(BuildContext context) async {
    final deleted = await context.push<bool>(Routes.accountEdit(accountId));
    if (deleted == true && context.mounted) context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final card = ref.watch(cardProvider(accountId));
    return Scaffold(
      appBar: AppBar(
        title: Text(card.value?.account.name ?? l.accTypeCard),
        actions: [
          if (card.value != null)
            IconButton(
              tooltip: l.cardEdit,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(context),
            ),
          const SizedBox(width: Gap.xs),
        ],
      ),
      body: AsyncView(
        value: card,
        builder: (context, c) => c == null
            ? EmptyState(message: l.errNotFound)
            : SafeArea(child: _CardBody(card: c, onEdit: () => _edit(context))),
      ),
    );
  }
}

class _CardBody extends ConsumerWidget {
  const _CardBody({required this.card, required this.onEdit});
  final CardSummary card;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final id = card.account.id;
    final due = card.dueStatement?.remaining ?? 0;
    final payable = due > 0 ? due : card.totalDebt;
    final archived = card.account.isArchived;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (archived) ...[
            NoticeCard(
              icon: Icons.archive_outlined,
              message: l.cardArchived,
              actionLabel: l.commonUnarchive,
              onAction: () => guardDomain(
                  context, () => ref.read(accountRepoProvider).setArchived(id, false)),
            ),
            const SizedBox(height: Gap.lg),
          ],
          if (card.settings == null)
            NoticeCard(
              icon: KeseIcons.warning,
              message: l.cardNoSettings,
              actionLabel: l.cardNoSettingsAction,
              onAction: onEdit,
            )
          else
            _MainNumber(card: card, today: ref.watch(todayProvider)),
          if (payable > 0 && !archived) ...[
            const SizedBox(height: Gap.lg),
            FilledButton(
              onPressed: () => context.push(
                  Routes.txNew(kind: TxKind.transfer, toAccountId: id, amount: payable)),
              child: Text(l.cardPay),
            ),
          ],
          const SizedBox(height: Gap.xl),
          _Totals(card),
          if (card.settings != null) ...[
            const SizedBox(height: Gap.sm),
            _Period(card),
            if (card.upcoming.isNotEmpty) _Upcoming(card.upcoming),
            _Plans(accountId: id),
            const SizedBox(height: Gap.xl),
            Text(l.cardFootnote, style: context.text.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// Ekranın ana sayısı: dönem borcu; o yoksa içinde bulunulan dönem.
class _MainNumber extends StatelessWidget {
  const _MainNumber({required this.card, required this.today});
  final CardSummary card;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final due = card.dueStatement!;
    final open = card.openStatement!;
    if (due.remaining <= 0) {
      final paid = due.charges > 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StatusLine(
            icon: Icons.check_circle_outline,
            color: context.colors.income,
            text: paid ? l.cardStatementPaid : l.cardStatementNone,
          ),
          const SizedBox(height: Gap.md),
          _BigAmount(label: l.cardOpenDebt, kurus: open.remaining),
          const SizedBox(height: Gap.xs),
          Text(l.cardCycleDates(open.closingDate.dayMonth, open.dueDate.dayMonth),
              style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText)),
        ],
      );
    }
    final days = today.daysUntil(due.dueDate);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _BigAmount(label: l.cardStatementDebt, kurus: due.remaining),
        const SizedBox(height: Gap.xs),
        Wrap(
          spacing: Gap.md,
          runSpacing: Gap.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l.cardDueDate(due.dueDate.dayMonth), style: context.text.bodyLarge),
            _StatusLine(
              icon: days > 0 ? Icons.schedule : KeseIcons.warning,
              color: days > 0
                  ? context.colors.secondaryText
                  : days == 0
                      ? context.colors.warning
                      : context.colors.expense,
              text: days > 0
                  ? l.cardDaysLeft(days)
                  : days == 0
                      ? l.cardDueToday
                      : l.cardOverdue(-days),
            ),
          ],
        ),
      ],
    );
  }
}

class _BigAmount extends StatelessWidget {
  const _BigAmount({required this.label, required this.kurus});
  final String label;
  final int kurus;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: context.text.bodyMedium),
            AmountText(kurus, style: context.text.displaySmall),
          ],
        ),
      );
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: Gap.xs),
          Flexible(child: Text(text, style: context.text.titleSmall!.copyWith(color: color))),
        ],
      );
}

class _Totals extends StatelessWidget {
  const _Totals(this.card);
  final CardSummary card;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final available = card.availableLimit;
    final overpaid = card.totalDebt < 0;
    return SectionCard(
      child: Column(
        children: [
          AmountRow(
            label: overpaid ? l.accOverpaid : l.cardTotalDebt,
            caption: card.upcoming.isEmpty || overpaid ? null : l.cardTotalDebtHelp,
            kurus: card.totalDebt.abs(),
          ),
          if (available != null) ...[
            const SizedBox(height: Gap.md),
            AmountRow(
              label: l.accAvailableLimit,
              kurus: available,
              caption: available < 0 ? l.cardLimitExceeded : null,
              captionIcon: KeseIcons.warning,
            ),
            const SizedBox(height: Gap.md),
            AmountRow(label: l.cardLimit, kurus: card.settings!.creditLimit!),
          ],
        ],
      ),
    );
  }
}

/// Seçili ekstre dönemi ve hareketleri; açılışta içinde bulunulan dönem.
class _Period extends ConsumerStatefulWidget {
  const _Period(this.card);
  final CardSummary card;

  @override
  ConsumerState<_Period> createState() => _PeriodState();
}

class _PeriodState extends ConsumerState<_Period> {
  /// `null`: içinde bulunulan dönem; gün dönümünde kendiliğinden ilerler.
  YearMonth? _month;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final open = widget.card.openStatement!.month;
    final last = widget.card.upcoming.lastOrNull?.month ?? open;
    final month = _month ?? open;
    final cycle = widget.card.cycle!;
    void go(int by) => setState(() {
          final next = month.addMonths(by);
          _month = next == open ? null : next;
        });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(month == open ? l.cardThisPeriod : l.cardPeriodOf(month.label),
                        style: context.text.titleMedium),
                    Text(
                        l.cardCycleDates(
                            cycle.closingDate(month).dayMonth, cycle.dueDate(month).dayMonth),
                        style: context.text.bodySmall),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: l.cardPreviousPeriod,
              icon: const Icon(Icons.chevron_left),
              onPressed: () => go(-1),
            ),
            IconButton(
              tooltip: l.cardNextPeriod,
              icon: const Icon(Icons.chevron_right),
              onPressed: month < last ? () => go(1) : null,
            ),
          ],
        ),
        const SizedBox(height: Gap.sm),
        AsyncView(
          value: ref.watch(
              statementTxProvider((accountId: widget.card.account.id, month: month))),
          builder: (context, list) => SectionCard(
            padding: EdgeInsets.symmetric(vertical: list.isEmpty ? Gap.xl : Gap.sm),
            child: list.isEmpty
                ? Text(l.cardPeriodEmpty,
                    textAlign: TextAlign.center,
                    style:
                        context.text.bodyLarge!.copyWith(color: context.colors.secondaryText))
                : Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.sm),
                        child: AmountRow(
                            label: l.cardPeriodCharges, kurus: statementCharges(list)),
                      ),
                      const Divider(indent: Gap.lg, endIndent: Gap.lg),
                      for (final v in list)
                        TxTile(v,
                            showDate: true, onTap: () => context.push(Routes.tx(v.tx.id))),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _Upcoming extends StatelessWidget {
  const _Upcoming(this.items);
  final List<StatementInfo> items;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(l.cardUpcoming),
        SectionCard(
          child: Column(
            children: [
              for (final (i, s) in items.indexed) ...[
                if (i > 0) const SizedBox(height: Gap.md),
                AmountRow(
                  label: s.month.label,
                  caption: s.remaining == 0
                      ? l.cardUpcomingPaid
                      : l.cardDueDate(s.dueDate.dayMonth),
                  kurus: s.remaining,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Plans extends ConsumerWidget {
  const _Plans({required this.accountId});
  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plans = ref.watch(activePlansProvider(accountId)).value ?? const [];
    if (plans.isEmpty) return const SizedBox.shrink();
    final categories = {
      for (final c in ref.watch(allCategoriesProvider(CategoryKind.expense)).value ??
          const <Category>[])
        c.id: c,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(context.l10n.cardPlans),
        SectionCard(
          padding: const EdgeInsets.symmetric(vertical: Gap.sm),
          child: Column(
            children: [
              for (final (plan, left) in plans)
                _PlanTile(plan: plan, left: left, category: categories[plan.categoryId]),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlanTile extends StatelessWidget {
  const _PlanTile({required this.plan, required this.left, this.category});
  final InstallmentPlan plan;
  final List<Tx> left;
  final Category? category;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return MergeSemantics(
      child: InkWell(
        onTap: () => context.push(Routes.tx(left.first.id)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
          child: Row(
            children: [
              IconBubble(icon: category?.icon ?? 'more', color: category?.color ?? 'slate'),
              const SizedBox(width: Gap.md),
              Expanded(
                child: AmountRow(
                  label: plan.note.isNotEmpty ? plan.note : category?.name ?? '',
                  caption: l.cardPlanLeft(left.length, plan.count),
                  kurus: left.fold(0, (s, t) => s + t.amount),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
