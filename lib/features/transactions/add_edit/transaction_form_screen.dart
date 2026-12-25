import 'package:material_ui/material_ui.dart';

import '../../../data/db/tables.dart';

class TransactionFormScreen extends StatelessWidget {
  const TransactionFormScreen({super.key, this.editId, this.initialKind, this.accountId, this.toAccountId, this.amount, this.copyOf});
  final String? editId;
  final TxKind? initialKind;
  final String? accountId;
  final String? toAccountId;
  final int? amount;
  final String? copyOf;

  @override
  Widget build(BuildContext context) => const Scaffold(body: Placeholder());
}
