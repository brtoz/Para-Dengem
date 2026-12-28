import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/notifications/notification_service.dart';
import '../../data/repositories/settings_repo.dart';
import 'settings_list.dart';

class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  late final AppLifecycleListener _lifecycle;

  /// İzin durumu öğrenilene kadar uyarı gösterilmez.
  bool _allowed = true;

  /// Bu ziyarette izin istenip reddedildi.
  bool _denied = false;
  bool _busy = false;

  NotificationService get _service => ref.read(notificationServiceProvider);

  @override
  void initState() {
    super.initState();
    // İzin, telefon ayarlarından değiştirilip dönülmüş olabilir.
    _lifecycle = AppLifecycleListener(onResume: _check);
    _check();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final allowed = await _service.isAllowed();
    if (mounted) setState(() => _allowed = allowed);
  }

  Future<void> _toggle(bool on, Future<void> Function(bool) save) async {
    setState(() => _busy = true);
    try {
      if (on) {
        final allowed = await _service.isAllowed() || await _service.requestPermission();
        if (!mounted) return;
        setState(() {
          _allowed = allowed;
          _denied = !allowed;
        });
        if (!allowed) return;
      }
      await save(on);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickTime(AppSettings s) async {
    final picked = await showTimePicker(
      context: context,
      initialTime:
          TimeOfDay(hour: s.dailyReminderMinute ~/ 60, minute: s.dailyReminderMinute % 60),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (picked == null || !mounted) return;
    await ref.read(settingsRepoProvider).setDailyReminderMinute(picked.hour * 60 + picked.minute);
  }

  Future<void> _pickDays(AppSettings s) async {
    final l = context.l10n;
    final days = await pickOption(context,
        title: l.remCardDays,
        selected: s.cardReminderDays,
        options: {for (var d = 1; d <= 7; d++) d: l.remCardDaysValue(d)});
    if (days == null || !mounted) return;
    await ref.read(settingsRepoProvider).setCardReminderDays(days);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.l10n.remTitle)),
        body: AsyncView(value: ref.watch(settingsProvider), builder: _body),
      );

  Widget _body(BuildContext context, AppSettings s) {
    final l = context.l10n;
    final repo = ref.read(settingsRepoProvider);
    Widget toggle(String title, String info, bool value, Future<void> Function(bool) save) =>
        SwitchListTile(
          title: Text(title),
          subtitle: Text(info),
          value: value,
          onChanged: _busy ? null : (v) => _toggle(v, save),
        );
    final time = '${(s.dailyReminderMinute ~/ 60).toString().padLeft(2, '0')}'
        ':${(s.dailyReminderMinute % 60).toString().padLeft(2, '0')}';
    return ListView(
      padding: EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xxl + MediaQuery.paddingOf(context).bottom),
      children: [
        if (!_allowed && (_denied || s.anyNotification)) ...[
          _PermissionWarning(onOpen: _service.openSystemSettings),
          const SizedBox(height: Gap.lg),
        ],
        SettingsGroup(children: [
          toggle(l.remDaily, l.remDailyInfo, s.dailyReminder, repo.setDailyReminder),
          if (s.dailyReminder)
            SettingsTile(title: l.remDailyTime, subtitle: time, onTap: () => _pickTime(s)),
        ]),
        const SizedBox(height: Gap.lg),
        SettingsGroup(children: [
          toggle(l.remCard, l.remCardInfo, s.cardReminder, repo.setCardReminder),
          if (s.cardReminder)
            SettingsTile(
                title: l.remCardDays,
                subtitle: l.remCardDaysValue(s.cardReminderDays),
                onTap: () => _pickDays(s)),
        ]),
        const SizedBox(height: Gap.lg),
        SettingsGroup(children: [
          toggle(l.remBudget, l.remBudgetInfo, s.budgetAlerts, repo.setBudgetAlerts),
        ]),
        const SizedBox(height: Gap.lg),
        Padding(
          padding: Gap.screen,
          child: Text(l.remFootnote,
              style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText)),
        ),
      ],
    );
  }
}

class _PermissionWarning extends StatelessWidget {
  const _PermissionWarning({required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Semantics(
      liveRegion: true,
      container: true,
      child: SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(AppIcons.warning, color: context.colors.warning),
                const SizedBox(width: Gap.md),
                Expanded(child: Text(l.remDeniedTitle, style: context.text.titleMedium)),
              ],
            ),
            const SizedBox(height: Gap.sm),
            Text(l.remDeniedMessage, style: context.text.bodyMedium),
            const SizedBox(height: Gap.md),
            FilledButton(onPressed: onOpen, child: Text(l.remOpenSettings)),
          ],
        ),
      ),
    );
  }
}
