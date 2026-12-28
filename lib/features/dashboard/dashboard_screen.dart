import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../app/widgets/tx_tile.dart';
import '../../data/repositories/models.dart';
import '../reports/advice_section.dart';
import 'backup_nudge.dart';
import 'dashboard_cards.dart';
import 'pending_card.dart';

/// Özet sekmesi (§5): ayın neti, harcama dağılımı, bütçe, bekleyenler, kart ödemeleri, hesaplar, son işlemler.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final month = ref.watch(todayProvider).yearMonth;
    final hasAny = ref.watch(hasAnyTxProvider);
    final totals = ref.watch(monthTotalsProvider(month));
    final expenses = ref.watch(monthExpensesProvider(month));
    final budgets = ref.watch(budgetsProvider(month));
    final pending = ref.watch(pendingTxProvider);
    final cards = ref.watch(cardsProvider);
    final balances = ref.watch(balancesProvider);
    final recent = ref.watch(recentTxProvider);

    // Bölümler tek tek belirip sayfayı zıplatmasın diye ilk yükleme birlikte beklenir.
    final loading = [hasAny, totals, expenses, budgets, pending, cards, balances, recent]
        .any((v) => !v.hasValue && !v.hasError);

    final empty = hasAny.value == false;
    final accounts = _section(balances, (list) {
      final useful = empty ? list.any((b) => b.balance != 0) : list.isNotEmpty;
      return useful ? AccountsStrip(list) : null;
    });

    return Scaffold(
      appBar: AppBar(title: Text(l.navDashboard)),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, 96),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (empty)
                    const FirstExpense()
                  else ...[
                    ?_section(totals, MonthCard.new),
                    const SizedBox(height: Gap.md),
                    ?_section(expenses, (list) => list.isEmpty ? null : SpendingCard(month, list)),
                    ?_section(budgets, (list) => BudgetCard(
                        list.where((b) => b.budget.categoryId == null).firstOrNull)),
                    const AdviceCard(),
                    ?_section(pending, PendingCard.new),
                  ],
                  ?_section(cards, (list) => CardPayments(list)),
                  if (!empty) const BackupNudge(),
                  ?accounts,
                  if (!empty)
                    ?_section(recent, (list) => list.isEmpty ? null : _Recent(list)),
                ],
              ),
            ),
    );
  }

  /// Bir bölümün hatası diğerlerini gizlemez.
  static Widget? _section<T>(AsyncValue<T> value, Widget? Function(T) builder) {
    if (value.hasValue) return builder(value.requireValue);
    return const _SectionError();
  }
}

class _SectionError extends StatelessWidget {
  const _SectionError();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Gap.md),
        child: SectionCard(
          child: Row(
            children: [
              Icon(AppIcons.warning, color: context.colors.secondaryText),
              const SizedBox(width: Gap.md),
              Expanded(child: Text(context.l10n.commonLoadError)),
            ],
          ),
        ),
      );
}

class _Recent extends StatelessWidget {
  const _Recent(this.items);
  final List<TxView> items;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          l.dashRecent,
          action: TextButton(
            onPressed: () => context.go(Routes.transactions),
            child: Text(l.dashAll, semanticsLabel: l.dashAllTransactions),
          ),
        ),
        SectionCard(
          padding: const EdgeInsets.symmetric(vertical: Gap.xs),
          child: Column(
            children: [
              for (final t in items)
                TxTile(t, showDate: true, onTap: () => context.push(Routes.tx(t.tx.id))),
            ],
          ),
        ),
      ],
    );
  }
}
