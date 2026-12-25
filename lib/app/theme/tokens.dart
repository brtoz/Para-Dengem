import 'package:material_ui/material_ui.dart';

/// Boşluk ızgarası (§6.4).
abstract final class Gap {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32;
  static const screen = EdgeInsets.symmetric(horizontal: lg);
}

abstract final class Radii {
  static const double card = 16, button = 12, chip = 8;
}

/// Material'ın renk rollerinde karşılığı olmayan anlamsal renkler (§6.2).
/// Ekranlarda doğrudan hex kullanılmaz: `context.colors.income`.
@immutable
class KeseColors extends ThemeExtension<KeseColors> {
  const KeseColors({
    required this.income,
    required this.expense,
    required this.warning,
    required this.transfer,
    required this.inputBorder,
    required this.divider,
    required this.secondaryText,
    required this.palette,
  });

  final Color income;
  final Color expense;
  final Color warning;
  final Color transfer;
  final Color inputBorder;
  final Color divider;
  final Color secondaryText;

  /// Hesap/kategori rengi ve grafik dilimleri; anahtarlar veritabanında saklanır.
  final Map<String, Color> palette;

  Color named(String key) => palette[key] ?? palette['slate']!;

  static const light = KeseColors(
    income: Color(0xFF15803D),
    expense: Color(0xFFB91C1C),
    warning: Color(0xFFB45309),
    transfer: Color(0xFF4B5563),
    inputBorder: Color(0xFF6B7280),
    divider: Color(0xFFD1D5DB),
    secondaryText: Color(0xFF4B5563),
    palette: {
      'blue': Color(0xFF2563EB),
      'teal': Color(0xFF0D9488),
      'amber': Color(0xFFD97706),
      'pink': Color(0xFFDB2777),
      'violet': Color(0xFF7C3AED),
      'green': Color(0xFF65A30D),
      'slate': Color(0xFF475569),
    },
  );

  static const dark = KeseColors(
    income: Color(0xFF4ADE80),
    expense: Color(0xFFF87171),
    warning: Color(0xFFFBBF24),
    transfer: Color(0xFF9CA3AF),
    inputBorder: Color(0xFF8B95A3),
    divider: Color(0xFF2A313C),
    secondaryText: Color(0xFF9CA3AF),
    palette: {
      'blue': Color(0xFF60A5FA),
      'teal': Color(0xFF2DD4BF),
      'amber': Color(0xFFFBBF24),
      'pink': Color(0xFFF472B6),
      'violet': Color(0xFFA78BFA),
      'green': Color(0xFFA3E635),
      'slate': Color(0xFF94A3B8),
    },
  );

  @override
  KeseColors copyWith() => this;

  @override
  KeseColors lerp(KeseColors? other, double t) => t < 0.5 || other == null ? this : other;
}

extension ThemeContext on BuildContext {
  KeseColors get colors => Theme.of(this).extension<KeseColors>()!;
  ColorScheme get scheme => Theme.of(this).colorScheme;
  TextTheme get text => Theme.of(this).textTheme;
}
