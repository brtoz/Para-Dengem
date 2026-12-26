import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../data/repositories/models.dart';
import 'account_widgets.dart';

class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  /// Sıralama kipindeki yerel sıra; akış yenilenene kadar satırlar geri zıplamasın.
  List<String>? _order;

  void _move(int from, int to) {
    setState(() => _order!.insert(to, _order!.removeAt(from)));
    ref.read(accountRepoProvider).reorder(List.of(_order!));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final all = ref.watch(allBalancesProvider);
    final open = [...?all.value?.where((b) => !b.account.isArchived)];
    final reordering = _order != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.accTitle),
        actions: [
          if (reordering)
            TextButton(
              onPressed: () => setState(() => _order = null),
              child: Text(l.accReorderDone),
            )
          else if (open.length > 1)
            IconButton(
              tooltip: l.accReorder,
              icon: const Icon(Icons.swap_vert),
              onPressed: () => setState(() => _order = [for (final b in open) b.account.id]),
            ),
          const SizedBox(width: Gap.xs),
        ],
      ),
      floatingActionButton: reordering || (all.value?.isEmpty ?? true)
          ? null
          : FloatingActionButton.extended(
              onPressed: () => context.push(Routes.accountNew()),
              icon: const Icon(Icons.add),
              label: Text(l.accAdd),
            ),
      body: AsyncView(
        value: all,
        builder: (context, list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: KeseIcons.account['wallet'],
              message: l.accEmpty,
              actionLabel: l.accAdd,
              onAction: () => context.push(Routes.accountNew()),
            );
          }
          return reordering
              ? _ReorderList(
                  items: [
                    for (final id in _order!) ...open.where((b) => b.account.id == id),
                  ],
                  onMove: _move,
                )
              : _AccountList(
                  open: open,
                  archived: [...list.where((b) => b.account.isArchived)],
                );
        },
      ),
    );
  }
}

class _AccountList extends StatelessWidget {
  const _AccountList({required this.open, required this.archived});
  final List<AccountBalance> open;
  final List<AccountBalance> archived;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cards = open.where((b) => b.isCard);
    return ListView(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, 104),
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.accTotalAssets, style: context.text.bodyMedium),
              AmountText(
                open.where((b) => !b.isCard).fold(0, (s, b) => s + b.balance),
                style: context.text.displaySmall,
              ),
            ],
          ),
        ),
        if (cards.isNotEmpty) ...[
          const SizedBox(height: Gap.sm),
          AmountRow(label: l.accTotalCardDebt, kurus: cards.fold(0, (s, b) => s + b.debt)),
        ],
        const SizedBox(height: Gap.xl),
        if (open.isEmpty) Text(l.accNoOpen, style: context.text.bodyLarge),
        for (final b in open) ...[_AccountCard(b), const SizedBox(height: Gap.md)],
        if (archived.isNotEmpty)
          ExpansionTile(
            title: Text(l.accArchivedSection(archived.length)),
            shape: const Border(),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            children: [for (final b in archived) _ArchivedRow(b)],
          ),
      ],
    );
  }
}

void _openAccount(BuildContext context, AccountBalance b) => context
    .push(b.isCard ? Routes.card(b.account.id) : Routes.accountEdit(b.account.id));

class _AccountCard extends StatelessWidget {
  const _AccountCard(this.item);
  final AccountBalance item;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = item.account;
    final limit = item.availableLimit;
    final large = isLargeText(context);
    final overpaid = item.debt < 0;
    final amount = Column(
      crossAxisAlignment: large ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      children: [
        AmountText(item.isCard ? item.debt.abs() : item.balance),
        if (item.isCard)
          Text(overpaid ? l.accOverpaid : l.accDebt, style: context.text.bodySmall),
      ],
    );
    return MergeSemantics(
      child: SectionCard(
        onTap: () => _openAccount(context, item),
        child: Column(
          children: [
            Row(
              children: [
                IconBubble(icon: a.icon, color: a.color),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.name, style: context.text.titleMedium),
                      Text(accountTypeLabel(l, a.type), style: context.text.bodySmall),
                      if (large) amount,
                    ],
                  ),
                ),
                if (!large) ...[const SizedBox(width: Gap.sm), amount],
              ],
            ),
            if (limit != null) ...[
              const Padding(padding: EdgeInsets.symmetric(vertical: Gap.md), child: Divider()),
              AmountRow(
                label: l.accAvailableLimit,
                kurus: limit,
                caption: limit < 0 ? l.cardLimitExceeded : null,
                captionIcon: KeseIcons.warning,
              ),
            ],
            if (item.isCard && item.card == null) ...[
              const SizedBox(height: Gap.md),
              Row(
                children: [
                  Icon(KeseIcons.warning, size: 20, color: context.colors.warning),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                      child: Text(l.accSettingsMissing, style: context.text.bodyMedium)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ArchivedRow extends ConsumerWidget {
  const _ArchivedRow(this.item);
  final AccountBalance item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = item.account;
    return Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: InkWell(
              onTap: () => _openAccount(context, item),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Gap.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.name, style: context.text.bodyLarge),
                    AmountText(item.balance,
                        style: context.text.bodyMedium, color: context.colors.secondaryText),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: Gap.sm),
        Flexible(
          child: TextButton(
            onPressed: () => guardDomain(context, () async {
              await ref.read(accountRepoProvider).setArchived(a.id, false);
              if (context.mounted) showMessage(context, context.l10n.accUnarchived);
            }),
            child: Text(context.l10n.commonUnarchive, textAlign: TextAlign.end),
          ),
        ),
      ],
    );
  }
}

/// Sürüklemenin yanında tek dokunuşluk oklar da vardır (WCAG 2.5.7).
class _ReorderList extends StatelessWidget {
  const _ReorderList({required this.items, required this.onMove});
  final List<AccountBalance> items;
  final void Function(int from, int to) onMove;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ReorderableListView(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xl),
      header: Padding(
        padding: const EdgeInsets.only(bottom: Gap.lg),
        child: Text(l.accReorderHint,
            style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText)),
      ),
      onReorderItem: onMove,
      children: [
        for (final (i, b) in items.indexed)
          Padding(
            key: ValueKey(b.account.id),
            padding: const EdgeInsets.only(bottom: Gap.md),
            child: SectionCard(
              padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.xs, Gap.sm),
              child: Row(
                children: [
                  if (!isLargeText(context)) ...[
                    IconBubble(icon: b.account.icon, color: b.account.color),
                    const SizedBox(width: Gap.md),
                  ],
                  Expanded(child: Text(b.account.name, style: context.text.titleMedium)),
                  IconButton(
                    tooltip: l.accMoveUp(b.account.name),
                    icon: const Icon(Icons.keyboard_arrow_up),
                    onPressed: i == 0 ? null : () => onMove(i, i - 1),
                  ),
                  IconButton(
                    tooltip: l.accMoveDown(b.account.name),
                    icon: const Icon(Icons.keyboard_arrow_down),
                    onPressed: i == items.length - 1 ? null : () => onMove(i, i + 1),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
