import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/date/local_date.dart';
import '../../data/db/database.dart';
import '../../data/repositories/models.dart';

/// Kartın bir ekstre dönemindeki hareketleri.
final statementTxProvider = StreamProvider.autoDispose
    .family<List<TxView>, ({String accountId, YearMonth month})>((ref, a) =>
        ref.watch(transactionRepoProvider).watchStatement(a.accountId, a.month));

/// Karttaki, bitmemiş taksit planları ve kalan taksitleri.
final activePlansProvider = StreamProvider.autoDispose
    .family<List<(InstallmentPlan, List<Tx>)>, String>(
        (ref, id) => ref.watch(transactionRepoProvider).watchActivePlans(id));

/// Dönemin borçlandıran hareketleri; `StatementInfo.charges` ile aynı kural: ileri
/// tarihli tek çekimler henüz borç değildir, iadeler ödeme gibi sayılır.
int statementCharges(List<TxView> list) => list
    .where((v) =>
        v.tx.kind != TxKind.income && (v.tx.status == TxStatus.posted || v.isInstallment))
    .fold(0, (sum, v) => sum + v.tx.amount);
