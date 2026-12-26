import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/repositories/settings_repo.dart';
import '../features/lock/lock_gate.dart';
import '../features/recovery/recovery_screen.dart';
import '../l10n/app_localizations.dart';
import 'effects.dart';
import 'providers.dart';
import 'router.dart';
import 'theme/theme.dart';

class ParaDengemApp extends ConsumerWidget {
  const ParaDengemApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(databaseProvider);
    // Depolar yalnızca açık veritabanıyla okunabilir.
    final mode = db.hasValue
        ? ref.watch(settingsProvider.select((s) => s.value?.themeMode))
        : null;
    return MaterialApp.router(
      onGenerateTitle: (context) => L10n.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      themeMode: switch (mode) {
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: const [
        L10n.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => LockGate(child: DbGate(child: child!)),
    );
  }
}

/// Veritabanı ve ayarlar hazır olana kadar router'ı kurmaz.
class DbGate extends ConsumerWidget {
  const DbGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(databaseProvider);
    if (db.isLoading) return const _Splash();
    if (db.hasError) {
      // Router dışında olduğundan iletişim kutuları için kendi Navigator'ı gerekir.
      return Navigator(
        onGenerateRoute: (_) =>
            MaterialPageRoute(builder: (_) => RecoveryScreen(error: db.error!)),
      );
    }
    if (!ref.watch(settingsProvider).hasValue) return const _Splash();
    return AppEffects(child: child);
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const Scaffold();
}
