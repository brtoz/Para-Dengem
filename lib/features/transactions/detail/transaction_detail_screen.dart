import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers.dart';
import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/amount.dart';
import '../../../app/widgets/common.dart';
import '../../../core/date/recurrence.dart';
import '../../../core/money/money.dart';
import '../../../data/db/database.dart';
import '../../../data/repositories/models.dart';
import '../../../l10n/app_localizations.dart';

class TransactionDetailScreen extends ConsumerStatefulWidget {
  const TransactionDetailScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<TransactionDetailScreen> createState() => _TransactionDetailScreenState();
}

class _TransactionDetailScreenState extends ConsumerState<TransactionDetailScreen> {
  var _busy = false;

  /// Kayıt silinirken ya da düzenlenirken ekran kapanana dek gösterilecek son hâli.
  TxView? _last;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await guardDomain(context, action);
    if (mounted) setState(() => _busy = false);
  }

  void _leave() => context.canPop() ? context.pop() : context.go(Routes.transactions);

  Future<void> _edit() => _run(() async {
        final repo = ref.read(transactionRepoProvider);
        final result = await context.push<Object?>(Routes.txEdit(widget.id));
        // Taksitli kayıt düzenlenince plan yeniden oluşur ve bu kimlik silinir.
        final exists = await repo.watchById(widget.id).first != null;
        if (!mounted || exists) return;
        if (result is String && result != widget.id) {
          context.pushReplacement(Routes.tx(result));
        } else {
          _leave();
        }
      });

  Future<void> _delete(TxView v) async {
    final l = context.l10n;
    final bool wholePlan;
    if (v.plan case final plan?) {
      final choice = await _askInstallments(v.tx, plan);
      if (choice == null) return;
      wholePlan = choice;
    } else {
      wholePlan = false;
      if (!await confirm(context,
          title: l.txListDetailDeleteTitle,
          message: l.txListDetailDeleteMessage,
          confirmLabel: l.commonDelete,
          destructive: true)) {
        return;
      }
    }
    if (!mounted) return;
    await _remove(
        wholePlan: wholePlan,
        message: v.plan == null
            ? l.txListDetailDeleted
            : wholePlan
                ? l.txListDetailDeletedAll
                : l.txListDetailDeletedOne);
  }

  Future<void> _remove({bool wholePlan = false, required String message}) => _run(() async {
        final repo = ref.read(transactionRepoProvider);
        final ids = await repo.delete(widget.id, wholePlan: wholePlan);
        if (!mounted) return;
        showUndo(context, message, () => repo.restore(ids));
        _leave();
      });

  Future<void> _approve() => _run(() async {
        await ref.read(transactionRepoProvider).confirmPending(widget.id);
        if (mounted) showMessage(context, context.l10n.txListDetailApproved);
      });

  /// `true` planın tamamı, `false` yalnızca bu taksit, `null` vazgeçildi.
  Future<bool?> _askInstallments(Tx t, InstallmentPlan plan) => showDialog<bool>(
        context: context,
        builder: (context) {
          final l = context.l10n;
          Widget option(bool all, String title, String subtitle) => ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: Gap.xl),
                leading: Icon(all ? Icons.delete_sweep_outlined : Icons.delete_outline,
                    color: context.scheme.error),
                title: Text(title),
                subtitle: Text(subtitle),
                onTap: () => Navigator.pop(context, all),
              );
          return AlertDialog(
            title: Text(l.txListDetailDeletePlanTitle),
            scrollable: true,
            contentPadding: const EdgeInsets.only(top: Gap.lg),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                option(
                    false,
                    l.txListDetailDeleteOne,
                    '${l.txInstallmentOf(t.installmentNo!, plan.count)} · '
                    '${Money.format(t.amount)}'),
                option(true, l.txListDetailDeleteAll, Money.format(plan.totalAmount)),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
            ],
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final value = ref.watch(txProvider(widget.id));
    final view = value.value ?? (_busy ? _last : null);
    _last = view ?? _last;

    return Scaffold(
      appBar: AppBar(
        title: Text(l.txListDetailTitle),
        actions: [
          if (view != null) ...[
            IconButton(
                tooltip: l.commonEdit,
                icon: const Icon(Icons.edit_outlined),
                onPressed: _busy ? null : _edit),
            IconButton(
                tooltip: l.txListDetailCopy,
                icon: const Icon(Icons.copy_outlined),
                onPressed:
                    _busy ? null : () => context.push(Routes.txNew(copyOf: widget.id))),
            IconButton(
                tooltip: l.commonDelete,
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy ? null : () => _delete(view)),
            const SizedBox(width: Gap.xs),
          ],
        ],
      ),
      body: view != null
          ? _Body(
              view,
              onApprove: _busy ? null : _approve,
              onReject: _busy ? null : () => _remove(message: l.txListDetailRejected),
            )
          : AsyncView(
              value: value,
              builder: (_, _) => EmptyState(
                icon: Icons.search_off,
                message: l.txListDetailMissing,
                actionLabel: l.txListDetailBack,
                onAction: _leave,
              ),
            ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.view, {required this.onApprove, required this.onReject});
  final TxView view;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final t = view.tx;
    final plan = view.plan;
    final transfer = t.kind == TxKind.transfer;
    final statement = t.statementMonth;
    final due = statement == null
        ? null
        : ref.watch(cardProvider(t.accountId)).value?.cycle?.dueDate(statement);

    return ListView(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xxl),
      children: [
        Row(
          children: [
            IconBubble(
              icon: transfer ? 'transfer' : view.category!.icon,
              color: transfer ? 'slate' : view.category!.color,
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Text(
                transfer
                    ? '${view.account.name} → ${view.toAccount!.name}'
                    : view.category!.name,
                style: context.text.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: Gap.md),
        // Çok büyük yazıda sayı ortasından bölünmesin diye bir alt başlık rolü kullanılır.
        AmountText.tx(t.amount, t.kind,
            style: _largeText(context)
                ? context.text.headlineMedium
                : context.text.displaySmall),
        if (plan != null)
          Text(l.txInstallmentOf(t.installmentNo!, plan.count),
              style: context.text.bodyLarge!.copyWith(color: context.colors.secondaryText)),
        const SizedBox(height: Gap.lg),
        if (t.status == TxStatus.pending) ...[
          _PendingCard(onApprove: onApprove, onReject: onReject),
          const SizedBox(height: Gap.md),
        ],
        SectionCard(
          padding: const EdgeInsets.symmetric(vertical: Gap.sm),
          child: Column(
            children: [
              _Field(l.txListKind, switch (t.kind) {
                TxKind.income => l.commonIncome,
                TxKind.expense => l.commonExpense,
                TxKind.transfer => l.commonTransfer,
              }),
              if (transfer) ...[
                _Field(l.txListDetailFrom, view.account.name),
                _Field(l.txListDetailTo, view.toAccount!.name),
              ] else ...[
                _Field(l.commonCategory, view.category!.name),
                _Field(l.commonAccount, view.account.name),
              ],
              // Taksidin tarihi alışveriş günü değil, ekstresinin kesim günüdür.
              _Field(plan == null ? l.commonDate : l.txListDetailClosing, t.occurredOn.long),
              if (statement != null) _Field(l.txListDetailStatement, statement.label),
              if (due != null) _Field(l.txListDetailDue, due.long),
              if (t.note.isNotEmpty) _Field(l.commonNote, t.note),
              if (t.recurringRuleId case final ruleId?) _RuleField(ruleId),
              _Field(l.txListDetailStatus, switch (t.status) {
                TxStatus.posted => l.txListDetailPosted,
                TxStatus.planned => l.txPlanned,
                TxStatus.pending => l.txListDetailPending,
              }),
            ],
          ),
        ),
        if (plan != null) ...[
          SectionHeader(l.txListDetailPlan),
          SectionCard(
            padding: const EdgeInsets.symmetric(vertical: Gap.sm),
            child: Column(
              children: [
                _Field(l.txListDetailPlanTotal, Money.format(plan.totalAmount),
                    spoken: Money.spoken(plan.totalAmount)),
                _Field(l.txListDetailPlanCount, '${plan.count}'),
                _Field(l.txListDetailPlanDate, plan.purchaseDate.long),
              ],
            ),
          ),
          SectionHeader(l.txListDetailSchedule),
          AsyncView(
            value: ref.watch(installmentsProvider(plan.id)),
            builder: (context, list) => SectionCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final i in list) _InstallmentRow(i, current: i.id == t.id),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PendingCard extends StatelessWidget {
  const _PendingCard({required this.onApprove, required this.onReject});
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.txListDetailPending, style: context.text.titleMedium),
          Text(l.txListDetailPendingHint, style: context.text.bodyMedium),
          const SizedBox(height: Gap.md),
          Row(
            children: [
              Expanded(
                  child: OutlinedButton(onPressed: onReject, child: Text(l.txListDetailReject))),
              const SizedBox(width: Gap.md),
              Expanded(
                  child: FilledButton(onPressed: onApprove, child: Text(l.txListDetailApprove))),
            ],
          ),
        ],
      ),
    );
  }
}

bool _largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 22;

/// Etiket–değer satırı; büyük yazıda alt alta.
class _Field extends StatelessWidget {
  const _Field(this.label, this.value, {this.spoken, this.onTap});
  final String label;
  final String value;
  final String? spoken;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = Text(label,
        style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText, height: 24 / 14));
    final plain = Text(value, semanticsLabel: spoken, style: context.text.bodyLarge);
    final text = onTap == null
        ? plain
        : Row(children: [
            Expanded(child: plain),
            Icon(Icons.chevron_right, color: context.colors.secondaryText),
          ]);
    final content = _largeText(context)
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, text])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 2, child: name),
              const SizedBox(width: Gap.md),
              Expanded(flex: 4, child: text),
            ],
          );
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: onTap == null ? 0 : 48),
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
          alignment: Alignment.centerLeft,
          child: content,
        ),
      ),
    );
  }
}

class _RuleField extends ConsumerWidget {
  const _RuleField(this.ruleId);
  final String ruleId;

  static String _every(L10n l, RecurringRule r) => switch (r.frequency) {
        Frequency.daily => l.txListDetailDaily(r.interval),
        Frequency.weekly => l.txListDetailWeekly(r.interval),
        Frequency.monthly => l.txListDetailMonthly(r.interval),
        Frequency.yearly => l.txListDetailYearly(r.interval),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final rules = ref.watch(rulesProvider).value;
    if (rules == null) return const SizedBox.shrink();
    final rule = rules.where((r) => r.rule.id == ruleId).firstOrNull?.rule;
    return rule == null
        ? _Field(l.txListDetailRecurring, l.txListDetailRuleDeleted)
        : _Field(l.txListDetailRecurring, _every(l, rule),
            onTap: () => context.push(Routes.recurringEdit(ruleId)));
  }
}

class _InstallmentRow extends StatelessWidget {
  const _InstallmentRow(this.tx, {required this.current});
  final Tx tx;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final large = _largeText(context);
    final posted = tx.status == TxStatus.posted;
    final secondary = context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);

    final amount = Column(
      crossAxisAlignment: large ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        AmountText(tx.amount, style: context.text.titleMedium),
        Text(posted ? l.txListDetailInBill : l.txListDetailUpcoming, style: secondary),
      ],
    );
    return Semantics(
      selected: current,
      child: MergeSemantics(
        child: Container(
          color: current ? context.scheme.primaryContainer : null,
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Icon(posted ? Icons.check_circle : Icons.schedule,
                    size: 20,
                    color: posted ? context.scheme.primary : context.colors.secondaryText),
              ),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.txListDetailInstallment(tx.installmentNo!),
                        style: context.text.bodyLarge),
                    Text(tx.statementMonth!.label, style: secondary),
                    if (large) amount,
                  ],
                ),
              ),
              if (!large) ...[const SizedBox(width: Gap.sm), amount],
            ],
          ),
        ),
      ),
    );
  }
}
