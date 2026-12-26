import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/data/repositories/settings_repo.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

void main() {
  for (final (variant, theme, scale) in const [
    ('acik', AppThemeMode.light, 1.0),
    ('koyu', AppThemeMode.dark, 1.0),
    ('buyuk', AppThemeMode.light, 2.0),
  ]) {
    testApp('karsilama ($variant)', (tester, env) async {
      await pumpApp(tester, env, onboarded: false, theme: theme, textScale: scale);
      Future<void> shot(int step) => expectLater(find.byType(MaterialApp),
          matchesGoldenFile('goldens/karsilama_${step}_$variant.png'));
      Future<void> tap(String text) async {
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await shot(1);
      await tap('Başlayın');
      await shot(2);
      await tap('Devam et');
      await tap('Banka');
      await shot(3);
    });
  }
}
