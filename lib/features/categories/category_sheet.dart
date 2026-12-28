import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/text/turkish.dart';
import '../../data/db/database.dart';

/// Kategori ekler; [category] verilirse onu düzenler.
Future<void> showCategorySheet(BuildContext context,
        {required CategoryKind kind, Category? category}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CategorySheet(kind: kind, category: category),
    );

class _CategorySheet extends ConsumerStatefulWidget {
  const _CategorySheet({required this.kind, this.category});
  final CategoryKind kind;
  final Category? category;

  @override
  ConsumerState<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends ConsumerState<_CategorySheet> {
  late final _name = TextEditingController(text: widget.category?.name);
  late String _icon = widget.category?.icon ?? 'more';
  late String _color = widget.category?.color ?? 'blue';
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? _validate(List<Category> all) {
    final l = context.l10n;
    final name = _name.text.trim();
    if (name.isEmpty) return l.catNameRequired;
    // Alanın sayacı emojiyi tek karakter sayar, veritabanı sınırı ise kod birimidir.
    if (name.length > 40) return l.catNameTooLong;
    final key = Turkish.fold(name);
    for (final c in all) {
      if (c.id != widget.category?.id && Turkish.fold(c.name) == key) {
        return c.isArchived ? l.catNameTakenArchived : l.catNameTaken;
      }
    }
    return null;
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final all = await ref.read(allCategoriesProvider(widget.kind).future);
      if (!mounted) return;
      final error = _validate(all);
      setState(() => _error = error);
      if (error != null) return;
      final repo = ref.read(categoryRepoProvider);
      final id = widget.category?.id;
      if (id == null) {
        await repo.create(name: _name.text, kind: widget.kind, icon: _icon, color: _color);
      } else {
        await repo.update(id, name: _name.text, icon: _icon, color: _color);
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Akış, sayfa açıkken dinlenir ki ad denetimi güncel listeyle yapılsın.
    ref.watch(allCategoriesProvider(widget.kind));
    final l = context.l10n;
    final title = widget.category != null
        ? l.catEditTitle
        : widget.kind == CategoryKind.expense
            ? l.catNewExpense
            : l.catNewIncome;
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconBubble(icon: _icon, color: _color, size: 48),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: Semantics(
                      header: true, child: Text(title, style: context.text.titleLarge)),
                ),
              ],
            ),
            const SizedBox(height: Gap.lg),
            TextField(
              controller: _name,
              autofocus: widget.category == null,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(labelText: l.catName, errorText: _error),
            ),
            SectionHeader(l.catColor),
            _ChoiceGrid(
              children: [
                for (final MapEntry(:key, :value) in context.colors.palette.entries)
                  _Choice(
                    label: l.catColorName(key),
                    selected: key == _color,
                    onTap: () => setState(() => _color = key),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(color: value, shape: BoxShape.circle),
                      child: key == _color
                          ? Icon(Icons.check, size: 20, color: context.scheme.surface)
                          : null,
                    ),
                  ),
              ],
            ),
            SectionHeader(l.catIcon),
            _ChoiceGrid(
              children: [
                for (final MapEntry(:key, :value) in AppIcons.category.entries)
                  _Choice(
                    label: l.catIconName(key),
                    selected: key == _icon,
                    onTap: () => setState(() => _icon = key),
                    child: Icon(value,
                        color: key == _icon
                            ? context.colors.named(_color)
                            : context.colors.secondaryText),
                  ),
              ],
            ),
            const SizedBox(height: Gap.lg),
            FilledButton(onPressed: _busy ? null : _save, child: Text(l.commonSave)),
          ],
        ),
      ),
    );
  }
}

class _ChoiceGrid extends StatelessWidget {
  const _ChoiceGrid({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => GridView.extent(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        maxCrossAxisExtent: 56,
        children: children,
      );
}

/// En az 48 dp dokunma alanlı tek seçim; seçili olan çerçeveyle belli olur.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        label: label,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(Radii.button),
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.button),
                border: selected ? Border.all(color: context.scheme.primary, width: 2) : null,
              ),
              child: child,
            ),
          ),
        ),
      );
}
