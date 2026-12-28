import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/date/local_date.dart';
import '../../data/backup/csv_exporter.dart';
import '../../data/repositories/models.dart';
import '../recovery/file_gateway.dart';
import '../recovery/password_dialogs.dart';
import '../recovery/restore_flow.dart';

/// Şifreli yedek, geri yükleme ve CSV dışa aktarma (US-12).
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await action();
    if (mounted) setState(() => _busy = false);
  }

  void _say(String text) {
    if (mounted) showMessage(context, text);
  }

  Future<void> _backup() async {
    final l = context.l10n;
    final files = ref.read(fileGatewayProvider);
    final settings = ref.read(settingsRepoProvider);
    final db = ref.read(dbProvider);
    final service = ref.read(backupServiceProvider.future);
    final name = 'para-dengem-${ref.read(todayProvider).iso}.yedek';
    final data = await showDialog<Uint8List>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          CreateBackupDialog(create: (p) async => (await service).create(db, p)),
    );
    if (data == null) return;
    try {
      if (!await files.save(
          name: name, bytes: data, mimeType: 'application/octet-stream')) {
        return _say(l.backupNotSaved);
      }
      await settings.setLastBackupAt(DateTime.now());
      _say(l.backupSaved);
    } catch (_) {
      _say(l.backupSaveError);
    }
  }

  Future<void> _exportCsv() async {
    final l = context.l10n;
    final files = ref.read(fileGatewayProvider);
    final name = 'para-dengem-${ref.read(todayProvider).iso}.csv';
    try {
      final rows = await ref.read(transactionRepoProvider).watch(const TxFilter()).first;
      if (rows.isEmpty) return _say(l.backupCsvEmpty);
      if (await files.save(
          name: name, bytes: CsvExporter.encode(rows), mimeType: 'text/csv')) {
        _say(l.backupCsvSaved);
      }
    } catch (_) {
      _say(l.backupSaveError);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lastAt = ref.watch(settingsProvider).value?.lastBackupAt;
    final last = lastAt == null ? null : LocalDate.fromDateTime(lastAt.toLocal());
    return Scaffold(
      appBar: AppBar(title: Text(l.backupTitle)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xxl + MediaQuery.paddingOf(context).bottom),
        children: [
          _ActionCard(
            icon: Icons.lock_outline,
            title: l.backupCreate,
            body: l.backupCreateBody,
            note: last == null
                ? l.backupNever
                : l.backupLast('${last.dayMonth} ${last.year}'),
            button: FilledButton(
                onPressed: _busy ? null : () => _run(_backup), child: Text(l.backupCreate)),
          ),
          const SizedBox(height: Gap.md),
          _ActionCard(
            icon: Icons.restore,
            title: l.backupRestore,
            body: l.backupRestoreBody,
            button: OutlinedButton(
                onPressed: _busy ? null : () => _run(() => restoreFromBackup(context)),
                child: Text(l.backupPickFile)),
          ),
          const SizedBox(height: Gap.md),
          _ActionCard(
            icon: Icons.table_chart_outlined,
            title: l.backupCsv,
            body: l.backupCsvBody,
            warning: l.backupCsvWarning,
            button: OutlinedButton(
                onPressed: _busy ? null : () => _run(_exportCsv),
                child: Text(l.backupCsvSave)),
          ),
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.button,
    this.note,
    this.warning,
  });
  final IconData icon;
  final String title;
  final String body;
  final String? note;
  final String? warning;
  final Widget button;

  @override
  Widget build(BuildContext context) => SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: context.colors.secondaryText),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: Semantics(
                      header: true, child: Text(title, style: context.text.titleMedium)),
                ),
              ],
            ),
            const SizedBox(height: Gap.sm),
            Text(body, style: context.text.bodyMedium),
            if (note != null) ...[
              const SizedBox(height: Gap.sm),
              Text(note!,
                  style: context.text.bodyMedium!
                      .copyWith(color: context.colors.secondaryText)),
            ],
            if (warning != null) ...[
              const SizedBox(height: Gap.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(AppIcons.warning, size: 20, color: context.colors.warning),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Text(warning!,
                        style: context.text.bodyMedium!
                            .copyWith(color: context.colors.warning)),
                  ),
                ],
              ),
            ],
            const SizedBox(height: Gap.lg),
            button,
          ],
        ),
      );
}
