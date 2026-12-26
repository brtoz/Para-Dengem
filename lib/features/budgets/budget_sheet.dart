import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../core/date/local_date.dart';
import '../../core/money/money.dart';
import '../../data/db/database.dart';

Future<Category?> showCategoryPicker(BuildContext context, List<Category> categories) =>
    showModalBottomSheet<Category>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: Gap.screen,
              child: Semantics(
                header: true,
                child: Text(context.l10n.budPickCategory, style: context.text.titleLarge),
              ),
            ),
            const SizedBox(height: Gap.sm),
            for (final c in categories)
              ListTile(
                leading: IconBubble(icon: c.icon, color: c.color),
                title: Text(c.name),
                onTap: () => Navigator.pop(context, c),
              ),
          ],
        ),
      ),
    );

/// Limit belirleme/düzenleme. [category] boşsa toplam bütçe, [current] boşsa yeni limit.
Future<void> showLimitSheet(
  BuildContext context,
  WidgetRef ref, {
  required YearMonth month,
  Category? category,
  int? current,
}) async {
  // Öneri sayfa açılmadan okunur; açıldıktan sonra içerik zıplamaz.
  final average = await ref
      .read(budgetRepoProvider)
      .suggestion(categoryId: category?.id, month: month);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) =>
        _LimitSheet(month: month, category: category, current: current, average: average ?? 0),
  );
}

class _LimitSheet extends ConsumerStatefulWidget {
  const _LimitSheet({
    required this.month,
    required this.category,
    required this.current,
    required this.average,
  });
  final YearMonth month;
  final Category? category;
  final int? current;
  final int average;

  @override
  ConsumerState<_LimitSheet> createState() => _LimitSheetState();
}

class _LimitSheetState extends ConsumerState<_LimitSheet> {
  late final _amount = TextEditingController(text: amountFieldText(widget.current ?? 0));
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _write(int amount) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(budgetRepoProvider)
          .setLimit(categoryId: widget.category?.id, month: widget.month, amount: amount);
      // Kapanış hareketi sürerken ikinci dokunuş kabul edilmesin diye `_busy` açık kalır.
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      rethrow;
    }
  }

  Future<void> _save() async {
    final amount = Money.parse(_amount.text) ?? 0;
    if (amount == 0) {
      setState(() => _error = context.l10n.errAmountRequired);
      return;
    }
    await _write(amount);
  }

  Future<void> _remove() async {
    final l = context.l10n;
    final ok = await confirm(
      context,
      title: l.budRemoveTitle,
      message: l.budRemoveMessage(widget.month.label),
      confirmLabel: l.budRemoveConfirm,
      destructive: true,
    );
    if (ok && mounted) await _write(0);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final past = widget.month < ref.watch(todayProvider).yearMonth;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          Gap.lg,
          0,
          Gap.lg,
          Gap.lg +
              MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (widget.category case final c?) ...[
                IconBubble(icon: c.icon, color: c.color),
                const SizedBox(width: Gap.md),
              ],
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(widget.category?.name ?? l.budTotal, style: context.text.titleLarge),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.lg),
          AmountField(
            controller: _amount,
            label: l.budMonthlyLimit,
            large: true,
            autofocus: true,
            errorText: _error,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          if (widget.average > 0) ...[
            const SizedBox(height: Gap.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() {
                  _amount.text = amountFieldText(widget.average);
                  _error = null;
                }),
                child: Text(l.budUseAverage(Money.format(widget.average))),
              ),
            ),
          ],
          const SizedBox(height: Gap.sm),
          Text(
            [l.budFromMonth(widget.month.label), if (past) l.budLaterKept].join(' '),
            style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText),
          ),
          const SizedBox(height: Gap.xl),
          FilledButton(onPressed: _busy ? null : _save, child: Text(l.commonSave)),
          if (widget.current != null) ...[
            const SizedBox(height: Gap.sm),
            TextButton(
              onPressed: _busy ? null : _remove,
              style: TextButton.styleFrom(foregroundColor: context.scheme.error),
              child: Text(l.budRemove),
            ),
          ],
        ],
      ),
    );
  }
}
