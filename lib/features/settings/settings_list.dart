import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';

/// Tek kartta, ince çizgilerle ayrılmış satırlar.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SectionCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0) const Divider(indent: Gap.lg, endIndent: Gap.lg),
              child,
            ],
          ],
        ),
      );
}

/// Başka ekrana ya da seçime götüren satır; [onTap] yoksa yalnızca bilgi verir.
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
  });
  final IconData? icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: icon == null ? null : Icon(icon),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
        onTap: onTap,
      );
}

/// Alttan açılan tek seçimli liste. Vazgeçilirse `null`.
Future<T?> pickOption<T>(
  BuildContext context, {
  required String title,
  required T selected,
  required Map<T, String> options,
}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: RadioGroup<T>(
            groupValue: selected,
            onChanged: (v) => Navigator.pop(context, v),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.sm),
                  child: Semantics(
                      header: true, child: Text(title, style: context.text.titleMedium)),
                ),
                for (final MapEntry(:key, :value) in options.entries)
                  RadioListTile<T>(value: key, title: Text(value), toggleable: key == selected),
                const SizedBox(height: Gap.sm),
              ],
            ),
          ),
        ),
      ),
    );
