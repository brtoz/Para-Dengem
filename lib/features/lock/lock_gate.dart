import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import 'lock_controller.dart';
import 'lock_screen.dart';

/// Kilit açıksa doğrulanana kadar [child]'ı göstermez; arka planda içeriği örter.
///
/// Navigator ve Overlay'in dışındadır: burada iletişim kutusu, Tooltip ve metin
/// alanı kullanılamaz.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> with WidgetsBindingObserver {
  /// İlk açılıştan önce içerik hiç kurulmaz; sonra durumu korunur.
  bool _opened = false;
  bool _inactive = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Android 13+: son uygulamalar önizlemesi. Eski sürümlerde yalnızca örtü çalışır.
    ref.listenManual(lockProvider.select((s) => s.value?.enabled), (_, enabled) {
      if (enabled == null) return;
      const MethodChannel('para_dengem/window')
          .invokeMethod<void>('setHideInRecents', enabled)
          .ignore();
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(lockProvider.notifier);
    switch (state) {
      case AppLifecycleState.resumed:
        lock.onResumed();
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached:
        lock.onHidden();
    }
    setState(() => _inactive = state != AppLifecycleState.resumed);
  }

  bool get _blocked => ref.read(lockProvider).value?.locked ?? true;

  // Bu gözlemci router'dan önce kayıtlıdır: geri tuşu kilidin altındaki ekranı
  // değiştirmez, uygulamadan çıkar.
  @override
  Future<bool> didPopRoute() async {
    if (!_blocked) return false;
    await SystemNavigator.pop();
    return true;
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) => _blocked;

  @override
  void handleCommitBackGesture() => SystemNavigator.pop();

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(lockProvider);
    final state = lock.isLoading || lock.hasError ? null : lock.value;
    final open = state != null && !state.locked;
    if (open) _opened = true;
    final Widget? cover = switch (state) {
      null => lock.hasError && !lock.isLoading ? const _LoadError() : const LockSurface(),
      AppLock(locked: true) => const LockScreen(),
      AppLock(enabled: true) when _inactive => const _PrivacyCover(),
      _ => null,
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_opened)
          // Offstage: durum korunur; boyama, dokunma ve ekran okuyucu kapanır.
          Offstage(
            offstage: cover != null,
            child: TickerMode(
              enabled: cover == null,
              child: ExcludeFocus(excluding: !open, child: widget.child),
            ),
          ),
        ?cover,
      ],
    );
  }
}

/// Opak tam ekran zemin. `Scaffold` değildir: bekleyen bir bildirim çubuğu
/// (tutar içerebilir) kilidin üzerinde görünmesin.
class LockSurface extends StatelessWidget {
  const LockSurface({super.key, this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: Material(
          color: context.scheme.surface,
          child: child == null ? null : SafeArea(child: child!),
        ),
      );
}

class LockBrand extends StatelessWidget {
  const LockBrand({super.key});
  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.account_balance_wallet, size: 40, color: context.scheme.primary),
          const SizedBox(height: Gap.xs),
          Text(context.l10n.appTitle, style: context.text.titleLarge),
        ],
      );
}

class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();
  @override
  Widget build(BuildContext context) =>
      const LockSurface(child: Center(child: ExcludeSemantics(child: LockBrand())));
}

class _LoadError extends ConsumerWidget {
  const _LoadError();
  @override
  Widget build(BuildContext context, WidgetRef ref) => LockSurface(
        child: EmptyState(
          icon: Icons.lock_outline,
          message: context.l10n.lockLoadError,
          actionLabel: context.l10n.lockRetry,
          onAction: () => ref.invalidate(lockProvider),
        ),
      );
}
