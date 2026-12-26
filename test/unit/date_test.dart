import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:para_dengem/core/date/local_date.dart';
import 'package:para_dengem/core/date/recurrence.dart';
import 'package:para_dengem/core/date/statement_cycle.dart';

LocalDate d(String s) => LocalDate.parse(s);
YearMonth m(String s) => YearMonth.parse(s);

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  group('LocalDate / YearMonth', () {
    test('ayrıştırma ve biçim', () {
      expect(d('2026-12-25').long, '25 Aralık 2026, Cuma');
      expect(d('2026-12-05').short, '05.12.2026');
      expect(d('2026-12-05').dayMonth, '5 Aralık');
      expect(m('2026-12').label, 'Aralık 2026');
      expect(m('2026-12').shortLabel, 'Ara');
      expect(m('2026-12').name, 'Aralık');
      expect(() => d('2026-02-30'), throwsFormatException);
      expect(() => d('x'), throwsFormatException);
      expect(() => m('2026-13'), throwsFormatException);
    });
    test('aritmetik', () {
      expect(d('2026-12-31').addDays(1), d('2027-01-01'));
      expect(d('2026-03-28').daysUntil(d('2026-03-30')), 2);
      expect(m('2026-12').addMonths(1), m('2027-01'));
      expect(m('2026-01').addMonths(-1), m('2025-12'));
      expect(m('2025-11').monthsUntil(m('2026-02')), 3);
      expect(m('2028-02').lengthInDays, 29);
      expect(m('2026-02').clampDay(31), d('2026-02-28'));
      expect(m('2026-02').firstDay < m('2026-02').lastDay, isTrue);
      expect(d('2026-01-02') >= d('2026-01-02'), isTrue);
      expect(d('2026-01-02') > d('2026-01-01'), isTrue);
      expect(m('2026-02') > m('2026-01') && m('2026-02') >= m('2026-02'), isTrue);
      expect(m('2026-01') < m('2026-02') && m('2026-01') <= m('2026-02'), isTrue);
      expect({d('2026-01-01'), d('2026-01-01')}.length, 1);
      expect({m('2026-01'), m('2026-01')}.length, 1);
      expect('${d('2026-01-01')} ${m('2026-01')}', '2026-01-01 2026-01');
      expect(d('2026-01-05').toDateTime(10, 30), DateTime(2026, 1, 5, 10, 30));
      expect(LocalDate.fromDateTime(DateTime(2026, 1, 5, 23, 59)), d('2026-01-05'));
      expect(d('2026-12-25').weekday, 5);
    });
  });

  group('Ekstre (US-07)', () {
    const c = StatementCycle(statementDay: 10);
    test('11 Mayıs → 10 Haziran ekstresi, son ödeme 20 Haziran', () {
      final s = c.statementMonthOf(d('2026-05-11'));
      expect(s, m('2026-06'));
      expect(c.closingDate(s), d('2026-06-10'));
      expect(c.dueDate(s), d('2026-06-20'));
    });
    test('kesim günü dâhil / hariç', () {
      expect(c.statementMonthOf(d('2026-05-10')), m('2026-05'));
      const ex = StatementCycle(statementDay: 10, cutoffInclusive: false);
      expect(ex.statementMonthOf(d('2026-05-10')), m('2026-06'));
      expect(ex.statementMonthOf(d('2026-05-09')), m('2026-05'));
    });
    test('31 kesim, kısa aylar ve yıl dönümü', () {
      const e = StatementCycle(statementDay: 31);
      expect(e.closingDate(m('2026-02')), d('2026-02-28'));
      expect(e.closingDate(m('2028-02')), d('2028-02-29'));
      expect(e.statementMonthOf(d('2026-02-28')), m('2026-02'));
      expect(e.statementMonthOf(d('2026-03-01')), m('2026-03'));
      expect(c.statementMonthOf(d('2026-12-11')), m('2027-01'));
    });
    test('sabit son ödeme günü', () {
      const a = StatementCycle(statementDay: 10, dueDay: 20);
      expect(a.dueDate(m('2026-05')), d('2026-05-20'));
      const b = StatementCycle(statementDay: 25, dueDay: 5);
      expect(b.dueDate(m('2026-12')), d('2027-01-05'));
      const e = StatementCycle(statementDay: 20, dueDay: 31);
      expect(e.dueDate(m('2026-02')), d('2026-02-28'));
      const f = StatementCycle(statementDay: 31, dueDay: 31);
      expect(f.dueDate(m('2026-02')), d('2026-03-31'));
    });
    test('son kesilen ekstre', () {
      expect(c.lastClosed(d('2026-05-10')), m('2026-04'));
      expect(c.lastClosed(d('2026-05-11')), m('2026-05'));
    });
  });

  group('Tekrarlama (US-05)', () {
    test('31 aylık: şubat son gün, sonra yine 31', () {
      final r = Recurrence(frequency: Frequency.monthly, start: d('2026-01-31'));
      expect(r.occurrences(until: d('2026-04-30')).toList(),
          [d('2026-01-31'), d('2026-02-28'), d('2026-03-31'), d('2026-04-30')]);
    });
    test('after hariç, until dâhil; interval ve bitiş', () {
      final r = Recurrence(
          frequency: Frequency.weekly, start: d('2026-01-05'), interval: 2, end: d('2026-02-10'));
      expect(r.occurrences(after: d('2026-01-05'), until: d('2026-12-31')).toList(),
          [d('2026-01-19'), d('2026-02-02')]);
      expect(r.nextAfter(d('2026-02-02')), isNull);
      expect(r.nextAfter(d('2026-01-05')), d('2026-01-19'));
    });
    test('byMonthDay başlangıçtan önceyse sonraki ay', () {
      final r = Recurrence(
          frequency: Frequency.monthly, start: d('2026-01-20'), byMonthDay: 5);
      expect(r.nextAfter(d('2026-01-19')), d('2026-02-05'));
      expect(r.occurrences(until: d('2026-02-28')).toList(), [d('2026-02-05')]);
    });
    test('günlük ve artık yıl', () {
      expect(Recurrence(frequency: Frequency.daily, start: d('2026-01-01'))
          .occurrences(until: d('2026-01-03')).length, 3);
      final y = Recurrence(frequency: Frequency.yearly, start: d('2028-02-29'));
      expect(y.occurrences(until: d('2032-12-31')).map((e) => e.iso),
          ['2028-02-29', '2029-02-28', '2030-02-28', '2031-02-28', '2032-02-29']);
    });
  });
}
