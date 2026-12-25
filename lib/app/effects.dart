import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Veritabanı hazırken çalışan yan etkiler: gün dönümü bakımı, bildirimler,
/// pencere güvenliği.
class AppEffects extends ConsumerWidget {
  const AppEffects({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) => child;
}
