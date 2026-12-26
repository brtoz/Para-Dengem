import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import 'recurring_text.dart';

/// Etiketli açılır liste; [value] listede yoksa boş görünür.
class DropdownField<T> extends StatelessWidget {
  const DropdownField({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.errorText,
  });
  final String label;
  final T? value;
  final List<(T, Widget)> items;
  final ValueChanged<T> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final selected = items.any((i) => i.$1 == value) ? value : null;
    return MergeSemantics(
      child: InputDecorator(
        isEmpty: selected == null,
        decoration: InputDecoration(
          labelText: label,
          errorText: errorText,
          contentPadding: EdgeInsets.symmetric(
              horizontal: Gap.md, vertical: context.largeText ? Gap.md : Gap.xs),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: selected,
            isExpanded: true,
            // Büyük yazıda satır yüksekliği içeriğe göre artar.
            itemHeight: null,
            style: context.text.bodyLarge,
            items: [
              for (final (v, child) in items) DropdownMenuItem(value: v, child: child),
            ],
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ),
      ),
    );
  }
}

class IconLabel extends StatelessWidget {
  const IconLabel({super.key, required this.icon, required this.color, required this.label});
  final String icon;
  final String color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          IconBubble(icon: icon, color: color, size: 32),
          const SizedBox(width: Gap.md),
          Expanded(child: Text(label)),
        ],
      );
}

class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.text,
    required this.onTap,
    this.errorText,
    this.clearTooltip,
    this.onClear,
  });
  final String label;
  final String text;
  final VoidCallback onTap;
  final String? errorText;
  final String? clearTooltip;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.button),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              errorText: errorText,
              suffixIcon: onClear == null
                  ? const Icon(Icons.calendar_today_outlined)
                  : IconButton(
                      tooltip: clearTooltip, icon: const Icon(Icons.close), onPressed: onClear),
            ),
            child: Text(text, style: context.text.bodyLarge),
          ),
        ),
      );
}

/// Tam genişlikte tek seçim; büyük yazıda sözcükler bölünmesin diye çiplere döner.
class ChoiceSegments<T> extends StatelessWidget {
  const ChoiceSegments({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.semanticLabel,
  });
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: semanticLabel,
        child: context.largeText
            ? Wrap(
                spacing: Gap.sm,
                runSpacing: Gap.sm,
                children: [
                  for (final (v, text) in options)
                    ChoiceChip(
                      label: Text(text, style: context.text.labelLarge),
                      selected: v == value,
                      onSelected: (_) => onChanged(v),
                    ),
                ],
              )
            : SegmentedButton<T>(
                expandedInsets: EdgeInsets.zero,
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: Gap.xs),
                ),
                segments: [
                  for (final (v, text) in options) ButtonSegment(value: v, label: Text(text)),
                ],
                selected: {value},
                onSelectionChanged: (s) => onChanged(s.first),
              ),
      );
}
