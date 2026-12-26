import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/widgets/common.dart';
import '../../core/notifications/notification_service.dart';
import '../../data/backup/backup_service.dart';
import '../../data/backup/sealed_box.dart';
import 'file_gateway.dart';
import 'password_dialogs.dart';

/// Dosya seç → parolayı doğrula → onayla → değiştir. Açık bir veritabanı gerekmez.
///
/// Değişim sırasında `DbGate` çağıran ekranı kaldırır; bu yüzden gereken her şey
/// önceden alınır ve iletiler kökteki ScaffoldMessenger ile gösterilir.
Future<void> restoreFromBackup(BuildContext context) async {
  final l = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final database = container.read(databaseProvider.notifier);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  final Uint8List? data;
  final BackupService service;
  try {
    data = await container.read(fileGatewayProvider).pick();
    if (data == null) return;
    service = await container.read(backupServiceProvider.future);
  } catch (_) {
    say(l.backupReadError);
    return;
  }
  // Yabancı dosya için boşuna parola sorulmasın.
  if (!_looksLikeBackup(data)) {
    say(l.backupErrNotABackup);
    return;
  }
  if (!context.mounted) return;
  final bytes = data;
  final opened = await showDialog<OpenedBackup>(
    context: context,
    barrierDismissible: false,
    builder: (_) => OpenBackupDialog(verify: (p) => service.verify(bytes, p)),
  );
  if (opened == null) return;
  if (!context.mounted ||
      !await confirm(context,
          title: l.backupReplaceTitle,
          message: l.backupReplaceMessage,
          confirmLabel: l.backupReplaceConfirm,
          destructive: true)) {
    opened.discard();
    return;
  }

  try {
    await database.restore(service, opened);
  } catch (_) {
    if (!container.read(databaseProvider).hasError) say(l.backupRestoreError);
    return;
  }
  // Dosya yerine kondu ama açılamadıysa kurtarma ekranı durumu zaten anlatır.
  if (container.read(databaseProvider).hasError) return;
  container.read(routerProvider).go(Routes.dashboard);
  say(l.backupRestored);
  await _afterRestore(container, opened.createdAt);
}

/// Geri yükleme bitti; buradaki bir aksaklık onu başarısız göstermemeli.
Future<void> _afterRestore(ProviderContainer container, DateTime? createdAt) async {
  try {
    final settings = container.read(settingsRepoProvider);
    // Yedeğin içindeki tarih bir önceki yedeğe aittir.
    if (createdAt != null) await settings.setLastBackupAt(createdAt);
    // Yeni telefonda bildirim izni henüz istenmemiştir; hatırlatmalar sessizce kaybolurdu.
    final notifications = container.read(notificationServiceProvider);
    if ((await settings.get()).anyNotification && !await notifications.isAllowed()) {
      await notifications.requestPermission();
    }
  } catch (_) {}
}

bool _looksLikeBackup(Uint8List data) {
  final magic = SealedBox.magic;
  if (data.length < magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (data[i] != magic[i]) return false;
  }
  return true;
}
