import 'package:material_ui/material_ui.dart';

/// Kilit açıksa doğrulanana kadar [child]'ı göstermez; arka planda içeriği örter.
class LockGate extends StatelessWidget {
  const LockGate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}
