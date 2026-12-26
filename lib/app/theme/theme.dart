import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final k = dark ? AppColors.dark : AppColors.light;
  final bg = dark ? const Color(0xFF0B0F14) : const Color(0xFFFFFFFF);
  final surface = dark ? const Color(0xFF151A21) : const Color(0xFFF5F7FA);
  final onBg = dark ? const Color(0xFFE5E7EB) : const Color(0xFF111827);
  final primary = dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
  final onPrimary = dark ? const Color(0xFF0B0F14) : const Color(0xFFFFFFFF);
  final selected = Color.alphaBlend(primary.withValues(alpha: dark ? .22 : .12), bg);

  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB), brightness: brightness)
      .copyWith(
    primary: primary,
    onPrimary: onPrimary,
    primaryContainer: selected,
    onPrimaryContainer: onBg,
    secondaryContainer: selected,
    onSecondaryContainer: onBg,
    surface: bg,
    onSurface: onBg,
    onSurfaceVariant: k.secondaryText,
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: bg,
    surfaceContainerLow: surface,
    surfaceContainer: surface,
    surfaceContainerHigh: surface,
    surfaceContainerHighest: dark ? const Color(0xFF1F2630) : const Color(0xFFE9EDF2),
    outline: k.inputBorder,
    outlineVariant: k.divider,
    error: k.expense,
    onError: onPrimary,
  );

  // Tutarlar alt alta hizalansın (§6.3).
  const tabular = [FontFeature.tabularFigures()];
  TextStyle style(double size, double height, FontWeight weight, [Color? color]) => TextStyle(
        // Bileşen temalarına doğrudan verilen stiller aileyi kendiliğinden almaz.
        fontFamily: 'Roboto',
        fontSize: size,
        height: height / size,
        fontWeight: weight,
        color: color ?? onBg,
        letterSpacing: 0,
        fontFeatures: tabular,
      );

  final text = TextTheme(
    displaySmall: style(34, 40, FontWeight.w700),
    headlineMedium: style(28, 34, FontWeight.w700),
    headlineSmall: style(22, 28, FontWeight.w600),
    titleLarge: style(22, 28, FontWeight.w600),
    titleMedium: style(16, 24, FontWeight.w600),
    titleSmall: style(14, 20, FontWeight.w600),
    bodyLarge: style(16, 24, FontWeight.w400),
    bodyMedium: style(14, 20, FontWeight.w400),
    bodySmall: style(12, 16, FontWeight.w400, k.secondaryText),
    labelLarge: style(14, 20, FontWeight.w600),
    labelMedium: style(12, 16, FontWeight.w500),
    labelSmall: style(12, 16, FontWeight.w500, k.secondaryText),
  );

  final buttonShape =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button));
  const buttonSize = Size(64, 48);
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.button),
        borderSide: BorderSide(color: c, width: w),
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    textTheme: text,
    extensions: [k],
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    dividerTheme: DividerThemeData(color: k.divider, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: onBg,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card)),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: buttonSize, shape: buttonShape)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            minimumSize: buttonSize,
            shape: buttonShape,
            side: BorderSide(color: k.inputBorder))),
    textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48), shape: buttonShape)),
    iconButtonTheme:
        IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48))),
    inputDecorationTheme: InputDecorationTheme(
      border: border(k.inputBorder),
      enabledBorder: border(k.inputBorder),
      focusedBorder: border(primary, 2),
      errorBorder: border(k.expense),
      focusedErrorBorder: border(k.expense, 2),
      labelStyle: TextStyle(color: k.secondaryText),
      hintStyle: TextStyle(color: k.secondaryText),
      errorMaxLines: 3,
      helperMaxLines: 3,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: bg,
      selectedColor: selected,
      side: BorderSide(color: k.inputBorder),
      labelStyle: text.labelLarge,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.chip)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: surface,
      indicatorColor: selected,
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: onPrimary,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.card)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: onBg,
      contentTextStyle: text.bodyMedium!.copyWith(color: bg),
      actionTextColor: dark ? const Color(0xFF1D4ED8) : const Color(0xFF93C5FD),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.button)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: bg,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.card))),
    ),
    listTileTheme: ListTileThemeData(
      minVerticalPadding: Gap.md,
      titleTextStyle: text.bodyLarge,
      subtitleTextStyle: text.bodyMedium!.copyWith(color: k.secondaryText),
      iconColor: k.secondaryText,
    ),
  );
}
