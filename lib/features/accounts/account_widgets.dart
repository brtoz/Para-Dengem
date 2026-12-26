import 'package:material_ui/material_ui.dart';

import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../data/db/tables.dart';
import '../../l10n/app_localizations.dart';

String accountTypeLabel(L10n l, AccountType t) => switch (t) {
      AccountType.cash => l.accTypeCash,
      AccountType.bank => l.accTypeBank,
      AccountType.creditCard => l.accTypeCard,
      AccountType.savings => l.accTypeSavings,
    };

/// Büyük yazı ölçeğinde tutarlar yana değil alta dizilir (§6.3).
bool isLargeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 22;

/// Solda etiket, sağda tutar; sığmazsa tutar alt satıra iner.
class AmountRow extends StatelessWidget {
  const AmountRow({
    super.key,
    required this.label,
    required this.kurus,
    this.caption,
    this.captionIcon,
    this.style,
  });
  final String label;
  final int kurus;
  final String? caption;
  final IconData? captionIcon;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: Gap.lg,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: context.text.bodyLarge),
                  if (caption != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (captionIcon != null) ...[
                          Icon(captionIcon, size: 16, color: context.colors.warning),
                          const SizedBox(width: Gap.xs),
                        ],
                        Flexible(child: Text(caption!, style: context.text.bodySmall)),
                      ],
                    ),
                ],
              ),
              AmountText(kurus, style: style),
            ],
          ),
        ),
      );
}

/// Uyarı/bilgi kutusu ve isteğe bağlı eylemi.
class NoticeCard extends StatelessWidget {
  const NoticeCard({
    super.key,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });
  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon,
                    color: icon == KeseIcons.warning
                        ? context.colors.warning
                        : context.colors.secondaryText),
                const SizedBox(width: Gap.md),
                Expanded(child: Text(message, style: context.text.bodyLarge)),
              ],
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: Gap.md),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      );
}
