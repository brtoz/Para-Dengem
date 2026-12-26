import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/date/local_date.dart';
import 'settings_list.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final backup = ref.watch(settingsProvider.select((s) => s.value?.lastBackupAt));
    SettingsTile tile(IconData icon, String title, String info, String route) => SettingsTile(
        icon: icon, title: title, subtitle: info, onTap: () => context.push(route));
    return Scaffold(
      appBar: AppBar(title: Text(l.navMore)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, 88),
        children: [
          SettingsGroup(children: [
            tile(Icons.account_balance_wallet_outlined, l.moreAccounts, l.moreAccountsInfo,
                Routes.accounts),
            tile(Icons.bar_chart, l.moreReports, l.moreReportsInfo, Routes.reports),
            tile(Icons.category_outlined, l.moreCategories, l.moreCategoriesInfo,
                Routes.categories),
            tile(Icons.repeat, l.moreRecurring, l.moreRecurringInfo, Routes.recurring),
          ]),
          const SizedBox(height: Gap.lg),
          SettingsGroup(children: [
            tile(
                Icons.save_outlined,
                l.moreBackup,
                backup == null
                    ? l.moreNoBackup
                    : l.moreLastBackup(LocalDate.fromDateTime(backup.toLocal()).short),
                Routes.backup),
            tile(Icons.settings_outlined, l.moreSettings, l.moreSettingsInfo, Routes.settings),
          ]),
        ],
      ),
    );
  }
}
