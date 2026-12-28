import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../core/date/local_date.dart';
import '../../core/date/recurrence.dart';
import '../../core/money/money.dart';
import '../../data/db/database.dart';
import '../../data/repositories/models.dart';
import 'form_fields.dart';
import 'recurring_text.dart';

class RecurringFormScreen extends ConsumerWidget {
  const RecurringFormScreen({super.key, this.editId});
  final String? editId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(editId == null ? l.recNewTitle : l.recEditTitle)),
      body: SafeArea(
        top: false,
        child: AsyncView(
          value: ref.watch(allBalancesProvider),
          builder: (context, balances) {
            final accounts = [for (final b in balances) b.account];
            if (editId == null) {
              return accounts.any((a) => !a.isArchived)
                  ? _RuleForm(accounts: accounts)
                  : EmptyState(
                      icon: Icons.account_balance_wallet_outlined,
                      message: l.recNeedAccount,
                      actionLabel: l.recAddAccount,
                      onAction: () => context.push(Routes.accountNew()),
                    );
            }
            return AsyncView(
              value: ref.watch(rulesProvider),
              builder: (context, rules) {
                final rule = rules.where((r) => r.rule.id == editId).firstOrNull?.rule;
                return rule == null
                    ? EmptyState(message: l.errNotFound, icon: AppIcons.warning)
                    : _RuleForm(accounts: accounts, rule: rule);
              },
            );
          },
        ),
      ),
    );
  }
}

class _RuleForm extends ConsumerStatefulWidget {
  const _RuleForm({required this.accounts, this.rule});

  /// Arşivlenenler dâhil.
  final List<Account> accounts;
  final RecurringRule? rule;

  @override
  ConsumerState<_RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends ConsumerState<_RuleForm> {
  late final RecurringRule? _rule = widget.rule;
  late final _amount = TextEditingController(text: amountFieldText(_rule?.amount ?? 0));
  late final _note = TextEditingController(text: _rule?.note);
  late final _interval = TextEditingController(text: '${_rule?.interval ?? 1}');

  late TxKind _kind = _rule?.templateKind ?? TxKind.expense;
  late String? _from = _rule?.accountId ?? _open.first.id;
  late String? _to = _rule?.toAccountId ?? _open.elementAtOrNull(1)?.id;

  /// Tür değişip geri dönülünce seçim kaybolmasın diye tür başına tutulur.
  late final Map<TxKind, String> _categories = {
    if (_rule?.categoryId != null) _rule!.templateKind: _rule.categoryId!,
  };
  late LocalDate _start = _rule?.startOn ?? ref.read(todayProvider);
  late LocalDate? _end = _rule?.endOn;
  late Frequency _frequency = _rule?.frequency ?? Frequency.monthly;

  /// Kullanıcı seçene kadar boştur ve başlangıcın gününü izler.
  late int? _monthDay = _rule?.byMonthDay;
  late RecurringMode _mode = _rule?.mode ?? RecurringMode.auto;
  bool _amountTouched = false;
  bool _busy = false;
  late final Object _baseline;

  Object get _snapshot => (
        _amount.text,
        _note.text,
        _interval.text,
        _kind,
        _from,
        _to,
        _categories[TxKind.expense],
        _categories[TxKind.income],
        _start,
        _end,
        _frequency,
        _monthDay,
        _mode,
      );

  @override
  void initState() {
    super.initState();
    _baseline = _snapshot;
  }

  Iterable<Account> get _open => widget.accounts.where((a) => !a.isArchived);

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _interval.dispose();
    super.dispose();
  }

  int get _kurus => Money.parse(_amount.text) ?? 0;
  int get _step => int.tryParse(_interval.text) ?? 0;
  bool get _transfer => _kind == TxKind.transfer;
  bool get _sameAccount => _transfer && _from == _to;
  bool get _badRange => _end != null && _end! < _start;

  Recurrence get _recurrence => Recurrence(
        frequency: _frequency,
        start: _start,
        interval: _step,
        byMonthDay: _frequency == Frequency.monthly ? _monthDay ?? _start.day : null,
        end: _end,
      );

  /// Kaydetmeyi engelleyen ilk eksik; yoksa `null`.
  String? get _problem {
    final l = context.l10n;
    if (_kurus == 0) return l.errAmountRequired;
    if (_transfer) {
      if (_sameAccount) return l.errSameAccount;
      if (_to == null) return _open.length < 2 ? l.recNeedTwoAccounts : l.recPickAccount;
    } else if (_categories[_kind] == null) {
      return l.recPickCategory;
    }
    if (_step < 1) return l.recIntervalInvalid;
    if (_badRange) return l.errInvalidRange;
    if (_rule == null && _recurrence.nextAfter(_start.addDays(-1)) == null) {
      return l.recNoOccurrence;
    }
    return null;
  }

  Future<void> _save() async {
    final l = context.l10n;
    final repo = ref.read(recurringRepoProvider);
    final schedule = _recurrence;
    final draft = RuleDraft(
      template: TxDraft(
        kind: _kind,
        amount: _kurus,
        accountId: _from!,
        toAccountId: _transfer ? _to : null,
        categoryId: _transfer ? null : _categories[_kind],
        date: _start,
        note: _note.text,
      ),
      frequency: _frequency,
      interval: _step,
      byMonthDay: schedule.byMonthDay,
      endOn: _end,
      mode: _mode,
    );
    setState(() => _busy = true);
    try {
      if (_rule == null) {
        final due = schedule.occurrences(until: ref.read(todayProvider)).length;
        if (due > 1 &&
            !await confirm(context,
                title: l.recPastTitle(due),
                message: l.recPastMessage,
                confirmLabel: l.commonSave)) {
          return;
        }
        if (!mounted) return;
      }
      final ok = await guardDomain(
          context, () => _rule == null ? repo.add(draft) : repo.update(_rule.id, draft));
      if (!ok || !mounted) return;
      showMessage(context, l.recSaved);
      context.pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickStart() async {
    final d = await pickDate(context, initial: _start);
    if (d != null && mounted) setState(() => _start = d);
  }

  Future<void> _pickEnd() async {
    final d = await pickDate(context, initial: _end ?? _start, first: _start);
    if (d != null && mounted) setState(() => _end = d);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final problem = _problem;
    const gap = SizedBox(height: Gap.lg);

    final interval = TextField(
      controller: _interval,
      onChanged: (_) => setState(() {}),
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(2),
      ],
      decoration: InputDecoration(
        labelText: switch (_frequency) {
          Frequency.daily => l.recIntervalDays,
          Frequency.weekly => l.recIntervalWeeks,
          Frequency.monthly => l.recIntervalMonths,
          Frequency.yearly => l.recIntervalYears,
        },
        errorText: _step < 1 ? l.recIntervalInvalid : null,
      ),
    );
    final monthDay = _frequency != Frequency.monthly
        ? null
        : DropdownField<int>(
            label: l.recMonthDay,
            value: _monthDay ?? _start.day,
            items: [for (var i = 1; i <= 31; i++) (i, Text('$i'))],
            onChanged: (d) => setState(() => _monthDay = d),
          );

    return DiscardGuard(
      dirty: () => _baseline != _snapshot,
      busy: _busy,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_rule != null) ...[_InfoLine(l.recEditScope), gap],
            ChoiceSegments<TxKind>(
              value: _kind,
              options: [
                (TxKind.expense, l.commonExpense),
                (TxKind.income, l.commonIncome),
                (TxKind.transfer, l.commonTransfer),
              ],
              onChanged: (k) => setState(() => _kind = k),
            ),
            gap,
            AmountField(
              controller: _amount,
              label: l.commonAmount,
              large: true,
              autofocus: _rule == null,
              errorText: _amountTouched && _kurus == 0 ? l.errAmountRequired : null,
              onChanged: (_) => setState(() => _amountTouched = true),
            ),
            gap,
            DropdownField<String>(
              label: _transfer ? l.recFromAccount : l.commonAccount,
              value: _from,
              items: _accountItems(_rule?.accountId),
              onChanged: (id) => setState(() => _from = id),
            ),
            if (_transfer) ...[
              gap,
              DropdownField<String>(
                key: const ValueKey('to'),
                label: l.recToAccount,
                value: _to,
                items: _accountItems(_rule?.toAccountId),
                errorText: _sameAccount ? l.errSameAccount : null,
                onChanged: (id) => setState(() => _to = id),
              ),
            ] else ...[
              gap,
              DropdownField<String>(
                // Seçenek listesi yerinde değişirse alanın taban çizgisi hesabı bozulur.
                key: ValueKey(_kind),
                label: l.commonCategory,
                value: _categories[_kind],
                items: _categoryItems(),
                onChanged: (id) => setState(() => _categories[_kind] = id),
              ),
            ],
            gap,
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: l.recNoteOptional),
            ),
            const SizedBox(height: Gap.sm),
            SectionHeader(l.recSchedule),
            ChoiceSegments<Frequency>(
              semanticLabel: l.recFrequency,
              value: _frequency,
              options: [
                (Frequency.daily, l.recDaily),
                (Frequency.weekly, l.recWeekly),
                (Frequency.monthly, l.recMonthly),
                (Frequency.yearly, l.recYearly),
              ],
              onChanged: (f) => setState(() => _frequency = f),
            ),
            gap,
            if (monthDay == null)
              interval
            else if (context.largeText) ...[
              interval,
              gap,
              monthDay,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: interval),
                  const SizedBox(width: Gap.md),
                  Expanded(child: monthDay),
                ],
              ),
            if (monthDay != null && (_monthDay ?? _start.day) > 28)
              Padding(
                padding: const EdgeInsets.only(top: Gap.sm),
                child: Text(l.recMonthDayHint, style: context.text.bodySmall),
              ),
            gap,
            DateField(label: l.recStart, text: _start.long, onTap: _pickStart),
            gap,
            DateField(
              label: l.recEnd,
              text: _end?.long ?? l.recNoEnd,
              onTap: _pickEnd,
              errorText: _badRange ? l.errInvalidRange : null,
              clearTooltip: l.recClearEnd,
              onClear: _end == null ? null : () => setState(() => _end = null),
            ),
            const SizedBox(height: Gap.sm),
            SectionHeader(l.recMode),
            RadioGroup<RecurringMode>(
              groupValue: _mode,
              onChanged: (m) => setState(() => _mode = m!),
              child: Column(
                children: [
                  for (final (mode, title, hint) in [
                    (RecurringMode.auto, l.recAuto, l.recAutoHint),
                    (RecurringMode.confirm, l.recConfirm, l.recConfirmHint),
                  ])
                    RadioListTile(
                      contentPadding: EdgeInsets.zero,
                      value: mode,
                      title: Text(title, style: context.text.bodyLarge),
                      subtitle: Text(hint,
                          style: context.text.bodyMedium!
                              .copyWith(color: context.colors.secondaryText)),
                    ),
                ],
              ),
            ),
            gap,
            if (_step >= 1 && !_badRange) ...[_summary(), gap],
            FilledButton(
              onPressed: problem == null && !_busy ? _save : null,
              child: Text(l.commonSave),
            ),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(top: Gap.sm),
                child: Semantics(
                  liveRegion: true,
                  child: Text(problem,
                      textAlign: TextAlign.center,
                      style: context.text.bodyMedium!
                          .copyWith(color: context.colors.secondaryText)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Kaydedince ne olacağını kaydetmeden önce söyler.
  Widget _summary() {
    final l = context.l10n;
    final today = ref.watch(todayProvider);
    final r = _recurrence;
    final lines = <String>[];
    if (_rule != null) {
      final yesterday = today.addDays(-1);
      var last = _rule.lastGeneratedOn ?? yesterday;
      final rescheduled = _start != _rule.startOn ||
          r.frequency != _rule.frequency ||
          r.interval != _rule.interval ||
          // İşlem formundan gelen kuralda gün boştur; başlangıcın günü sayılır.
          (r.byMonthDay ?? _start.day) != (_rule.byMonthDay ?? _rule.startOn.day);
      // Takvim değişince depo bugünü yeniden değerlendirir.
      if (rescheduled && last > yesterday) last = yesterday;
      final next = r.nextAfter(last);
      lines.add(_rule.isPaused
          ? l.recPausedInfo
          : next == null
              ? l.recNoOccurrence
              : l.recNext(nearDate(next, today)));
    } else {
      final due = r.occurrences(until: today).toList();
      if (due.isNotEmpty) {
        lines.add(_start == today ? l.recTodayNow : l.recPastNow(due.length));
        // Depo, başlangıç günündeki işlemi onaylı modda da gerçekleşmiş sayar.
        final pending = due.length - (due.first == _start ? 1 : 0);
        if (_mode == RecurringMode.confirm && pending > 0) lines.add(l.recPastPending(pending));
      }
      final next = r.nextAfter(today);
      if (next != null) {
        final date = nearDate(next, today);
        lines.add(due.isEmpty ? l.recFirst(date) : l.recNext(date));
      } else if (due.isEmpty) {
        lines.add(l.recNoOccurrence);
      }
    }
    return SectionCard(
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(scheduleText(l, r), style: context.text.titleMedium),
            for (final t in lines)
              Padding(
                padding: const EdgeInsets.only(top: Gap.xs),
                child: Text(t, style: context.text.bodyMedium),
              ),
          ],
        ),
      ),
    );
  }

  /// Arşivdeki hesap yalnızca kuralda zaten seçiliyse ([keep]) listelenir.
  List<(String, Widget)> _accountItems(String? keep) => [
        for (final a in widget.accounts)
          if (!a.isArchived || a.id == keep)
            (a.id, IconLabel(icon: a.icon, color: a.color, label: a.name)),
      ];

  List<(String, Widget)> _categoryItems() {
    final kind = _kind == TxKind.income ? CategoryKind.income : CategoryKind.expense;
    return [
      for (final c in ref.watch(allCategoriesProvider(kind)).value ?? const <Category>[])
        if (!c.isArchived || c.id == _rule?.categoryId)
          (c.id, IconLabel(icon: c.icon, color: c.color, label: c.name)),
    ];
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 20, color: context.colors.secondaryText),
          const SizedBox(width: Gap.sm),
          Expanded(
            child: Text(text,
                style:
                    context.text.bodyMedium!.copyWith(color: context.colors.secondaryText)),
          ),
        ],
      );
}
