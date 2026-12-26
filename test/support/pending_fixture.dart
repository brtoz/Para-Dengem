import 'package:para_dengem/core/date/recurrence.dart';
import 'package:para_dengem/data/db/tables.dart';
import 'package:para_dengem/data/repositories/models.dart';

import 'fixtures.dart';

/// İlk bekleyen dönemi [first] olan aylık, onaylı kural. Kullanıcının girdiği, gerçekleşmiş sayılan
/// ilk dönem ayrıca silinir.
Future<void> addPending(TestEnv env, String account, int amount, String first,
    {String category = grocery, String note = ''}) async {
  final today = env.today;
  final date = d(first);
  env.today = date.yearMonth.addMonths(-1).clampDay(date.day);
  await env.recurring.add(RuleDraft(
    template: TxDraft(
        kind: TxKind.expense,
        amount: amount,
        accountId: account,
        categoryId: category,
        date: env.today,
        note: note),
    frequency: Frequency.monthly,
    mode: RecurringMode.confirm,
  ));
  final entered = await env.transactions.watch(TxFilter(from: env.today, to: env.today)).first;
  await env.transactions
      .delete(entered.firstWhere((t) => t.tx.recurringRuleId != null && t.tx.note == note).tx.id);
  env.today = today;
  await env.recurring.generateDue();
}
