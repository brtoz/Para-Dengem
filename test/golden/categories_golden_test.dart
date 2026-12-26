import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

void main() {
  goldens('kategoriler', (_) => Routes.categories, seed: (env) async {
    for (final id in ['fun', 'education', 'gift', 'health', 'shopping', 'subscriptions']) {
      await env.categories.setArchived('cat-expense-$id', true);
    }
  });

  for (final (variant, theme, scale) in const [
    ('acik', AppThemeMode.light, 1.0),
    ('koyu', AppThemeMode.dark, 1.0),
    ('buyuk', AppThemeMode.light, 2.0),
  ]) {
    testApp('kategori_duzenle ($variant)', (tester, env) async {
      await pumpApp(tester, env, location: Routes.categories, theme: theme, textScale: scale);
      await tester.tap(find.text('Market'));
      await settle(tester);
      await expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/kategori_duzenle_$variant.png'));
    });
  }
}
