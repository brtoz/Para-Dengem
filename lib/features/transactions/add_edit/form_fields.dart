import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../app/widgets/amount.dart';
import '../../../app/widgets/common.dart';
import '../../../core/date/local_date.dart';
import '../../../data/repositories/models.dart';

/// Yazı büyütülmüşse yan yana duran denetimler alt alta dizilir.
bool isLargeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(16) > 22;

/// Büyük yazıda dikey dizilebilen, düğmelerle aynı köşeli bölmeli seçici.
class Segments<T> extends StatelessWidget {
  const Segments({super.key, required this.options, required this.selected, required this.onChanged});
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<T>(
        direction: isLargeText(context) ? Axis.vertical : Axis.horizontal,
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: Gap.sm, vertical: Gap.md),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button)),
        ),
        segments: [for (final (v, label) in options) ButtonSegment(value: v, label: Text(label))],
        selected: {selected},
        onSelectionChanged: (s) => onChanged(s.first),
      );
}

/// Dokununca seçim sayfası açan, metin alanı görünümünde satır.
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.child,
    required this.onTap,
    this.errorText,
  });
  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final String? errorText;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          button: true,
          enabled: onTap != null,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(Radii.button),
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: label,
                enabled: onTap != null,
                errorText: errorText,
                suffixIcon: const Icon(Icons.expand_more),
              ),
              child: child,
            ),
          ),
        ),
      );
}

/// Alttan açılan tek seçimli liste.
Future<T?> pickFromSheet<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required T? selected,
  required Widget Function(BuildContext, T) titleOf,
  Widget Function(BuildContext, T)? subtitleOf,
  Widget Function(BuildContext, T)? leadingOf,
}) {
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
            child: Semantics(header: true, child: Text(title, style: context.text.titleLarge)),
          ),
          const SizedBox(height: Gap.sm),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.only(bottom: Gap.lg + MediaQuery.paddingOf(context).bottom),
              children: [
                for (final o in options)
                  ListTile(
                    leading: leadingOf?.call(context, o),
                    title: titleOf(context, o),
                    subtitle: subtitleOf?.call(context, o),
                    selected: o == selected,
                    trailing: o == selected ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(context, o),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class AccountPickerField extends StatelessWidget {
  const AccountPickerField({
    super.key,
    required this.label,
    required this.accounts,
    required this.selected,
    required this.onChanged,
    this.errorText,
  });
  final String label;
  final List<AccountBalance> accounts;
  final AccountBalance? selected;
  final ValueChanged<String> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = selected?.account;
    return PickerField(
      label: label,
      errorText: errorText,
      onTap: () async {
        final id = await pickFromSheet<String>(
          context,
          title: label,
          options: [for (final b in accounts) b.account.id],
          selected: a?.id,
          leadingOf: (_, id) {
            final o = _of(id).account;
            return IconBubble(icon: o.icon, color: o.color);
          },
          titleOf: (_, id) => Text(_of(id).account.name),
          subtitleOf: (context, id) {
            final o = _of(id);
            return Wrap(spacing: Gap.sm, children: [
              AmountText(o.balance,
                  style: context.text.bodyMedium, color: context.colors.secondaryText),
              if (o.account.isArchived) Text(l.txFormArchived),
            ]);
          },
        );
        if (id != null) onChanged(id);
      },
      child: a == null
          ? Text(l.txFormChooseAccount,
              style: context.text.bodyLarge!.copyWith(color: context.colors.secondaryText))
          : Row(children: [
              IconBubble(icon: a.icon, color: a.color, size: 24),
              const SizedBox(width: Gap.sm),
              Expanded(
                child: Text(a.isArchived ? '${a.name} · ${l.txFormArchived}' : a.name,
                    style: context.text.bodyLarge),
              ),
            ]),
    );
  }

  AccountBalance _of(String id) => accounts.firstWhere((b) => b.account.id == id);
}

/// "Bugün", "Dün" ve başka bir gün için seçici.
class DateChips extends StatelessWidget {
  const DateChips({super.key, required this.value, required this.today, required this.onChanged});
  final LocalDate value;
  final LocalDate today;
  final ValueChanged<LocalDate> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final yesterday = today.addDays(-1);
    final other = value != today && value != yesterday;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.commonDate, style: context.text.titleSmall),
        const SizedBox(height: Gap.xs),
        Wrap(
          spacing: Gap.sm,
          runSpacing: Gap.xs,
          children: [
            ChoiceChip(
              label: Text(l.txFormToday),
              showCheckmark: false,
              selected: value == today,
              onSelected: (_) => onChanged(today),
            ),
            ChoiceChip(
              label: Text(l.txFormYesterday),
              showCheckmark: false,
              selected: value == yesterday,
              onSelected: (_) => onChanged(yesterday),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.calendar_today_outlined),
              label: Text(other ? value.short : l.txFormPickDate),
              showCheckmark: false,
              selected: other,
              onSelected: (_) async {
                FocusScope.of(context).unfocus();
                final d = await pickDate(context, initial: value);
                if (d != null) onChanged(d);
              },
            ),
          ],
        ),
        if (value > today)
          Text(l.txFormFutureDate,
              style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText)),
      ],
    );
  }
}

/// Karar değil bilgi veren, nötr zeminli kutu.
class NoticeCard extends StatelessWidget {
  const NoticeCard(this.message, {super.key, this.actionLabel, this.onAction});
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => SectionCard(
        padding: const EdgeInsets.all(Gap.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 20, color: context.colors.secondaryText),
                const SizedBox(width: Gap.sm),
                Expanded(child: Text(message, style: context.text.bodyMedium)),
              ],
            ),
            if (actionLabel != null) ...[
              const SizedBox(height: Gap.sm),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      );
}
