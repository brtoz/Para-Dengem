import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/date/local_date.dart';
import '../data/db/tables.dart';
import '../features/accounts/account_form_screen.dart';
import '../features/accounts/accounts_screen.dart';
import '../features/budgets/budgets_screen.dart';
import '../features/categories/categories_screen.dart';
import '../features/credit_cards/card_detail_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/recurring/recurring_form_screen.dart';
import '../features/recurring/recurring_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/settings/backup_screen.dart';
import '../features/settings/more_screen.dart';
import '../features/settings/privacy_screen.dart';
import '../features/settings/reminders_screen.dart';
import '../features/settings/security_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/transactions/add_edit/transaction_form_screen.dart';
import '../features/transactions/detail/transaction_detail_screen.dart';
import '../features/transactions/list/transactions_screen.dart';
import 'providers.dart';
import 'shell.dart';

/// Uygulamadaki tüm yollar. `context.push(Routes.tx(id))` biçiminde kullanın.
abstract final class Routes {
  static const onboarding = '/karsilama';
  static const dashboard = '/ozet';
  static const transactions = '/islemler';
  static const budgets = '/butce';
  static const more = '/daha-fazla';

  static const accounts = '/hesaplar';
  static const reports = '/raporlar';
  static const categories = '/kategoriler';
  static const recurring = '/tekrarlayanlar';
  static const recurringNew = '/tekrarlayanlar/yeni';
  static const settings = '/ayarlar';
  static const security = '/ayarlar/kilit';
  static const reminders = '/ayarlar/hatirlatmalar';
  static const backup = '/ayarlar/yedek';
  static const privacy = '/ayarlar/gizlilik';

  static String tx(String id) => '/islem/$id';
  static String txEdit(String id) => '/islem/$id/duzenle';
  static String recurringEdit(String id) => '/tekrarlayanlar/$id';
  static String accountEdit(String id) => '/hesaplar/$id/duzenle';
  static String card(String id) => '/kart/$id';
  static String reportsOf(YearMonth m) => '$reports?ay=${m.iso}';

  static String accountNew({AccountType? type}) =>
      Uri(path: '/hesaplar/yeni', queryParameters: {'type': ?type?.name}.orNull).toString();

  /// Ekleme formu. [amount] kuruştur. [copyOf] verilirse o işlemin alanları kopyalanır.
  static String txNew({
    TxKind? kind,
    String? accountId,
    String? toAccountId,
    int? amount,
    String? copyOf,
  }) =>
      Uri(
        path: '/islem/yeni',
        queryParameters: {
          'kind': ?kind?.name,
          'account': ?accountId,
          'to': ?toAccountId,
          'amount': ?amount?.toString(),
          'copy': ?copyOf,
        }.orNull,
      ).toString();
}

extension on Map<String, String> {
  Map<String, String>? get orNull => isEmpty ? null : this;
}

/// Kilit ve veritabanı kapıları router'ın dışındadır (bkz. `app.dart`); buradaki
/// ekranlar her zaman açık bir veritabanıyla çalışır.
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref
    ..listen(settingsProvider.select((s) => s.value?.onboardingDone), (_, _) => refresh.value++)
    ..onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: Routes.dashboard,
    refreshListenable: refresh,
    redirect: (context, state) {
      final done = ref.read(settingsProvider).value?.onboardingDone;
      if (done == null) return null;
      final onOnboarding = state.matchedLocation == Routes.onboarding;
      if (!done) return onOnboarding ? null : Routes.onboarding;
      return onOnboarding ? Routes.dashboard : null;
    },
    routes: [
      GoRoute(path: Routes.onboarding, builder: (_, _) => const OnboardingScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(shell: shell),
        branches: [
          for (final (path, screen) in const <(String, Widget)>[
            (Routes.dashboard, DashboardScreen()),
            (Routes.transactions, TransactionsScreen()),
            (Routes.budgets, BudgetsScreen()),
            (Routes.more, MoreScreen()),
          ])
            StatefulShellBranch(routes: [GoRoute(path: path, builder: (_, _) => screen)]),
        ],
      ),
      GoRoute(
        path: '/islem/yeni',
        builder: (_, s) {
          final q = s.uri.queryParameters;
          return TransactionFormScreen(
            initialKind: TxKind.values.asNameMap()[q['kind']],
            accountId: q['account'],
            toAccountId: q['to'],
            amount: int.tryParse(q['amount'] ?? ''),
            copyOf: q['copy'],
          );
        },
      ),
      GoRoute(
        path: '/islem/:id',
        builder: (_, s) => TransactionDetailScreen(id: s.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'duzenle',
            builder: (_, s) => TransactionFormScreen(editId: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: Routes.accounts,
        builder: (_, _) => const AccountsScreen(),
        routes: [
          GoRoute(
            path: 'yeni',
            builder: (_, s) => AccountFormScreen(
                initialType: AccountType.values.asNameMap()[s.uri.queryParameters['type']]),
          ),
          GoRoute(
            path: ':id/duzenle',
            builder: (_, s) => AccountFormScreen(editId: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/kart/:id',
        builder: (_, s) => CardDetailScreen(accountId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: Routes.reports,
        builder: (_, s) {
          final month = s.uri.queryParameters['ay'];
          return ReportsScreen(month: month == null ? null : YearMonth.parse(month));
        },
      ),
      GoRoute(path: Routes.categories, builder: (_, _) => const CategoriesScreen()),
      GoRoute(
        path: Routes.recurring,
        builder: (_, _) => const RecurringScreen(),
        routes: [
          GoRoute(path: 'yeni', builder: (_, _) => const RecurringFormScreen()),
          GoRoute(
            path: ':id',
            builder: (_, s) => RecurringFormScreen(editId: s.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: Routes.settings,
        builder: (_, _) => const SettingsScreen(),
        routes: [
          GoRoute(path: 'kilit', builder: (_, _) => const SecurityScreen()),
          GoRoute(path: 'hatirlatmalar', builder: (_, _) => const RemindersScreen()),
          GoRoute(path: 'yedek', builder: (_, _) => const BackupScreen()),
          GoRoute(path: 'gizlilik', builder: (_, _) => const PrivacyScreen()),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
