import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../app/widgets/common.dart';
import '../../../data/db/database.dart';

/// İkon + etiketli kategori ızgarası (§6.5). [leadId] başta durur; seçim değişince
/// kutular yer değiştirmesin diye formun açılışında belirlenir.
class CategoryGrid extends StatefulWidget {
  const CategoryGrid({
    super.key,
    required this.categories,
    required this.leadId,
    required this.selectedId,
    required this.onSelected,
  });
  final List<Category> categories;
  final String? leadId;
  final String? selectedId;
  final ValueChanged<String> onSelected;

  @override
  State<CategoryGrid> createState() => _CategoryGridState();
}

class _CategoryGridState extends State<CategoryGrid> {
  static const _collapsed = 12;
  static const _tilePadding = Gap.xs;
  bool _expanded = false;

  /// Hiçbir etiketin sözcüğü bölünmeyecek en çok sütun (en fazla 4, en az 2).
  int _columns(BuildContext context, double width, Iterable<String> labels, TextStyle style) {
    final painter = TextPainter(
        textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context));
    var widest = 0.0;
    for (final word in labels.expand((l) => l.split(' '))) {
      painter
        ..text = TextSpan(text: word, style: style)
        ..layout();
      if (painter.width > widest) widest = painter.width;
    }
    painter.dispose();
    for (var n = 4; n > 2; n--) {
      // 2 dp: seçili kutunun kenarlığı.
      if ((width - (n - 1) * Gap.sm) / n - 2 * _tilePadding - 2 >= widest) return n;
    }
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final all = [
      ...widget.categories.where((c) => c.id == widget.leadId),
      ...widget.categories.where((c) => c.id != widget.leadId),
    ];
    final collapse = !_expanded && all.length > _collapsed;
    var shown = collapse ? all.take(_collapsed - 1).toList() : all;
    if (collapse && !shown.any((c) => c.id == widget.selectedId)) {
      shown = [...shown.take(shown.length - 1), ...all.where((c) => c.id == widget.selectedId)];
    }
    final style = context.text.labelMedium!.copyWith(fontWeight: FontWeight.w700);
    final tiles = [
      for (final c in shown)
        _Tile(
          icon: IconBubble(icon: c.icon, color: c.color),
          label: c.name,
          selected: c.id == widget.selectedId,
          onTap: () => widget.onSelected(c.id),
        ),
      if (collapse)
        _Tile(
          icon: const SizedBox(width: 40, height: 40, child: Icon(Icons.expand_more)),
          label: l.txFormAllCategories,
          onTap: () => setState(() => _expanded = true),
        ),
    ];
    return LayoutBuilder(builder: (context, box) {
      final n = _columns(context, box.maxWidth, all.map((c) => c.name), style);
      return Column(
        children: [
          for (var i = 0; i < tiles.length; i += n) ...[
            if (i > 0) const SizedBox(height: Gap.sm),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + n; j++) ...[
                    if (j > i) const SizedBox(width: Gap.sm),
                    Expanded(child: j < tiles.length ? tiles[j] : const SizedBox()),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    });
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.label, required this.onTap, this.selected});
  final Widget icon;
  final String label;
  final VoidCallback onTap;

  /// `null`: seçilebilir bir kategori değil, düğme.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final on = selected ?? false;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.button),
      side: BorderSide(
          color: on ? context.scheme.primary : context.scheme.surfaceContainerLow,
          width: on ? 2 : 1),
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: selected != null,
        child: Material(
          color: on ? context.scheme.primaryContainer : context.scheme.surfaceContainerLow,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: _CategoryGridState._tilePadding, vertical: Gap.sm),
              child: Column(
                children: [
                  icon,
                  const SizedBox(height: Gap.xs),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.labelMedium!
                        .copyWith(fontWeight: on ? FontWeight.w700 : null),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
