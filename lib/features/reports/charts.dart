import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import '../../core/date/local_date.dart';
import '../../core/money/money.dart';
import '../../data/db/seed.dart';
import '../../data/repositories/models.dart';
import '../../l10n/app_localizations.dart';

/// Kısa bir büyüme hareketi; "Hareketi azalt" açıksa grafik doğrudan çizilir.
class _Grow extends StatelessWidget {
  const _Grow({required this.builder});
  final Widget Function(double t) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        curve: Curves.easeOut,
        builder: (_, t, _) => builder(t),
      );
}

TextPainter _text(String text, TextStyle style, TextScaler scaler) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();

// ------------------------------------------------------------------- sütunlar

/// Ay ay gelir ve gider sütunları. Gider ayrıca çapraz taranır (§6.6).
class MonthBars extends StatelessWidget {
  const MonthBars({super.key, required this.months});
  final List<MonthTotals> months;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final surface = context.scheme.surfaceContainerLow;
    final scaler = MediaQuery.textScalerOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Wrap(
            spacing: Gap.lg,
            children: [
              for (final (name, color, hatched) in [
                (l.commonIncome, c.income, false),
                (l.commonExpense, c.expense, true),
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomPaint(
                        size: const Size.square(12),
                        painter: _SwatchPainter(color, hatched ? surface : null)),
                    const SizedBox(width: Gap.sm),
                    Text(name, style: context.text.bodyMedium),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: Gap.md),
        Semantics(
          container: true,
          image: true,
          label: [
            for (final m in months)
              if (m.income != 0 || m.expense != 0) monthSpoken(l, m),
          ].join('. '),
          child: _Grow(
            builder: (t) => CustomPaint(
              size: Size.fromHeight(160 + scaler.scale(28)),
              painter: _BarsPainter(
                months: months,
                t: t,
                l: l,
                income: c.income,
                expense: c.expense,
                grid: c.divider,
                surface: surface,
                label: context.text.bodySmall!,
                scaler: scaler,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// "Aralık: gelir 40000 lira, gider 31250 lira, net 8750 lira"
String monthSpoken(L10n l, MonthTotals m) => l.repMonthSpoken(
    m.month.name, Money.spoken(m.income), Money.spoken(m.expense), Money.spoken(m.net));

/// Eksen adımı (lira): en çok 4 aralık, 1-2-5 dizisinden.
int axisStep(int maxLira) {
  for (var p = 1;; p *= 10) {
    for (final k in const [1, 2, 5]) {
      if (k * p * 4 >= maxLira) return k * p;
    }
  }
}

String _axisLabel(L10n l, int lira) {
  String n(int unit) => (lira / unit).toStringAsFixed(lira % unit == 0 ? 0 : 1).replaceAll('.', ',');
  return switch (lira) {
    >= 1000000000 => l.repBillion(n(1000000000)),
    >= 1000000 => l.repMillion(n(1000000)),
    >= 1000 => l.repThousand(n(1000)),
    _ => '$lira',
  };
}

void _paintBar(Canvas canvas, RRect r, Color color, Color? hatch) {
  canvas.drawRRect(r, Paint()..color = color);
  if (hatch == null) return;
  final line = Paint()
    ..color = hatch
    ..strokeWidth = 1.5;
  canvas
    ..save()
    ..clipRRect(r);
  for (var y = r.bottom + r.width; y > r.top; y -= 6) {
    canvas.drawLine(Offset(r.left, y), Offset(r.right, y - r.width), line);
  }
  canvas.restore();
}

class _SwatchPainter extends CustomPainter {
  const _SwatchPainter(this.color, this.hatch);
  final Color color;
  final Color? hatch;

  @override
  void paint(Canvas canvas, Size size) => _paintBar(
      canvas, RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(2)), color, hatch);

  @override
  bool shouldRepaint(_SwatchPainter old) => old.color != color || old.hatch != hatch;
}

class _BarsPainter extends CustomPainter {
  const _BarsPainter({
    required this.months,
    required this.t,
    required this.l,
    required this.income,
    required this.expense,
    required this.grid,
    required this.surface,
    required this.label,
    required this.scaler,
  });
  final List<MonthTotals> months;
  final double t;
  final L10n l;
  final Color income;
  final Color expense;
  final Color grid;
  final Color surface;
  final TextStyle label;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final maxKurus = months.fold(0, (a, m) => math.max(a, math.max(m.income, m.expense)));
    final maxLira = math.max(1, (maxKurus + 99) ~/ 100);
    final step = axisStep(maxLira);
    final ticks = [
      for (var v = 0; v < maxLira + step; v += step) (v, _text(_axisLabel(l, v), label, scaler)),
    ];
    final top = ticks.first.$2.height / 2;
    final base = size.height - ticks.first.$2.height - Gap.sm;
    final left = ticks.map((e) => e.$2.width).reduce(math.max) + Gap.sm;
    double y(num lira) => base - (base - top) * lira / ticks.last.$1;

    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final (v, tp) in ticks) {
      canvas.drawLine(Offset(left, y(v)), Offset(size.width, y(v)), line);
      tp.paint(canvas, Offset(left - Gap.sm - tp.width, y(v) - tp.height / 2));
    }

    final slot = (size.width - left) / months.length;
    final bar = math.min(20.0, (slot - 2 - math.max(4, slot * .25)) / 2);
    List<TextPainter> labels(String Function(YearMonth) name) =>
        [for (final m in months) _text(name(m.month), label, scaler)];
    double widest(List<TextPainter> l) => l.map((n) => n.width).reduce(math.max) + 2;
    var names = labels((m) => m.shortLabel);
    // Tam yılda ayların sırası bellidir; dar sütunda baş harf yeter (O Ş M N …).
    if (months.length == 12 && widest(names) > slot) names = labels((m) => m.shortLabel[0]);
    final every = (widest(names) / slot).ceil();

    for (final (i, m) in months.indexed) {
      final x = left + slot * (i + .5);
      for (final (amount, color, hatch, from) in [
        (m.income, income, null, x - 1 - bar),
        (m.expense, expense, surface, x + 1),
      ]) {
        if (amount == 0) continue;
        final h = math.max(2.0, (base - y(amount / 100)) * t);
        _paintBar(
          canvas,
          RRect.fromRectAndCorners(Rect.fromLTWH(from, base - h, bar, h),
              topLeft: const Radius.circular(4), topRight: const Radius.circular(4)),
          color,
          hatch,
        );
      }
      // Sığmayan ay adları seyreltilir; son ay her zaman yazılır.
      if ((months.length - 1 - i) % every == 0) {
        final n = names[i];
        n.paint(canvas,
            Offset((x - n.width / 2).clamp(left, size.width - n.width), base + Gap.sm));
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.t != t || old.months != months || old.surface != surface || old.scaler != scaler;
}

// --------------------------------------------------------------------- pasta

/// Pastadaki bir dilim. [color] palet anahtarıdır; listedeki ikon da aynı rengi alır.
class PieSlice {
  const PieSlice({required this.color, required this.totals, this.isOther = false});
  final String color;
  final List<CategoryTotal> totals;
  final bool isOther;

  int get amount => totals.fold(0, (s, t) => s + t.amount);
}

/// En çok [max] kategori + "Diğer". Kategoriler kendi rengini korur; renk doluysa boştaki
/// ilk renge geçilir, böylece aynı renkli iki kategori karışmaz. "Diğer" kategorisi ve
/// sığmayanlar aynı gri dilimde toplanır.
List<PieSlice> pieSlices(List<CategoryTotal> totals, {int max = 6}) {
  bool isOther(CategoryTotal t) =>
      t.category.id == SeedIds.otherExpense || t.category.id == SeedIds.otherIncome;
  final named = totals.where((t) => !isOther(t)).take(max).toList();
  final rest = totals.where((t) => !named.contains(t)).toList();

  final free = AppColors.light.palette.keys.where((k) => k != 'slate').toList();
  final colors = <CategoryTotal, String>{};
  for (final t in named) {
    if (free.remove(t.category.color)) colors[t] = t.category.color;
  }
  for (final t in named) {
    colors[t] ??= free.removeAt(0);
  }
  return [
    for (final t in named) PieSlice(color: colors[t]!, totals: [t]),
    if (rest.isNotEmpty) PieSlice(color: 'slate', totals: rest, isOther: true),
  ];
}

String slicePercent(PieSlice s, List<PieSlice> all) =>
    Money.percent(Money.perMille(s.amount, all.fold(0, (sum, e) => sum + e.amount)));

String sliceName(L10n l, PieSlice s) => s.isOther ? l.repOther : s.totals.single.category.name;

/// "Market: 720 lira, %21,3. Kira: …"
String slicesSpoken(L10n l, List<PieSlice> slices) => [
      for (final s in slices)
        l.repShare(sliceName(l, s), Money.spoken(s.amount), slicePercent(s, slices)),
    ].join('. ');

class CategoryPie extends StatelessWidget {
  const CategoryPie({super.key, required this.slices, required this.semanticLabel, this.size = 240});
  final List<PieSlice> slices;
  final double size;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        image: true,
        label: semanticLabel,
        child: Center(
          child: _Grow(
            builder: (t) => CustomPaint(
              size: Size.square(size),
              painter: _PiePainter(
                slices: slices,
                t: t,
                colors: context.colors,
                surface: context.scheme.surfaceContainerLow,
                label: context.text.labelLarge!,
                scaler: MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ),
      );
}

/// Dilim üstündeki yazı: beyaz yeterince okunmuyorsa siyah (en az 4,5:1).
Color onSlice(Color c) =>
    1.05 / (c.computeLuminance() + .05) >= 4.5 ? Colors.white : Colors.black;

class _PiePainter extends CustomPainter {
  const _PiePainter({
    required this.slices,
    required this.t,
    required this.colors,
    required this.surface,
    required this.label,
    required this.scaler,
  });
  final List<PieSlice> slices;
  final double t;
  final AppColors colors;
  final Color surface;
  final TextStyle label;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final sum = slices.fold(0, (s, e) => s + e.amount);
    Offset at(double angle, double r) => center + Offset(math.cos(angle), math.sin(angle)) * r;

    var start = -math.pi / 2;
    final edges = <double>[];
    for (final s in slices) {
      final sweep = 2 * math.pi * s.amount / sum * t;
      final color = colors.named(s.color);
      canvas.drawArc(Rect.fromCircle(center: center, radius: radius), start, sweep, true,
          Paint()..color = color);

      // Dilimi renkten bağımsız tanıtan ikon ve yüzde; sığmayan listeye bırakılır.
      final icon = AppIcons.of(s.isOther ? 'more' : s.totals.single.category.icon);
      final glyph = _text(
          String.fromCharCode(icon.codePoint),
          TextStyle(
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              fontSize: 20,
              color: onSlice(color)),
          TextScaler.noScaling);
      final percent = _text(Money.percent(Money.perMille(s.amount, sum)),
          label.copyWith(color: onSlice(color)), scaler);
      final whole = slices.length == 1;
      final middle = whole ? center : at(start + sweep / 2, radius * .68);
      final both = Size(math.max(glyph.width, percent.width), glyph.height + percent.height);
      if (whole || _fits(both, sweep, radius)) {
        final top = middle.dy - both.height / 2;
        glyph.paint(canvas, Offset(middle.dx - glyph.width / 2, top));
        percent.paint(canvas, Offset(middle.dx - percent.width / 2, top + glyph.height));
      } else if (_fits(glyph.size, sweep, radius)) {
        glyph.paint(canvas, middle - Offset(glyph.width / 2, glyph.height / 2));
      }
      edges.add(start);
      start += sweep;
    }
    if (slices.length > 1) {
      final gap = Paint()
        ..color = surface
        ..strokeWidth = 2;
      for (final a in edges) {
        canvas.drawLine(center, at(a, radius + 1), gap);
      }
    }
  }

  /// [box]'ın çevrel çemberi, merkezi yarıçapın .68'inde olan dilime sığıyor mu?
  static bool _fits(Size box, double sweep, double radius) {
    final r = math.sqrt(box.width * box.width + box.height * box.height) / 2;
    final side = sweep >= math.pi ? radius : radius * .68 * math.sin(sweep / 2);
    return r <= side && r <= radius * .32;
  }

  @override
  bool shouldRepaint(_PiePainter old) =>
      old.t != t || old.slices != slices || old.surface != surface || old.scaler != scaler;
}
