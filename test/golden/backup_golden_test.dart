import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/lock_env.dart';

void main() {
  lockGoldens('yedek', (env, pump) async {
    await env.real(() => env.data.settings.setLastBackupAt(DateTime(2026, 4, 28, 12)));
    await pump(location: Routes.backup);
  });
  lockGoldens('yedek_bos', (env, pump) => pump(location: Routes.backup));
  lockGoldens('yedek_parola', (env, pump) async {
    await pump(location: Routes.backup, size: const Size(360, 640));
    await env.tap(find.widgetWithText(FilledButton, 'Yedek al'));
    await env.tester.pumpAndSettle();
  });
  lockGoldens('kurtarma', (env, pump) async {
    env.beforeOpen = () => env.data.vault.secrets.delete('db_key');
    await pump();
  });
  lockGoldens('kurtarma_sil', (env, pump) async {
    env.beforeOpen = () => env.data.vault.secrets.delete('db_key');
    await pump();
    await env.tapText('Sıfırdan başla');
    await env.tester.pumpAndSettle();
  });
}
