import 'package:flutter_test/flutter_test.dart';
import 'package:para_dengem/app/theme/tokens.dart';
import 'package:para_dengem/app/theme/theme.dart';
import 'package:para_dengem/app/widgets/amount.dart';
import 'package:material_ui/material_ui.dart';

import '../support/pump.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + .05) / ((x > y ? y : x) + .05);
}

void main() {
  testApp('dört sekme ve "+" düğmesi', (tester, env) async {
    await pumpApp(tester, env);
    for (final t in ['Özet', 'İşlemler', 'Bütçe', 'Daha fazla']) {
      expect(find.widgetWithText(NavigationBar, t), findsOneWidget);
    }
    expect(find.byTooltip('İşlem ekle'), findsOneWidget);
  });

  test('renk çiftleri WCAG 2.2 AA kontrastını sağlar (§6.7)', () {
    for (final b in Brightness.values) {
      final t = appTheme(b);
      final k = t.extension<AppColors>()!;
      final s = t.colorScheme;
      for (final bg in [s.surface, s.surfaceContainerLow]) {
        final text = {
          'metin': s.onSurface,
          'ikincil': k.secondaryText,
          'gelir': k.income,
          'gider': k.expense,
          'uyarı': k.warning,
          'transfer': k.transfer,
          'birincil': s.primary,
        };
        text.forEach((n, c) =>
            expect(_contrast(c, bg), greaterThanOrEqualTo(4.5), reason: '$b $n / $bg'));
        expect(_contrast(k.inputBorder, bg), greaterThanOrEqualTo(3), reason: '$b kenarlık');
        k.palette.forEach((n, c) => expect(_contrast(c, s.surface), greaterThanOrEqualTo(2.9),
            reason: '$b grafik $n')); // aralarında ayrıca 2 px boşluk ve etiket var (§6.2)
      }
      expect(_contrast(s.onPrimary, s.primary), greaterThanOrEqualTo(4.5));
      expect(_contrast(s.onError, s.error), greaterThanOrEqualTo(4.5));
      expect(_contrast(t.snackBarTheme.actionTextColor!, t.snackBarTheme.backgroundColor!),
          greaterThanOrEqualTo(4.5));
    }
  });

  test('tutar alanı biçimlendirici', () {
    final f = AmountInputFormatter();
    String type(String keys) {
      var v = TextEditingValue.empty;
      for (final k in keys.split('')) {
        final at = v.text.isEmpty ? 0 : v.selection.baseOffset;
        v = f.formatEditUpdate(
            v,
            TextEditingValue(
                text: v.text.replaceRange(at, at, k),
                selection: TextSelection.collapsed(offset: at + 1)));
      }
      return v.text;
    }

    expect(type('1250,5'), '1.250,5');
    expect(type('1250.50'), '1.250,50');
    expect(type('1234567'), '1.234.567');
    expect(type('12,345'), '12,34');
    expect(type('007'), '7');
    expect(type(',5'), '0,5');
    expect(type('0,05'), '0,05');
    TextEditingValue paste(String s) => f.formatEditUpdate(TextEditingValue.empty,
        TextEditingValue(text: s, selection: TextSelection.collapsed(offset: s.length)));
    expect(paste('1250.50').text, '1.250,50');
    expect(paste('1.250,50 ₺').text, '1.250,50');
    expect(paste('abc').text, '');
    // Ortadan silme imleci korur: 1.2|34 → 1|34
    final v = f.formatEditUpdate(
        const TextEditingValue(text: '1.234', selection: TextSelection.collapsed(offset: 3)),
        const TextEditingValue(text: '1.34', selection: TextSelection.collapsed(offset: 2)));
    expect((v.text, v.selection.baseOffset), ('134', 1));
  });
}
