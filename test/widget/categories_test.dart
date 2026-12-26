import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/db/tables.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

Future<List<String>> _names(WidgetTester tester, TestEnv env,
    {CategoryKind kind = CategoryKind.expense, bool archived = false}) async {
  final all = await tester
      .runAsync(() => env.categories.watch(kind: kind, includeArchived: true).first);
  return [for (final c in all!) if (c.isArchived == archived) c.name];
}

/// Satırı ortaya kaydırır; "+" düğmesi ve mesaj çubuğu alttaki satırları örter.
Future<void> _show(WidgetTester tester, Finder f) async {
  Scrollable.ensureVisible(tester.element(f), alignment: .5).ignore();
  await tester.pumpAndSettle();
}

Finder _choice(String label) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == label);

Future<void> _menu(WidgetTester tester, String name, String action) async {
  final button = find.byTooltip('Seçenekler: $name');
  await _show(tester, button);
  await tester.tap(button);
  await tester.pumpAndSettle();
  await tester.tap(find.text(action).last);
  await settle(tester);
}

Future<void> _tapVisible(WidgetTester tester, Finder f) async {
  await _show(tester, f);
  await tester.tap(f);
  await settle(tester);
}

void main() {
  testApp('gelir sekmesinde kategori ekler: ad, ikon ve renk', (tester, env) async {
    await pumpApp(tester, env, location: Routes.categories);
    await tester.tap(find.text('Gelir'));
    await settle(tester);
    await tester.tap(find.text('Kategori ekle'));
    await settle(tester);
    expect(find.text('Yeni gelir kategorisi'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '  Freelance ');
    await _tapVisible(tester, _choice('Mor'));
    await _tapVisible(tester, _choice('Kahve'));
    await _tapVisible(tester, find.text('Kaydet'));

    final all = await tester.runAsync(() => env.categories.watch(kind: CategoryKind.income).first);
    expect((all!.last.name, all.last.color, all.last.icon), ('Freelance', 'violet', 'coffee'));
    await tester.scrollUntilVisible(find.text('Freelance'), 100,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('Yeni gelir kategorisi'), findsNothing);
  });

  testApp('boş, uzun ve aynı adı kabul etmez', (tester, env) async {
    await tester.runAsync(() async {
      final id = await env.categories.create(
          name: 'Tatil', kind: CategoryKind.expense, icon: 'travel', color: 'blue');
      await env.categories.setArchived(id, true);
    });
    await pumpApp(tester, env, location: Routes.categories);
    await tester.tap(find.text('Kategori ekle'));
    await settle(tester);
    for (final (name, error) in [
      ('   ', 'Kategori adı girin'),
      ('ULAŞIM', 'Bu adda bir kategori zaten var'),
      ('eğitim ', 'Bu adda bir kategori zaten var'),
      ('TATİL', 'Bu ad arşivdeki bir kategoride kullanılıyor'),
      ('👨‍👩‍👧' * 8, 'En çok 40 karakter olabilir'),
    ]) {
      await tester.enterText(find.byType(TextField), name);
      await _tapVisible(tester, find.text('Kaydet'));
      expect(find.text(error), findsOneWidget, reason: name);
    }
    expect(await _names(tester, env), hasLength(12));

    // Aynı ad diğer türde serbesttir.
    await tester.enterText(find.byType(TextField), 'Maaş');
    await _tapVisible(tester, find.text('Kaydet'));
    expect(await _names(tester, env), contains('Maaş'));
  });

  testApp('düzenlerken kendi adı çakışma sayılmaz', (tester, env) async {
    await pumpApp(tester, env, location: Routes.categories);
    await tester.tap(find.text('Market'));
    await settle(tester);
    expect(find.text('Kategoriyi düzenle'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'MARKET');
    await _tapVisible(tester, find.text('Kaydet'));
    expect((await _names(tester, env)).first, 'MARKET');
  });

  testApp('menüyle ve sürükleyerek sıralar', (tester, env) async {
    await pumpApp(tester, env, location: Routes.categories);
    await _menu(tester, 'Market', 'Aşağı taşı');
    expect((await _names(tester, env)).take(3), ['Yeme içme', 'Market', 'Ulaşım']);
    await _menu(tester, 'Ulaşım', 'Yukarı taşı');
    expect((await _names(tester, env)).take(3), ['Yeme içme', 'Ulaşım', 'Market']);

    // İlk satırda "yukarı" yoktur.
    await _show(tester, find.byTooltip('Seçenekler: Yeme içme'));
    await tester.tap(find.byTooltip('Seçenekler: Yeme içme'));
    await tester.pumpAndSettle();
    expect(find.text('Yukarı taşı'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    final handle = find.byIcon(Icons.drag_handle).first;
    final g = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 11; i++) {
      await g.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await g.up();
    await settle(tester);
    expect((await _names(tester, env)).take(3), ['Ulaşım', 'Market', 'Yeme içme']);
  });

  testApp('arşivler, geri alır, arşivden çıkarır', (tester, env) async {
    await pumpApp(tester, env, location: Routes.categories);
    await _menu(tester, 'Market', 'Arşivle');
    expect(await _names(tester, env, archived: true), ['Market']);
    await tester.tap(find.text('Geri al'));
    await settle(tester);
    expect(await _names(tester, env, archived: true), isEmpty);

    await _menu(tester, 'Market', 'Arşivle');
    await tester.pump(const Duration(seconds: 6)); // Mesaj çubuğu kapansın.
    await settle(tester);
    final section = find.text('Arşivlenenler (1)');
    await tester.scrollUntilVisible(section, 200, scrollable: find.byType(Scrollable).last);
    await _tapVisible(tester, section);
    await _menu(tester, 'Market', 'Arşivden çıkar');
    expect(await _names(tester, env), contains('Market'));
    expect(find.text('Arşivlenenler (1)'), findsNothing);
  });

  testApp('kullanılmayan silinir, kullanılan için arşiv önerilir', (tester, env) async {
    await tester.runAsync(() async => env.expense(await env.cash(), 12500, '2026-05-10'));
    await pumpApp(tester, env, location: Routes.categories);
    await _menu(tester, 'Ulaşım', 'Sil');
    expect(find.text('Kategori silinsin mi?'), findsOneWidget);
    await tester.tap(find.text('Sil'));
    await settle(tester);
    expect(await _names(tester, env), isNot(contains('Ulaşım')));

    await _menu(tester, 'Market', 'Sil');
    expect(find.text('Bu kategori silinemez'), findsOneWidget);
    await tester.tap(find.text('Arşivle'));
    await settle(tester);
    expect(await _names(tester, env, archived: true), ['Market']);
  });

  testApp('"Diğer" neden kaldırılamaz, açıklanır', (tester, env) async {
    await pumpApp(tester, env, location: Routes.categories);
    await tester.scrollUntilVisible(find.text('Diğer'), 200,
        scrollable: find.byType(Scrollable).last);
    final button = find.byTooltip('Seçenekler: Diğer');
    await _show(tester, button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Sil'), findsNothing);
    expect(find.text('Arşivle'), findsNothing);
    await tester.tap(find.text('Neden kaldırılamaz?'));
    await tester.pumpAndSettle();
    expect(find.textContaining('silinemez ve arşivlenemez'), findsOneWidget);
  });

  testApp('küçük ekranda %200 yazıyla taşmaz; hedefler etiketli ve 48 dp', (tester, env) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester, env,
        location: Routes.categories, textScale: 2, size: const Size(360, 640));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.text('Kategori ekle'));
    await settle(tester);
    expect(find.bySemanticsLabel('Kahve'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('Mavi')), isSemantics(isSelected: true));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await _tapVisible(tester, find.text('Kaydet'));
    expect(find.text('Kategori adı girin'), findsOneWidget);
    handle.dispose();
  });
}
