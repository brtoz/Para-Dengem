import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money.dart';
import '../../data/db/tables.dart';
import '../theme/tokens.dart';

/// Tutar metni. İşaret, renk ve ekran okuyucu etiketi birlikte gelir (§6.5).
class AmountText extends StatelessWidget {
  /// Bakiye, kalan, net gibi işareti kendi değerinden gelen tutar; nötr renkte.
  const AmountText(this.kurus, {super.key, this.style, this.color, this.textAlign}) : kind = null;

  /// İşlem tutarı ([kurus] pozitif); işaret ve renk türden gelir.
  const AmountText.tx(this.kurus, TxKind this.kind, {super.key, this.style, this.textAlign})
      : color = null;

  final int kurus;
  final TxKind? kind;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (label, tint, spoken) = switch (kind) {
      TxKind.income => (Money.income(kurus), c.income, 'artı ${Money.spoken(kurus)}'),
      TxKind.expense => (Money.expense(kurus), c.expense, Money.spoken(-kurus)),
      TxKind.transfer => (Money.format(kurus), c.transfer, Money.spoken(kurus)),
      null => (Money.format(kurus), color, Money.spoken(kurus)),
    };
    return Text(
      label,
      semanticsLabel: spoken,
      textAlign: textAlign,
      style: (style ?? context.text.titleMedium)!.copyWith(color: tint),
    );
  }
}

/// Yazarken binlik ayırır: `1250,5` → `1.250,5`. Sona yazılan nokta virgüle çevrilir.
class AmountInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue next) {
    var t = next.text.replaceAll(RegExp(r'[\s\u00A0₺]'), '');
    if (t.isEmpty) return TextEditingValue.empty;

    final inserted = t.length - old.text.length;
    if (inserted > 1) {
      // Yapıştırma: "1250.50" ve "1.250,50" gibi biçimleri ayrıştırıcı çözer.
      final v = Money.parse(t);
      if (v == null) return old;
      return _at(_plainGrouped(v), null);
    }
    if (inserted == 1) {
      final at = next.selection.baseOffset - 1;
      if (at >= 0 && at < t.length && t[at] == '.') {
        t = t.replaceRange(at, at + 1, ',');
      }
    }
    // Sağdaki anlamlı karakter sayısı korunarak imleç yerinde tutulur.
    final right = next.text
        .substring(next.selection.baseOffset.clamp(0, next.text.length))
        .replaceAll('.', '')
        .length;
    t = t.replaceAll('.', '');
    if (!RegExp(r'^\d{0,11}(,\d{0,2})?$').hasMatch(t)) return old;
    final parts = t.split(',');
    var whole = parts[0].replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (whole.isEmpty) whole = '0';
    final grouped = whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => '.');
    return _at(parts.length > 1 ? '$grouped,${parts[1]}' : grouped, right);
  }

  static String _plainGrouped(int v) => Money.format(v, symbol: false).replaceFirst(RegExp(r',00$'), '');

  static TextEditingValue _at(String s, int? right) {
    var offset = s.length;
    for (var left = right ?? 0; left > 0 && offset > 0; offset--) {
      if (s[offset - 1] != '.') left--;
    }
    return TextEditingValue(text: s, selection: TextSelection.collapsed(offset: offset));
  }
}

/// Tutar alanının başlangıç metni: `125050` → `1.250,50`, 0 → boş.
String amountFieldText(int kurus) =>
    kurus == 0 ? '' : AmountInputFormatter._plainGrouped(kurus.abs());

/// Sayısal klavyeli tutar alanı. Değeri `Money.parse(controller.text)` ile okuyun.
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    this.label,
    this.errorText,
    this.helperText,
    this.autofocus = false,
    this.large = false,
    this.focusNode,
    this.onChanged,
    this.textInputAction,
  });
  final TextEditingController controller;
  final String? label;
  final String? errorText;
  final String? helperText;
  final bool autofocus;

  /// Ekranın ana sayısı olarak, büyük tipografiyle.
  final bool large;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        onChanged: onChanged,
        textInputAction: textInputAction,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [AmountInputFormatter()],
        style: large ? context.text.displaySmall : context.text.bodyLarge,
        decoration: InputDecoration(
          labelText: label,
          hintText: '0,00',
          suffixText: '₺',
          suffixStyle: large ? context.text.headlineSmall : null,
          errorText: errorText,
          helperText: helperText,
        ),
      );
}
