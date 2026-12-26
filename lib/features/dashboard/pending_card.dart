import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../app/widgets/tx_tile.dart';
import '../../data/repositories/models.dart';

/// Onay bekleyen tekrarlayanlar (US-05). [items] boşken hiçbir şey çizmez.
class PendingCard extends ConsumerStatefulWidget {
  const PendingCard(this.items, {super.key});
  final List<TxView> items;

  @override
  ConsumerState<PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends ConsumerState<PendingCard> {
  static const _collapsed = 3;
  bool _expanded = false;
  final _busy = <String>{};

  /// Aynı kayıt üzerinde ikinci dokunuşu yok sayar.
  Future<bool> _run(Iterable<String> ids, Future<void> Function() action) async {
    final mine = ids.toSet();
    if (mine.any(_busy.contains)) return false;
    setState(() => _busy.addAll(mine));
    try {
      return await guardDomain(context, action);
    } finally {
      _busy.removeAll(mine);
      if (mounted) setState(() {});
    }
  }

  /// Son kayıt işlenince bu kart kaldırılır; iletiler kalıcı bir bağlamda gösterilir.
  BuildContext get _host => Navigator.of(context).context;

  Future<void> _confirm(List<String> ids) async {
    final host = _host;
    final repo = ref.read(transactionRepoProvider);
    final ok = await _run(ids, () async {
      for (final id in ids) {
        await repo.confirmPending(id);
      }
    });
    if (ok && host.mounted) showMessage(host, host.l10n.dashPendingConfirmed(ids.length));
  }

  Future<void> _confirmAll() async {
    final l = context.l10n;
    final ids = [for (final v in widget.items) v.tx.id];
    final yes = await confirm(
      context,
      title: l.dashPendingConfirmAllTitle(ids.length),
      message: l.dashPendingConfirmAllMessage,
      confirmLabel: l.dashPendingConfirmAll,
    );
    if (yes && mounted) await _confirm(ids);
  }

  Future<void> _reject(String id) async {
    final host = _host;
    final repo = ref.read(transactionRepoProvider);
    late final List<String> deleted;
    final ok = await _run([id], () async => deleted = await repo.delete(id));
    if (ok && host.mounted) {
      showUndo(host, host.l10n.dashPendingRejected, () => repo.restore(deleted));
    }
  }

  static String _nameOf(TxView v) => v.category?.name ?? v.toAccount?.name ?? '';

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final shown = _expanded ? items : items.take(_collapsed).toList();
    final hidden = items.length - shown.length;

    return Padding(
      padding: const EdgeInsets.only(top: Gap.md),
      child: SectionCard(
        padding: const EdgeInsets.only(top: Gap.xs, bottom: Gap.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: Gap.lg, right: Gap.xs),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(l.dashPendingCount(items.length),
                          style: context.text.titleMedium),
                    ),
                    if (items.length > 1)
                      TextButton(
                        onPressed: _busy.isEmpty ? _confirmAll : null,
                        child: Text(l.dashPendingConfirmAll),
                      ),
                  ],
                ),
              ),
            ),
            for (final (i, v) in shown.indexed) ...[
              if (i > 0) const Divider(indent: Gap.lg, endIndent: Gap.lg),
              TxTile(v, showDate: true, onTap: () => context.push(Routes.tx(v.tx.id))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: Gap.sm,
                  children: [
                    TextButton(
                      onPressed: _busy.contains(v.tx.id) ? null : () => _reject(v.tx.id),
                      child: Text(l.dashPendingReject,
                          semanticsLabel: '${l.dashPendingReject}: ${_nameOf(v)}'),
                    ),
                    OutlinedButton(
                      onPressed: _busy.contains(v.tx.id) ? null : () => _confirm([v.tx.id]),
                      child: Text(l.dashPendingConfirm,
                          semanticsLabel: '${l.dashPendingConfirm}: ${_nameOf(v)}'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.sm),
            ],
            if (hidden > 0)
              TextButton(
                onPressed: () => setState(() => _expanded = true),
                child: Text(l.dashPendingShowAll(hidden)),
              ),
          ],
        ),
      ),
    );
  }
}
