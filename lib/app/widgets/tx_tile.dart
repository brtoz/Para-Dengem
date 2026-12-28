import 'package:material_ui/material_ui.dart';

import '../../data/db/database.dart';
import '../../data/repositories/models.dart';
import '../theme/icons.dart';
import '../theme/tokens.dart';
import 'amount.dart';
import 'common.dart';

/// İşlem satırı (§6.5): ikon · kategori + not · tutar + hesap. En az 56 dp.
/// Transfer tek satırdır: "A → B".
class TxTile extends StatelessWidget {
  const TxTile(this.view, {super.key, this.onTap, this.showDate = false});
  final TxView view;
  final VoidCallback? onTap;

  /// Güne göre gruplanmayan listelerde alt satıra tarih ekler.
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = view.tx;
    final transfer = t.kind == TxKind.transfer;
    final title = transfer
        ? '${view.account.name} → ${view.toAccount?.name ?? ''}'
        : view.category?.name ?? '';
    final details = [
      if (showDate) t.occurredOn.dayMonth,
      if (view.plan != null) l.txInstallmentOf(t.installmentNo!, view.plan!.count),
      if (t.status == TxStatus.planned) l.txPlanned,
      if (t.note.isNotEmpty) t.note,
    ].join(' · ');

    // Büyük yazıda tutar alt satıra iner; kısaltılmaz, küçültülmez (§6.3).
    final large = MediaQuery.textScalerOf(context).scale(16) > 22;
    final amount = Column(
      crossAxisAlignment: large ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                switch (t.kind) {
                  TxKind.income => AppIcons.income,
                  TxKind.expense => AppIcons.expense,
                  TxKind.transfer => AppIcons.transfer,
                },
                size: 16,
                color: switch (t.kind) {
                  TxKind.income => context.colors.income,
                  TxKind.expense => context.colors.expense,
                  TxKind.transfer => context.colors.transfer,
                },
              ),
            ),
            const SizedBox(width: Gap.xs),
            Flexible(child: AmountText.tx(t.amount, t.kind)),
          ],
        ),
        if (!transfer)
          large
              ? Text(view.account.name, style: context.text.bodySmall)
              // Uzun hesap adı kategoriyi ve tutarı sıkıştırmasın.
              : ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .4),
                  child: Text(view.account.name,
                      style: context.text.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
      ],
    );
    final description = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: context.text.bodyLarge),
        if (details.isNotEmpty)
          Text(details,
              style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        if (large) amount,
      ],
    );

    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
            child: Row(
              children: [
                IconBubble(
                  icon: transfer ? 'transfer' : view.category?.icon ?? 'more',
                  color: transfer ? 'slate' : view.category?.color ?? 'slate',
                ),
                const SizedBox(width: Gap.md),
                Expanded(child: description),
                if (!large) ...[const SizedBox(width: Gap.sm), amount],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
