import 'package:material_ui/material_ui.dart';

/// "Veriler açılamadı, yedekten geri yükle" (§5). Router dışında gösterilir.
class RecoveryScreen extends StatelessWidget {
  const RecoveryScreen({super.key, required this.error});
  final Object error;
  @override
  Widget build(BuildContext context) => const Scaffold(body: Placeholder());
}
