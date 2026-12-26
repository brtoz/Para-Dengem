import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../data/db/tables.dart';
import '../../data/repositories/models.dart';
import '../../data/repositories/recurring_repo.dart';
import 'recurring_text.dart';

class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final rules = ref.watch(rulesProvider);
    void add() => context.push(Routes.recurringNew);
    return Scaffold(
      appBar: AppBar(title: Text(l.recTitle)),
      body: AsyncView(
        value: rules,
        builder: (context, list) => list.isEmpty
            ? EmptyState(
                icon: Icons.event_repeat_outlined,
                message: l.recEmpty,
                actionLabel: l.recAdd,
                onAction: add,
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, 88),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: Gap.md),
                itemBuilder: (_, i) => _RuleCard(list[i], key: ValueKey(list[i].rule.id)),
              ),
      ),
      floatingActionButton: rules.value?.isNotEmpty ?? false
          ? FloatingActionButton.extended(
              onPressed: add, icon: const Icon(Icons.add), label: Text(l.recAdd))
          : null,
    );
  }
}

enum _Action { edit, delete }

class _RuleCard extends ConsumerStatefulWidget {
  const _RuleCard(this.view, {super.key});
  final RuleView view;

  @override
  ConsumerState<_RuleCard> createState() => _RuleCardState();
}

class _RuleCardState extends ConsumerState<_RuleCard> {
  bool _busy = false;

  Future<void> _setPaused(bool paused) async {
    setState(() => _busy = true);
    await guardDomain(context,
        () => ref.read(recurringRepoProvider).setPaused(widget.view.rule.id, paused));
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _delete() async {
    final l = context.l10n;
    // Kart silinince bu bağlam ölür; mesaj ekranınkiyle gösterilir.
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(recurringRepoProvider);
    if (!await confirm(context,
        title: l.recDeleteTitle,
        message: l.recDeleteMessage,
        confirmLabel: l.commonDelete,
        destructive: true)) {
      return;
    }
    await repo.delete(widget.view.rule.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l.recDeleted)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final v = widget.view;
    final r = v.rule;
    final today = ref.watch(todayProvider);
    final schedule = RecurringRepo.recurrenceOf(r);
    final ended = schedule.nextAfter(today.addDays(-1)) == null || (!r.isPaused && v.next == null);
    final transfer = r.templateKind == TxKind.transfer;
    final secondary = context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);
    final title = ruleTitle(v);
    void edit() => context.push(Routes.recurringEdit(r.id));

    return SectionCard(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.xs, Gap.sm),
      onTap: edit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(right: Gap.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBubble(
                    icon: transfer ? 'transfer' : v.category?.icon ?? 'more',
                    color: transfer ? 'slate' : v.category?.color ?? 'slate',
                  ),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: Gap.sm,
                          children: [
                            Text(title, style: context.text.titleMedium),
                            AmountText.tx(r.amount, r.templateKind),
                          ],
                        ),
                        Text(scheduleText(l, schedule), style: context.text.bodyMedium),
                        Text(
                          [
                            r.mode == RecurringMode.auto ? l.recAuto : l.recConfirm,
                            if (!transfer) v.account.name,
                          ].join(' · '),
                          style: secondary,
                        ),
                        if (r.note.isNotEmpty)
                          Text(r.note,
                              style: secondary, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  ended
                      ? l.recEnded
                      : r.isPaused
                          ? l.recPaused
                          : l.recNext(nearDate(v.next!, today)),
                  style: context.text.titleSmall!.copyWith(
                      color: ended || r.isPaused ? context.colors.secondaryText : null),
                ),
              ),
              const SizedBox(width: Gap.sm),
              if (!ended)
                Semantics(
                  label: l.recActiveLabel(title),
                  child: Switch(
                    value: !r.isPaused,
                    onChanged: _busy ? null : (on) => _setPaused(!on),
                  ),
                ),
              PopupMenuButton<_Action>(
                tooltip: l.recMenu(title),
                onSelected: (a) => switch (a) {
                  _Action.edit => edit(),
                  _Action.delete => _delete(),
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: _Action.edit, child: Text(l.commonEdit)),
                  PopupMenuItem(value: _Action.delete, child: Text(l.commonDelete)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
