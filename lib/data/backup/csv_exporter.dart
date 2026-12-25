import 'dart:convert';
import 'dart:typed_data';

import '../../core/money/money.dart';
import '../db/database.dart';
import '../repositories/models.dart';

/// Excel-TR uyumlu CSV: UTF-8 BOM, `;` ayırıcı, virgüllü ondalık, CRLF (US-12).
abstract final class CsvExporter {
  static const header = [
    'Tarih', 'Tür', 'Tutar', 'Kategori', 'Hesap', 'Hedef hesap',
    'Not', 'Taksit', 'Ekstre ayı', 'Durum',
  ];

  static Uint8List encode(Iterable<TxView> rows) {
    final b = StringBuffer('\uFEFF')
      ..write(header.join(';'))
      ..write('\r\n');
    for (final v in rows) {
      final t = v.tx;
      b
        ..write([
          t.occurredOn.short,
          switch (t.kind) {
            TxKind.income => 'Gelir',
            TxKind.expense => 'Gider',
            TxKind.transfer => 'Transfer',
          },
          Money.plain(t.amount),
          _text(v.category?.name ?? ''),
          _text(v.account.name),
          _text(v.toAccount?.name ?? ''),
          _text(t.note),
          // "1/12" Excel'de tarihe dönüşür.
          v.plan == null ? '' : '${t.installmentNo} / ${v.plan!.count} taksit',
          t.statementMonth?.label ?? '',
          switch (t.status) {
            TxStatus.posted => 'Gerçekleşti',
            TxStatus.planned => 'Planlandı',
            TxStatus.pending => 'Onay bekliyor',
          },
        ].join(';'))
        ..write('\r\n');
    }
    return utf8.encode(b.toString());
  }

  static String _text(String s) {
    // Formül enjeksiyonu: Excel bu karakterlerle başlayan hücreyi çalıştırır.
    final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(s) ? "'$s" : s;
    return RegExp('[;"\r\n]').hasMatch(safe) ? '"${safe.replaceAll('"', '""')}"' : safe;
  }
}
