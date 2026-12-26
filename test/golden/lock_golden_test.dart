import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/router.dart';
import 'package:para_dengem/core/security/lock_store.dart';
import 'package:para_dengem/features/lock/lock_controller.dart';

import '../support/lock_env.dart';

void main() {
  lockGoldens('kilit', (env, pump) async {
    await env.setPin('4829', biometrics: true);
    env.biometrics.enrolled = true;
    await pump();
    await env.type('48');
  });
  lockGoldens('kilit_bekleme', (env, pump) async {
    await env.setPin('4829');
    await env.real(() => env.store.writeAttempts(LockAttempts(5, env.clock.now())));
    await pump(size: const Size(360, 640));
  });
  lockGoldens('kilit_ortu', (env, pump) async {
    await pump();
    await env.real(() => env.container!.read(lockProvider.notifier).setPin('4829'));
    env.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await env.tester.pump();
    addTearDown(() =>
        env.tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
  });
  lockGoldens('kilit_ayar_kapali', (env, pump) => pump(location: Routes.security));
  lockGoldens('kilit_ayar_acik', (env, pump) async {
    env.biometrics.enrolled = true;
    await pump(location: Routes.security);
    await env.real(() => env.container!.read(lockProvider.notifier).setPin('4829'));
    await settle(env.tester);
  });
  lockGoldens('kilit_pin_belirle', (env, pump) async {
    await pump(location: Routes.security);
    await env.tapText('Kilidi kullan');
    await env.tester.pumpAndSettle();
    for (final d in ['4', '8', '2']) {
      await env.tap(find.bySemanticsLabel(d));
    }
  });
}
