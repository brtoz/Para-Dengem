import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../data/db/database.dart';
import '../../data/repositories/category_repo.dart';
import '../../data/repositories/models.dart';
import 'category_sheet.dart';

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  static const _kinds = [CategoryKind.expense, CategoryKind.income];

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return DefaultTabController(
      length: _kinds.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.catTitle),
          bottom: TabBar(
            tabs: [Tab(text: l.commonExpense), Tab(text: l.commonIncome)],
          ),
        ),
        body: TabBarView(
          children: [for (final k in _kinds) _CategoryList(kind: k)],
        ),
        floatingActionButton: Builder(
          builder: (context) => FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: Text(l.catAdd),
            onPressed: () => showCategorySheet(context,
                kind: _kinds[DefaultTabController.of(context).index]),
          ),
        ),
      ),
    );
  }
}

enum _Action { edit, up, down, archive, unarchive, delete, why }

class _CategoryList extends ConsumerStatefulWidget {
  const _CategoryList({required this.kind});
  final CategoryKind kind;

  @override
  ConsumerState<_CategoryList> createState() => _CategoryListState();
}

class _CategoryListState extends ConsumerState<_CategoryList> {
  /// Bırakılan satır, veritabanı akışı gelene kadar eski yerine sıçramasın diye.
  List<Category>? _moved;

  Future<void> _move(List<Category> active, List<Category> archived, int from, int to) async {
    if (from == to) return;
    final next = [...active];
    next.insert(to, next.removeAt(from));
    setState(() => _moved = next);
    await ref
        .read(categoryRepoProvider)
        .reorder([for (final c in next.followedBy(archived)) c.id]);
  }

  Future<void> _setArchived(Category c, bool archived) async {
    final repo = ref.read(categoryRepoProvider);
    if (!await guardDomain(context, () => repo.setArchived(c.id, archived)) || !mounted) return;
    final l = context.l10n;
    showUndo(
      context,
      archived ? l.catArchivedDone(c.name) : l.catUnarchivedDone(c.name),
      () => repo.setArchived(c.id, !archived),
    );
  }

  Future<void> _delete(Category c) async {
    final l = context.l10n;
    final repo = ref.read(categoryRepoProvider);
    if (await repo.isInUse(c.id)) {
      if (mounted) await _offerArchive(c);
      return;
    }
    if (!mounted ||
        !await confirm(context,
            title: l.catDeleteTitle,
            message: l.catDeleteMessage(c.name),
            confirmLabel: l.commonDelete,
            destructive: true)) {
      return;
    }
    try {
      await repo.delete(c.id);
      if (mounted) showMessage(context, l.catDeletedDone(c.name));
    } on DomainException catch (e) {
      if (!mounted) return;
      if (e.error == DomainError.categoryInUse) {
        await _offerArchive(c);
      } else {
        showMessage(context, domainErrorText(l, e.error));
      }
    }
  }

  Future<void> _offerArchive(Category c) async {
    final l = context.l10n;
    if (c.isArchived) {
      return _explain(l.catInUseTitle, l.catInUseArchivedMessage(c.name));
    }
    if (await confirm(context,
        title: l.catInUseTitle,
        message: l.catInUseMessage(c.name),
        confirmLabel: l.commonArchive)) {
      if (mounted) await _setArchived(c, true);
    }
  }

  Future<void> _explain(String title, String message) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          scrollable: true,
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context), child: Text(context.l10n.commonClose)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final secondary = context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);
    ref.listen(allCategoriesProvider(widget.kind), (_, _) => setState(() => _moved = null));
    return AsyncView(
      value: ref.watch(allCategoriesProvider(widget.kind)),
      builder: (context, all) {
        final active = _moved ?? [for (final c in all) if (!c.isArchived) c];
        final archived = [for (final c in all) if (c.isArchived) c];

        Widget row(Category c, [int? i]) {
          final protected = CategoryRepo.isProtected(c.id);
          void edit() => showCategorySheet(context, kind: widget.kind, category: c);
          return ListTile(
            key: ValueKey(c.id),
            contentPadding: const EdgeInsets.only(left: Gap.lg, right: Gap.xs),
            leading: IconBubble(icon: c.icon, color: c.color),
            title: Text(c.name, style: context.text.bodyLarge),
            subtitle: protected ? Text(l.catDefault, style: secondary) : null,
            onTap: edit,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PopupMenuButton<_Action>(
                  tooltip: l.catMenu(c.name),
                  onSelected: (a) => switch (a) {
                    _Action.edit => edit(),
                    _Action.up => _move(active, archived, i!, i - 1),
                    _Action.down => _move(active, archived, i!, i + 1),
                    _Action.archive => _setArchived(c, true),
                    _Action.unarchive => _setArchived(c, false),
                    _Action.delete => _delete(c),
                    _Action.why => _explain(l.catProtectedTitle, l.catProtectedMessage),
                  },
                  itemBuilder: (_) => [
                    for (final (action, label) in [
                      (_Action.edit, l.commonEdit),
                      if (i != null && i > 0) (_Action.up, l.catMoveUp),
                      if (i != null && i < active.length - 1) (_Action.down, l.catMoveDown),
                      if (protected)
                        (_Action.why, l.catWhyProtected)
                      else ...[
                        c.isArchived
                            ? (_Action.unarchive, l.commonUnarchive)
                            : (_Action.archive, l.commonArchive),
                        (_Action.delete, l.commonDelete),
                      ],
                    ])
                      PopupMenuItem(value: action, child: Text(label)),
                  ],
                ),
                if (i != null)
                  ReorderableDragStartListener(
                    index: i,
                    child: Tooltip(
                      message: l.catReorder,
                      child: const SizedBox.square(
                          dimension: 48, child: Icon(Icons.drag_handle)),
                    ),
                  ),
              ],
            ),
          );
        }

        return ReorderableListView.builder(
          buildDefaultDragHandles: false,
          padding: const EdgeInsets.only(top: Gap.sm, bottom: 88),
          itemCount: active.length,
          itemBuilder: (_, i) => row(active[i], i),
          onReorderItem: (from, to) => _move(active, archived, from, to),
          footer: archived.isEmpty
              ? null
              : ExpansionTile(
                  key: PageStorageKey('arsiv-${widget.kind.name}'),
                  title: Text(l.catArchivedSection(archived.length), style: context.text.titleMedium),
                  subtitle: Text(l.catArchivedInfo, style: secondary),
                  shape: const Border(),
                  children: [for (final c in archived) row(c)],
                ),
        );
      },
    );
  }
}
