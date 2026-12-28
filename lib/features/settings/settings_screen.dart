import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/text/turkish.dart';
import '../../data/repositories/settings_repo.dart';
import '../lock/lock_controller.dart';
import 'settings_list.dart';

/// `1.2.0 (34)`; okunamazsa `null`.
final _versionProvider = FutureProvider<String?>((_) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return '${info.version} (${info.buildNumber})';
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
});

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: Text(context.l10n.setTitle)),
        body: AsyncView(
          value: ref.watch(settingsProvider),
          builder: (context, settings) =>
              _Body(settings: settings, version: ref.watch(_versionProvider).value),
        ),
      );
}

class _Body extends ConsumerWidget {
  const _Body({required this.settings, required this.version});
  final AppSettings settings;
  final String? version;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final themes = {
      AppThemeMode.system: l.setThemeSystem,
      AppThemeMode.light: l.setThemeLight,
      AppThemeMode.dark: l.setThemeDark,
    };
    final reminders = [
      if (settings.dailyReminder) l.notifChannelDaily,
      if (settings.cardReminder) l.notifChannelCard,
      if (settings.budgetAlerts) l.notifChannelBudget,
    ];
    return ListView(
      padding: EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.xxl + MediaQuery.paddingOf(context).bottom),
      children: [
        SectionHeader(l.setGroupGeneral),
        SettingsGroup(children: [
          SettingsTile(
            icon: Icons.brightness_6_outlined,
            title: l.setTheme,
            subtitle: themes[settings.themeMode],
            onTap: () async {
              final mode = await pickOption(context,
                  title: l.setTheme, selected: settings.themeMode, options: themes);
              if (mode != null) await ref.read(settingsRepoProvider).setThemeMode(mode);
            },
          ),
          SettingsTile(
            icon: Icons.notifications_outlined,
            title: l.setReminders,
            subtitle: reminders.isEmpty ? l.setRemindersOff : reminders.join(', '),
            onTap: () => context.push(Routes.reminders),
          ),
          SettingsTile(
              icon: Icons.currency_lira, title: l.setCurrency, subtitle: l.setCurrencyValue),
          SettingsTile(
              icon: Icons.calendar_today_outlined,
              title: l.setWeekStart,
              subtitle: l.setWeekStartValue),
        ]),
        SectionHeader(l.setGroupData),
        SettingsGroup(children: [
          SettingsTile(
            icon: Icons.lock_outline,
            title: l.setLock,
            subtitle: l.setLockInfo,
            onTap: () => context.push(Routes.security),
          ),
          SettingsTile(
            icon: Icons.save_outlined,
            title: l.setBackup,
            onTap: () => context.push(Routes.backup),
          ),
          SettingsTile(
            icon: Icons.privacy_tip_outlined,
            title: l.setPrivacy,
            subtitle: l.setPrivacyInfo,
            onTap: () => context.push(Routes.privacy),
          ),
        ]),
        SectionHeader(l.setGroupAbout),
        SettingsGroup(children: [
          SettingsTile(
            icon: Icons.description_outlined,
            title: l.setLicenses,
            onTap: () => showLicensePage(
                context: context, applicationName: l.appTitle, applicationVersion: version),
          ),
          if (version != null)
            SettingsTile(icon: Icons.info_outline, title: l.setVersion, subtitle: version),
        ]),
        SectionHeader(l.setDanger),
        SettingsGroup(children: [
          ListTile(
            leading: const Icon(Icons.delete_forever_outlined),
            iconColor: context.scheme.error,
            title: Text(l.setWipe,
                style: context.text.bodyLarge!.copyWith(color: context.scheme.error)),
            subtitle: Text(l.setWipeInfo),
            onTap: () => _wipe(context, ref),
          ),
        ]),
      ],
    );
  }

  Future<void> _wipe(BuildContext context, WidgetRef ref) async {
    final failed = context.l10n.setWipeFailed;
    // Silme sırasında ekranlar kapanır; gerekenler önceden alınır.
    final messenger = ScaffoldMessenger.of(context);
    final database = ref.read(databaseProvider.notifier);
    final notifications = ref.read(notificationServiceProvider);
    final lock = ref.read(lockProvider.notifier);
    final sure =
        await showDialog<bool>(context: context, builder: (_) => const _WipeDialog()) ?? false;
    if (!sure) return;
    await notifications.cancelAll();
    try {
      await database.wipe();
      await lock.disable();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }
}

class _WipeDialog extends StatefulWidget {
  const _WipeDialog();
  @override
  State<_WipeDialog> createState() => _WipeDialogState();
}

class _WipeDialogState extends State<_WipeDialog> {
  bool _matches = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(l.setWipeTitle),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.setWipeMessage),
          const SizedBox(height: Gap.lg),
          Text(l.setWipeType, style: context.text.titleSmall),
          const SizedBox(height: Gap.sm),
          Semantics(
            label: l.setWipeType,
            child: TextField(
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              onChanged: (v) => setState(() => _matches = Turkish.fold(v) == 'sil'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false), child: Text(l.commonCancel)),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: context.scheme.error, foregroundColor: context.scheme.onError),
          onPressed: _matches ? () => Navigator.pop(context, true) : null,
          child: Text(l.setWipeConfirm),
        ),
      ],
    );
  }
}
