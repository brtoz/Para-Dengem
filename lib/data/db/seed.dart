import 'package:drift/drift.dart';

import 'database.dart';

/// Varsayılan kategoriler. Kimlikler sabittir; "Diğer" kod içinden bulunabilsin diye.
abstract final class SeedIds {
  static const otherExpense = 'cat-expense-other';
  static const otherIncome = 'cat-income-other';
}

typedef _Seed = (String id, String name, String icon, String color);

const _expense = <_Seed>[
  ('cat-expense-grocery', 'Market', 'cart', 'teal'),
  ('cat-expense-food', 'Yeme içme', 'restaurant', 'amber'),
  ('cat-expense-transport', 'Ulaşım', 'transport', 'blue'),
  ('cat-expense-housing', 'Kira', 'home', 'violet'),
  ('cat-expense-bills', 'Faturalar', 'receipt', 'slate'),
  ('cat-expense-shopping', 'Alışveriş', 'bag', 'pink'),
  ('cat-expense-health', 'Sağlık', 'health', 'green'),
  ('cat-expense-fun', 'Eğlence', 'movie', 'pink'),
  ('cat-expense-subscriptions', 'Abonelikler', 'subscription', 'blue'),
  ('cat-expense-education', 'Eğitim', 'school', 'amber'),
  ('cat-expense-gift', 'Hediye', 'gift', 'violet'),
  (SeedIds.otherExpense, 'Diğer', 'more', 'slate'),
];

const _income = <_Seed>[
  ('cat-income-salary', 'Maaş', 'work', 'green'),
  ('cat-income-extra', 'Ek gelir', 'payments', 'teal'),
  ('cat-income-interest', 'Faiz', 'percent', 'blue'),
  ('cat-income-gift', 'Hediye', 'gift', 'violet'),
  ('cat-income-refund', 'İade', 'refund', 'amber'),
  (SeedIds.otherIncome, 'Diğer', 'more', 'slate'),
];

Future<void> seedCategories(AppDatabase db) async {
  final now = nowUtc();
  await db.batch((b) {
    for (final (kind, list) in [
      (CategoryKind.expense, _expense),
      (CategoryKind.income, _income),
    ]) {
      for (final (i, (id, name, icon, color)) in list.indexed) {
        b.insert(
          db.categories,
          CategoriesCompanion.insert(
            id: id,
            name: name,
            kind: kind,
            icon: icon,
            color: color,
            sortOrder: Value(i),
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    }
  });
}
