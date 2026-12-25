import 'package:drift/drift.dart';

import '../db/database.dart';
import '../db/seed.dart';
import 'models.dart';

class CategoryRepo {
  CategoryRepo(this._db);
  final AppDatabase _db;

  Stream<List<Category>> watch({CategoryKind? kind, bool includeArchived = false}) {
    final q = _db.select(_db.categories)
      ..where((c) => c.deletedAt.isNull())
      ..orderBy([(c) => OrderingTerm(expression: c.sortOrder), (c) => OrderingTerm(expression: c.id)]);
    if (kind != null) q.where((c) => c.kind.equalsValue(kind));
    if (!includeArchived) q.where((c) => c.isArchived.equals(false));
    return q.watch();
  }

  Future<String> create({
    required String name,
    required CategoryKind kind,
    required String icon,
    required String color,
  }) =>
      _db.transaction(() async {
        final id = newId();
        final now = nowUtc();
        final order = await _db
            .customSelect('SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM categories')
            .map((r) => r.read<int>('n'))
            .getSingle();
        await _db.into(_db.categories).insert(CategoriesCompanion.insert(
              id: id,
              name: name.trim(),
              kind: kind,
              icon: icon,
              color: color,
              sortOrder: Value(order),
              createdAt: now,
              updatedAt: now,
            ));
        return id;
      });

  Future<void> update(String id,
          {required String name, required String icon, required String color}) =>
      _write(id,
          CategoriesCompanion(name: Value(name.trim()), icon: Value(icon), color: Value(color)));

  /// "Diğer" kategorileri varsayılan seçim olduğu için arşivlenemez ve silinemez.
  static bool isProtected(String id) =>
      id == SeedIds.otherExpense || id == SeedIds.otherIncome;

  Future<void> setArchived(String id, bool archived) async {
    if (archived && isProtected(id)) {
      throw const DomainException(DomainError.categoryProtected);
    }
    await _write(id, CategoriesCompanion(isArchived: Value(archived)));
  }

  /// İşlemde, taksit planında, kuralda ya da bütçede kullanılıyor mu?
  Future<bool> isInUse(String id) async {
    final row = await _db.customSelect('''
SELECT EXISTS(SELECT 1 FROM transactions WHERE category_id = ?1 AND deleted_at IS NULL)
  OR EXISTS(SELECT 1 FROM recurring_rules WHERE category_id = ?1 AND deleted_at IS NULL)
  OR EXISTS(SELECT 1 FROM budgets WHERE category_id = ?1 AND deleted_at IS NULL AND amount > 0) AS x''',
        variables: [Variable.withString(id)]).getSingle();
    return row.read<bool>('x');
  }

  Future<void> delete(String id) => _db.transaction(() async {
        if (isProtected(id)) throw const DomainException(DomainError.categoryProtected);
        if (await isInUse(id)) throw const DomainException(DomainError.categoryInUse);
        await _write(id, CategoriesCompanion(deletedAt: Value(nowUtc())));
      });

  Future<void> reorder(List<String> ids) => _db.batch((b) {
        for (final (i, id) in ids.indexed) {
          b.update(_db.categories,
              CategoriesCompanion(sortOrder: Value(i), updatedAt: Value(nowUtc())),
              where: (c) => c.id.equals(id));
        }
      });

  Future<void> _write(String id, CategoriesCompanion c) =>
      (_db.update(_db.categories)..where((t) => t.id.equals(id)))
          .write(c.copyWith(updatedAt: Value(nowUtc())));
}
