import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/date/local_date.dart';
import '../../data/repositories/models.dart';
import '../../l10n/app_localizations.dart';
import '../theme/icons.dart';
import '../theme/tokens.dart';

extension L10nContext on BuildContext {
  L10n get l10n => L10n.of(this);
}

/// Yüzey rengi üzerinde 16 dp köşeli kart.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Gap.lg),
    this.onTap,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

/// Bölüm başlığı; ekran okuyucuda başlık olarak duyurulur.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action});
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Gap.lg, bottom: Gap.sm),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                  header: true, child: Text(title, style: context.text.titleMedium)),
            ),
            ?action,
          ],
        ),
      );
}

/// Kategori/hesap ikonu, kendi renginin açık tonunda dairesel zeminde.
class IconBubble extends StatelessWidget {
  const IconBubble({super.key, required this.icon, required this.color, this.size = 40});

  /// `AppIcons` anahtarı.
  final String icon;

  /// `AppColors.palette` anahtarı.
  final String color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors.named(color);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: c.withValues(alpha: .14), shape: BoxShape.circle),
        child: Icon(AppIcons.of(icon), color: c, size: size * .55),
      ),
    );
  }
}

/// Tek cümle + tek düğme (§6.5).
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.icon,
    this.actionLabel,
    this.onAction,
  });
  final String message;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Gap.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 40, color: context.colors.secondaryText),
                const SizedBox(height: Gap.md),
              ],
              Text(message, style: context.text.bodyLarge, textAlign: TextAlign.center),
              if (actionLabel != null) ...[
                const SizedBox(height: Gap.lg),
                FilledButton(onPressed: onAction, child: Text(actionLabel!)),
              ],
            ],
          ),
        ),
      );
}

/// Akışın yüklenme/hata/veri durumlarını tek yerde toplar. Yenilenirken eski veri kalır.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.builder});
  final AsyncValue<T> value;
  final Widget Function(BuildContext, T) builder;

  @override
  Widget build(BuildContext context) => switch (value) {
        AsyncValue(hasValue: true, :final value) => builder(context, value as T),
        AsyncError() => EmptyState(message: context.l10n.commonLoadError, icon: AppIcons.warning),
        _ => const Center(
            child: Padding(padding: EdgeInsets.all(Gap.xl), child: CircularProgressIndicator())),
      };
}

/// ‹ Aralık 2026 ›
class MonthSelector extends StatelessWidget {
  const MonthSelector({super.key, required this.month, required this.onChanged});
  final YearMonth month;
  final ValueChanged<YearMonth> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: context.l10n.commonPreviousMonth,
            icon: const Icon(Icons.chevron_left),
            onPressed: () => onChanged(month.addMonths(-1)),
          ),
          Flexible(
            child: Semantics(
              liveRegion: true,
              child: Text(month.label,
                  style: context.text.titleMedium, textAlign: TextAlign.center),
            ),
          ),
          IconButton(
            tooltip: context.l10n.commonNextMonth,
            icon: const Icon(Icons.chevron_right),
            onPressed: () => onChanged(month.addMonths(1)),
          ),
        ],
      );
}

Future<LocalDate?> pickDate(BuildContext context,
    {required LocalDate initial, LocalDate? first, LocalDate? last}) async {
  final f = first ?? LocalDate(2000, 1, 1);
  final l = last ?? LocalDate(2100, 12, 31);
  final i = initial < f ? f : (initial > l ? l : initial);
  final picked = await showDatePicker(
    context: context,
    initialDate: i.toDateTime(),
    firstDate: f.toDateTime(),
    lastDate: l.toDateTime(),
  );
  return picked == null ? null : LocalDate.fromDateTime(picked);
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Silme sonrası 5 saniyelik "Geri al" (§6.5). Ekran kapansa da çalışır.
void showUndo(BuildContext context, String message, Future<void> Function() onUndo) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 5),
      persist: false,
      action: SnackBarAction(label: context.l10n.commonUndo, onPressed: onUndo),
    ));
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: message == null ? null : Text(message),
        scrollable: true,
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.l10n.commonCancel)),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: context.scheme.error,
                    foregroundColor: context.scheme.onError)
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    ) ??
    false;

/// İş kuralı ihlalinin kullanıcı metni.
String domainErrorText(L10n l, DomainError e) => switch (e) {
      DomainError.amountRequired => l.errAmountRequired,
      DomainError.sameAccount => l.errSameAccount,
      DomainError.accountArchived => l.errAccountArchived,
      DomainError.accountHasTransactions => l.errAccountHasTransactions,
      DomainError.categoryInUse => l.errCategoryInUse,
      DomainError.categoryProtected => l.errCategoryProtected,
      DomainError.categoryKindMismatch => l.errCategoryKindMismatch,
      DomainError.installmentNeedsCard => l.errInstallmentNeedsCard,
      DomainError.installmentCount => l.errInstallmentCount,
      DomainError.installmentAmountTooSmall => l.errInstallmentAmountTooSmall,
      DomainError.installmentWithRecurring => l.errInstallmentWithRecurring,
      DomainError.cardSettingsMissing => l.errCardSettingsMissing,
      DomainError.invalidRange => l.errInvalidRange,
      DomainError.notFound => l.errNotFound,
    };

/// [action]'ı çalıştırır; [DomainException] olursa mesajını gösterir ve `false` döner.
Future<bool> guardDomain(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } on DomainException catch (e) {
    if (context.mounted) showMessage(context, domainErrorText(context.l10n, e.error));
    return false;
  }
}

/// Kaydedilmemiş değişiklik varken geri dönüşte onay ister. [dirty] geri tuşu
/// anında okunur; yazarken formun yeniden kurulması gerekmez.
class DiscardGuard extends StatelessWidget {
  const DiscardGuard({super.key, required this.dirty, required this.child, this.busy = false});
  final bool Function() dirty;

  /// Kayıt sürerken geri dönüş yok sayılır.
  final bool busy;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop || busy) return;
          final l = context.l10n;
          if (dirty() &&
              !await confirm(context,
                  title: l.txFormDiscardTitle,
                  message: l.txFormDiscardMessage,
                  confirmLabel: l.txFormDiscard)) {
            return;
          }
          if (context.mounted) Navigator.pop(context);
        },
        child: child,
      );
}
