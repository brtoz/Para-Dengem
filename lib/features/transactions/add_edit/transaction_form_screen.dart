import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/providers.dart';
import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../app/widgets/amount.dart';
import '../../../app/widgets/common.dart';
import '../../../core/date/local_date.dart';
import '../../../core/money/money.dart';
import '../../../data/db/database.dart';
import '../../../data/repositories/account_repo.dart';
import '../../../data/repositories/models.dart';
import 'category_grid.dart';
import 'form_fields.dart';
import 'repeat_section.dart';
import 'slip_sheet.dart';

class TransactionFormScreen extends ConsumerStatefulWidget {
  const TransactionFormScreen({super.key, this.editId, this.initialKind, this.accountId, this.toAccountId, this.amount, this.copyOf});
  final String? editId;
  final TxKind? initialKind;
  final String? accountId;
  final String? toAccountId;

  /// Kuruş.
  final int? amount;
  final String? copyOf;

  @override
  ConsumerState<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends ConsumerState<TransactionFormScreen> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _amountFocus = FocusNode();
  final _scroll = ScrollController();

  late Future<void> _loading = _load();
  bool _notFound = false;

  /// Düzenlenen kayıt; yeni işlemde `null`.
  TxView? _original;
  TxKind _kind = TxKind.expense;
  final Map<CategoryKind, String> _category = {};
  Map<CategoryKind, String> _leadCategory = const {};
  String? _accountId;
  String? _toAccountId;
  late LocalDate _date;
  int _installments = 1;
  RepeatValue? _repeat;

  bool _amountTouched = false;
  bool _busy = false;
  Object? _baseline;

  bool get _editing => widget.editId != null;

  /// Kullanıcının değiştirebildiği her şey; çıkış uyarısı bununla karar verir.
  Object get _snapshot => (
        _amount.text,
        _note.text,
        _kind,
        _category[CategoryKind.expense],
        _category[CategoryKind.income],
        _accountId,
        _toAccountId,
        _date,
        _installments,
        _repeat,
      );

  bool get _dirty => _baseline != null && _baseline != _snapshot;

  int get _kurus => Money.parse(_amount.text) ?? 0;

  CategoryKind? get _categoryKind => switch (_kind) {
        TxKind.expense => CategoryKind.expense,
        TxKind.income => CategoryKind.income,
        TxKind.transfer => null,
      };

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _amountFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(transactionRepoProvider);
    _date = ref.read(todayProvider);
    for (final k in CategoryKind.values) {
      _category[k] = await repo.lastUsedCategoryId(k);
    }
    var lastAccount = await repo.lastUsedAccountId();
    if (!_editing && widget.toAccountId != null && lastAccount != null) {
      // Kart borcu başka bir kartla ödenmez; kaynak olarak banka ya da nakit önerilir.
      final last = await ref.read(accountRepoProvider).balanceOf(lastAccount);
      if (last?.isCard ?? true) lastAccount = null;
    }

    final sourceId = widget.editId ?? widget.copyOf;
    final source = sourceId == null ? null : await repo.watchById(sourceId).first;
    if (_editing && source == null) {
      _notFound = true;
      return;
    }
    if (source != null) _fill(source);

    _kind = widget.initialKind ?? _kind;
    _toAccountId = widget.toAccountId ?? _toAccountId;
    _accountId = widget.accountId ?? _accountId ?? lastAccount;
    if (!_editing && widget.accountId == null && _accountId == _toAccountId) {
      _accountId = null; // Karta ödemede kaynak kartın kendisi olamaz.
    }
    if (widget.amount case final a? when a > 0) _amount.text = amountFieldText(a);
    _leadCategory = {..._category};
    _baseline = _snapshot;
  }

  void _fill(TxView v) {
    final plan = v.plan;
    _kind = v.tx.kind;
    _amount.text = amountFieldText(plan?.totalAmount ?? v.tx.amount);
    _note.text = plan?.note ?? v.tx.note;
    _installments = plan?.count ?? 1;
    _accountId = v.account.id;
    _toAccountId = v.toAccount?.id;
    if (v.category case final c? when _editing || !c.isArchived) _category[c.kind] = c.id;
    if (_editing) {
      _original = v;
      _date = plan?.purchaseDate ?? v.tx.occurredOn;
    }
  }

  void _retry() => setState(() => _loading = _load());

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return FutureBuilder(
      future: _loading,
      builder: (context, load) {
        final ready = load.connectionState == ConnectionState.done && !load.hasError && !_notFound;
        final accounts = ref.watch(allBalancesProvider);
        final categories = _categoryKind == null
            ? const AsyncData(<Category>[])
            : ref.watch(allCategoriesProvider(_categoryKind!));
        final Widget body;
        Widget? bar;
        if (_notFound) {
          body = EmptyState(message: l.errNotFound);
        } else if (load.hasError) {
          body = EmptyState(
              message: l.commonLoadError, actionLabel: l.txFormRetry, onAction: _retry);
        } else if (!ready || !accounts.hasValue || !categories.hasValue) {
          body = AsyncView(
              value: accounts.hasError ? accounts : categories.hasError ? categories : const AsyncLoading<Object>(),
              builder: (_, _) => const SizedBox());
        } else {
          final kept = {_original?.account.id, _original?.toAccount?.id};
          final m = _Model(
            this,
            [
              for (final b in accounts.requireValue)
                if (!b.account.isArchived || kept.contains(b.account.id)) b,
            ],
            categories.requireValue,
          );
          if (m.accounts.isEmpty) {
            body = EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              message: l.txFormNoAccounts,
              actionLabel: l.txFormAddAccount,
              onAction: () => context.push(Routes.accountNew()),
            );
          } else {
            body = _form(context, m);
            bar = _bottomBar(context, m);
          }
        }
        return PopScope(
          canPop: !_dirty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmDiscard();
          },
          child: Scaffold(
            appBar: AppBar(title: Text(_editing ? l.txFormTitleEdit : l.txFormTitleNew)),
            body: body,
            bottomNavigationBar: bar,
          ),
        );
      },
    );
  }

  Future<void> _confirmDiscard() async {
    if (_busy) return;
    final l = context.l10n;
    final leave = await confirm(context,
        title: l.txFormDiscardTitle,
        message: l.txFormDiscardMessage,
        confirmLabel: l.txFormDiscard);
    if (leave && mounted) context.pop();
  }

  // ------------------------------------------------------------------- gövde

  Widget _form(BuildContext context, _Model m) {
    final l = context.l10n;
    final today = ref.watch(todayProvider);
    final kind = _categoryKind;
    final empty = _kurus == 0;
    const gap = SizedBox(height: Gap.lg);
    return SingleChildScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segments(
            options: [
              (TxKind.expense, l.commonExpense),
              (TxKind.income, l.commonIncome),
              (TxKind.transfer, l.commonTransfer),
            ],
            selected: _kind,
            onChanged: (k) => setState(() => _kind = k),
          ),
          gap,
          if (_original?.isInstallment ?? false) ...[NoticeCard(l.txFormPlanNotice), gap],
          if (_original?.tx.status == TxStatus.pending) ...[NoticeCard(l.txFormPendingNotice), gap],
          AmountField(
            controller: _amount,
            focusNode: _amountFocus,
            label: l.commonAmount,
            large: true,
            autofocus: _amount.text.isEmpty,
            // Boşluk, ilk rakamda alttaki alanların kaymasını önler.
            helperText: empty ? l.errAmountRequired : ' ',
            errorText: empty && _amountTouched ? l.errAmountRequired : null,
            onChanged: (_) => setState(() => _amountTouched = true),
          ),
          if (!_editing && _kind == TxKind.expense)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _fillFromSlip,
                icon: const Icon(Icons.content_paste),
                label: Text(l.slipOpen),
              ),
            ),
          SizedBox(height: kind != null ? Gap.sm : Gap.lg),
          if (kind != null) ...[
            Text(l.commonCategory, style: context.text.titleSmall),
            const SizedBox(height: Gap.sm),
            CategoryGrid(
              key: ValueKey(kind),
              categories: [
                for (final c in m.categories)
                  if (!c.isArchived || c.id == _leadCategory[kind]) c,
              ],
              leadId: _leadCategory[kind],
              selectedId: _category[kind],
              onSelected: (id) => setState(() => _category[kind] = id),
            ),
            const SizedBox(height: Gap.xl),
            AccountPickerField(
              label: l.commonAccount,
              accounts: m.accounts,
              selected: m.source,
              onChanged: (id) => setState(() => _accountId = id),
            ),
            gap,
            if (m.isCardExpense) ...[..._cardFields(context, m), gap],
          ] else if (m.canTransfer) ...[
            AccountPickerField(
              label: l.txFormFrom,
              accounts: m.accounts,
              selected: m.source,
              onChanged: (id) => setState(() => _accountId = id),
            ),
            gap,
            AccountPickerField(
              label: l.txFormTo,
              accounts: m.accounts,
              selected: m.target,
              errorText: m.sameAccount ? l.errSameAccount : null,
              onChanged: (id) => setState(() => _toAccountId = id),
            ),
            gap,
          ] else ...[
            NoticeCard(l.txFormTransferNeedsTwo,
                actionLabel: l.txFormAddAccount,
                onAction: () => context.push(Routes.accountNew())),
            gap,
          ],
          DateChips(
              value: _date, today: today, onChanged: (d) => setState(() => _date = d)),
          gap,
          TextField(
            controller: _note,
            decoration: InputDecoration(labelText: l.commonNote),
            textCapitalization: TextCapitalization.sentences,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            inputFormatters: [LengthLimitingTextInputFormatter(200)],
            onChanged: (_) => setState(() {}),
          ),
          if (!_editing) ...[
            gap,
            RepeatSection(
              value: _repeat,
              start: _date,
              today: today,
              blockedText: m.installments > 1 ? l.errInstallmentWithRecurring : null,
              onChanged: (v) => setState(() {
                _repeat = v;
                // Karta dönülürse gizli kalmış taksit sayısı iki seçimi de kilitlerdi.
                if (v != null) _installments = 1;
              }),
            ),
            if (isLargeText(context)) ...[
              gap,
              OutlinedButton(
                  onPressed: _action(m, another: true), child: Text(l.txFormSaveAndNew)),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _fillFromSlip() async {
    final slip = await showSlipSheet(context);
    if (slip == null || !mounted) return;
    setState(() {
      _amount.text = amountFieldText(slip.kurus);
      _amountTouched = true;
      _date = slip.date ?? _date;
    });
    showMessage(context, context.l10n.slipApplied);
  }

  List<Widget> _cardFields(BuildContext context, _Model m) {
    final l = context.l10n;
    final card = m.source!.card;
    if (card == null) {
      return [
        NoticeCard(l.errCardSettingsMissing,
            actionLabel: l.txFormCardSettings,
            onAction: () => context.push(Routes.accountEdit(m.source!.account.id))),
      ];
    }
    final n = m.installments;
    final month = cycleOf(card).statementMonthOf(_date).label;
    final recurring = _repeat != null || _original?.tx.recurringRuleId != null;
    String label(int count) => count == 1 ? l.txFormSinglePayment : l.txFormInstallments(count);
    return [
      PickerField(
        label: l.txFormInstallment,
        errorText: m.installmentTooSmall ? l.errInstallmentAmountTooSmall : null,
        onTap: recurring
            ? null
            : () async {
                final v = await pickFromSheet<int>(
                  context,
                  title: l.txFormInstallment,
                  options: [for (var i = 1; i <= 36; i++) i],
                  selected: n,
                  titleOf: (_, i) => Text(label(i)),
                );
                if (v != null) setState(() => _installments = v);
              },
        child: Text(label(n), style: context.text.bodyLarge),
      ),
      const SizedBox(height: Gap.sm),
      Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (recurring)
                Text(l.errInstallmentWithRecurring, style: context.text.bodyMedium),
              if (n > 1 && _kurus >= n) Text(_planText(context), style: context.text.titleSmall),
              Text(n > 1 ? l.txFormFirstStatement(month) : l.txFormStatement(month),
                  style: context.text.bodyMedium!.copyWith(color: context.colors.secondaryText)),
            ],
          ),
        ),
      ),
    ];
  }

  String _planText(BuildContext context) {
    final l = context.l10n;
    final parts = Money.splitInstallments(_kurus, _installments);
    final first = Money.format(parts.first), rest = Money.format(parts.last);
    final extra = parts.where((p) => p != parts.last).length;
    return switch (extra) {
      0 => l.txFormPlanEqual(parts.length, first),
      1 => l.txFormPlanFirst(parts.length, first, rest),
      _ => l.txFormPlanFirstMany(parts.length, extra, first, rest),
    };
  }

  /// Klavyenin üstünde kalan eylemler. Büyük yazıda yer kaplamaması için ikincil
  /// eylem formun sonuna taşınır.
  Widget _bottomBar(BuildContext context, _Model m) {
    final l = context.l10n;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: context.colors.divider))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.sm),
            child: Row(
              children: [
                if (!_editing && !isLargeText(context)) ...[
                  Expanded(
                    child: OutlinedButton(
                        onPressed: _action(m, another: true), child: Text(l.txFormSaveAndNew)),
                  ),
                  const SizedBox(width: Gap.md),
                ],
                Expanded(
                  child: FilledButton(onPressed: _action(m), child: Text(l.commonSave)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------- kayıt

  VoidCallback? _action(_Model m, {bool another = false}) =>
      _busy || !m.valid ? null : () => _save(m.draft, another: another);

  Future<void> _save(TxDraft draft, {required bool another}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final l = context.l10n;
    final oldId = widget.editId;
    final repeat = oldId == null ? _repeat : null;
    var savedId = oldId;
    var ok = false;
    try {
      ok = await guardDomain(context, () async {
        if (repeat != null) {
          await ref.read(recurringRepoProvider).add(RuleDraft(
                template: draft,
                frequency: repeat.frequency,
                interval: repeat.interval,
                endOn: repeat.endOn,
                mode: repeat.mode,
              ));
        } else {
          final repo = ref.read(transactionRepoProvider);
          savedId = oldId == null ? await repo.add(draft) : await repo.update(oldId, draft);
        }
      });
    } on Exception {
      if (mounted) showMessage(context, l.txFormSaveFailed);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) return;

    if (another) {
      _startNext();
      showMessage(context, l.txFormSavedNext);
      return;
    }
    showMessage(
        context,
        oldId != null
            ? l.txFormUpdated
            : repeat != null
                ? l.txFormRuleSaved
                : l.txFormSaved);
    final router = GoRouter.of(context);
    router.pop();
    // Taksit planı yeniden oluşturulunca eski kimlik silinir; alttaki detay yenisine geçer.
    if (oldId != null &&
        savedId != oldId &&
        router.routerDelegate.currentConfiguration.last.matchedLocation == Routes.tx(oldId)) {
      router.pushReplacement<void>(Routes.tx(savedId!)).ignore();
    }
  }

  void _startNext() {
    setState(() {
      _amount.clear();
      _note.clear();
      _amountTouched = false;
      _installments = 1;
      _repeat = null;
      _baseline = _snapshot;
    });
    _scroll.jumpTo(0);
    _amountFocus.requestFocus();
  }
}

/// Form durumu ile güncel hesap/kategori listelerinden türeyen seçimler.
class _Model {
  _Model(this._s, this.accounts, this.categories);
  final _TransactionFormScreenState _s;

  /// Açık hesaplar ve düzenlenen kaydın (arşivli olabilen) hesapları.
  final List<AccountBalance> accounts;
  final List<Category> categories;

  bool get _transfer => _s._kind == TxKind.transfer;
  bool get canTransfer => accounts.length > 1;

  AccountBalance? _find(String? id) => accounts.where((b) => b.account.id == id).firstOrNull;

  late final AccountBalance? source = _find(_s._accountId) ?? _fallbackSource();

  AccountBalance? _fallbackSource() {
    final others = accounts.where((b) => b.account.id != _s._toAccountId);
    return others.where((b) => !b.isCard).firstOrNull ?? others.firstOrNull ?? accounts.firstOrNull;
  }

  /// Tek aday varsa kendiliğinden seçilir; birden çoksa kullanıcı seçer.
  late final AccountBalance? target = _find(_s._toAccountId) ?? _onlyOther();

  AccountBalance? _onlyOther() {
    final others = accounts.where((b) => b.account.id != source?.account.id).toList();
    return others.length == 1 ? others.single : null;
  }

  bool get sameAccount => _transfer && target != null && target!.account.id == source?.account.id;
  bool get isCardExpense => _s._kind == TxKind.expense && (source?.isCard ?? false);

  int get installments => isCardExpense && source!.card != null ? _s._installments : 1;
  bool get installmentTooSmall => installments > 1 && _s._kurus > 0 && _s._kurus < installments;

  bool get valid {
    final repeat = _s._repeat;
    return _s._kurus > 0 &&
        source != null &&
        (_transfer
            ? canTransfer && target != null && !sameAccount
            : categories.any((c) => c.id == _s._category[_s._categoryKind])) &&
        !installmentTooSmall &&
        (repeat?.endOn == null || repeat!.endOn! >= _s._date);
  }

  TxDraft get draft => TxDraft(
        kind: _s._kind,
        amount: _s._kurus,
        accountId: source!.account.id,
        toAccountId: _transfer ? target!.account.id : null,
        categoryId: _transfer ? null : _s._category[_s._categoryKind],
        date: _s._date,
        note: _s._note.text,
        installments: installments,
      );
}
