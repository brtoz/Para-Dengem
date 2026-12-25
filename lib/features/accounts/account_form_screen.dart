import 'package:material_ui/material_ui.dart';

import '../../data/db/tables.dart';

class AccountFormScreen extends StatelessWidget {
  const AccountFormScreen({super.key, this.editId, this.initialType});
  final String? editId;
  final AccountType? initialType;

  @override
  Widget build(BuildContext context) => const Scaffold(body: Placeholder());
}
