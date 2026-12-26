import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/date/local_date.dart';
import '../../data/repositories/models.dart';

/// Hiç yedek almamış kullanıcı, bu ve önceki ayda bu kadar kaydı olunca uyarılır.
const _minRecords = 20;
const _maxAgeDays = 30;

final _dismissedProvider = NotifierProvider<_Dismissed, bool>(_Dismissed.new);

class _Dismissed extends Notifier<bool> {
  @override
  bool build() => false;
  void dismiss() => state = true;
}

/// Aylık yedek hatırlatması (§10.4). Oturum boyunca kapatılabilir.
class BackupNudge extends ConsumerWidget {
  const BackupNudge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).value;
    if (settings == null || ref.watch(_dismissedProvider)) return const SizedBox.shrink();

    final l = context.l10n;
    final today = ref.watch(todayProvider);
    final last = settings.lastBackupAt;
    final String message;
    if (last == null) {
      final month = today.yearMonth;
      final records = ref.watch(txListProvider((
        filter: TxFilter(from: month.addMonths(-1).firstDay, to: month.lastDay),
        limit: _minRecords,
      )));
      if ((records.value?.length ?? 0) < _minRecords) return const SizedBox.shrink();
      message = l.dashBackupNever;
    } else {
      final age = LocalDate.fromDateTime(last.toLocal()).daysUntil(today);
      if (age <= _maxAgeDays) return const SizedBox.shrink();
      message = l.dashBackupOld(age);
    }

    return Padding(
      padding: const EdgeInsets.only(top: Gap.md),
      child: SectionCard(
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, Gap.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.dashBackupTitle, style: context.text.titleMedium),
            Text(message,
                style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText)),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                children: [
                  TextButton(
                    onPressed: ref.read(_dismissedProvider.notifier).dismiss,
                    child: Text(l.dashBackupLater),
                  ),
                  TextButton(
                    onPressed: () => context.push(Routes.backup),
                    child: Text(l.dashBackupAction),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
