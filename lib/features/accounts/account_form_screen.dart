import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/icons.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../core/date/statement_cycle.dart';
import '../../core/money/money.dart';
import '../../data/db/database.dart';
import '../../data/repositories/account_repo.dart';
import '../../data/repositories/models.dart';
import '../../l10n/app_localizations.dart';
import 'account_widgets.dart';

/// Hesap silindiyse `true` ile kapanır; açan ekran da kapanabilsin diye.
class AccountFormScreen extends ConsumerStatefulWidget {
  const AccountFormScreen({super.key, this.editId, this.initialType});
  final String? editId;
  final AccountType? initialType;

  @override
  ConsumerState<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends ConsumerState<AccountFormScreen> {
  /// İlk okunan hâl tutulur; akış yenilenince kullanıcının girdikleri ezilmez.
  AccountBalance? _existing;

  @override
  Widget build(BuildContext context) {
    final id = widget.editId;
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(id == null ? l.accNewTitle : l.accEditTitle)),
      body: id == null
          ? _AccountForm(initialType: widget.initialType)
          : AsyncView(
              value: ref.watch(allBalancesProvider),
              builder: (context, list) {
                final existing =
                    _existing ??= list.where((b) => b.account.id == id).firstOrNull;
                return existing == null
                    ? EmptyState(message: l.errNotFound)
                    : _AccountForm(existing: existing);
              },
            ),
    );
  }
}

const _typeStyle = {
  AccountType.cash: ('wallet', 'teal'),
  AccountType.bank: ('bank', 'blue'),
  AccountType.creditCard: ('card', 'violet'),
  AccountType.savings: ('savings', 'green'),
};

class _AccountForm extends ConsumerStatefulWidget {
  const _AccountForm({this.existing, this.initialType});
  final AccountBalance? existing;
  final AccountType? initialType;

  @override
  ConsumerState<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends ConsumerState<_AccountForm> {
  late final Account? _account = widget.existing?.account;
  late final CardSettings? _settings = widget.existing?.card;

  late AccountType _type = _account?.type ?? widget.initialType ?? AccountType.bank;
  late String? _icon = _account?.icon;
  late String? _color = _account?.color;
  late bool _negative = !_isCard && (_account?.openingBalance ?? 0) < 0;
  late bool _fixedDue = _settings?.dueDay != null;
  late bool _cutoffInclusive = _settings?.cutoffInclusive ?? true;

  late final _name = TextEditingController(text: _account?.name);
  late final _opening =
      TextEditingController(text: amountFieldText(_account?.openingBalance ?? 0));
  late final _statementDay = TextEditingController(text: _settings?.statementDay.toString());
  late final _dueOffset = TextEditingController(text: '${_settings?.dueOffsetDays ?? 10}');
  late final _dueDay = TextEditingController(text: _settings?.dueDay?.toString());
  late final _limit = TextEditingController(text: amountFieldText(_settings?.creditLimit ?? 0));

  final _nameFocus = FocusNode();
  final _openingFocus = FocusNode();
  final _statementDayFocus = FocusNode();
  final _dueFocus = FocusNode();
  final _limitFocus = FocusNode();

  bool _submitted = false;
  bool _busy = false;
  late final Object _baseline;

  Object get _snapshot => (
        _name.text,
        _opening.text,
        _statementDay.text,
        _dueOffset.text,
        _dueDay.text,
        _limit.text,
        _type,
        _icon,
        _color,
        _negative,
        _fixedDue,
        _cutoffInclusive,
      );

  @override
  void initState() {
    super.initState();
    _baseline = _snapshot;
  }

  bool get _isCard => _type == AccountType.creditCard;

  @override
  void dispose() {
    for (final c in [_name, _opening, _statementDay, _dueOffset, _dueDay, _limit]) {
      c.dispose();
    }
    for (final f in [_nameFocus, _openingFocus, _statementDayFocus, _dueFocus, _limitFocus]) {
      f.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------ okuma/denetim

  static int? _amount(TextEditingController c) => c.text.trim().isEmpty ? 0 : Money.parse(c.text);

  static int? _between(TextEditingController c, int min, int max) {
    final n = int.tryParse(c.text);
    return n != null && n >= min && n <= max ? n : null;
  }

  /// Alan görünen karakteri, veritabanı kod birimini sayar; emojide ikisi ayrışır.
  bool get _nameTooLong => _name.text.trim().length > 60;

  int? get _day => _between(_statementDay, 1, 31);
  int? get _due => _fixedDue ? _between(_dueDay, 1, 31) : _between(_dueOffset, 1, 60);

  /// Kesim ve son ödeme günü geçerliyse girilen takvim.
  CardDraft? get _card {
    final day = _day, due = _due;
    if (day == null || due == null) return null;
    final limit = _amount(_limit) ?? 0;
    return CardDraft(
      statementDay: day,
      // Sabit gün seçiliyken gizli kalan alan geçersiz olabilir.
      dueOffsetDays: _fixedDue ? _between(_dueOffset, 1, 60) ?? 10 : due,
      dueDay: _fixedDue ? due : null,
      creditLimit: limit == 0 ? null : limit,
      cutoffInclusive: _cutoffInclusive,
    );
  }

  FocusNode? _firstInvalid() {
    if (_name.text.trim().isEmpty || _nameTooLong) return _nameFocus;
    if (_amount(_opening) == null) return _openingFocus;
    if (!_isCard) return null;
    if (_day == null) return _statementDayFocus;
    if (_due == null) return _dueFocus;
    if (_amount(_limit) == null) return _limitFocus;
    return null;
  }

  bool _statementChanged(CardDraft c) {
    final s = _settings;
    return s == null ||
        s.statementDay != c.statementDay ||
        s.dueDay != c.dueDay ||
        (c.dueDay == null && s.dueOffsetDays != c.dueOffsetDays) ||
        s.cutoffInclusive != c.cutoffInclusive;
  }

  // ------------------------------------------------------------------ eylemler

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await guardDomain(context, action);
    } finally {
      // Kapanan formda düğme kapalı kalır; çıkış canlandırmasında ikinci kayıt oluşmasın.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    final invalid = _firstInvalid();
    if (invalid != null) {
      invalid.requestFocus();
      return;
    }
    await _run(() async {
      final repo = ref.read(accountRepoProvider);
      final id = _account?.id;
      final card = _isCard ? _card : null;
      if (id != null &&
          card != null &&
          _statementChanged(card) &&
          await repo.hasTransactions(id)) {
        if (!mounted) return;
        final l = context.l10n;
        final ok = await confirm(context,
            title: l.accRecalcTitle,
            message: l.accRecalcMessage,
            confirmLabel: l.accRecalcConfirm);
        if (!ok) return;
      }
      final amount = _amount(_opening)!;
      final opening = _isCard || _negative ? -amount : amount;
      final (icon, color) = _typeStyle[_type]!;
      if (id == null) {
        await repo.create(
            name: _name.text,
            type: _type,
            openingBalance: opening,
            color: _color ?? color,
            icon: _icon ?? icon,
            card: card);
      } else {
        await repo.update(id,
            name: _name.text,
            openingBalance: opening,
            color: _color ?? color,
            icon: _icon ?? icon,
            card: card);
      }
      if (mounted) context.pop();
    });
  }

  Future<void> _archive({required String title, required String message}) async {
    final l = context.l10n;
    if (!await confirm(context,
        title: title, message: message, confirmLabel: l.commonArchive)) {
      return;
    }
    await ref.read(accountRepoProvider).setArchived(_account!.id, true);
    if (!mounted) return;
    showMessage(context, l.accArchived);
    context.pop();
  }

  Future<void> _unarchive() async {
    await ref.read(accountRepoProvider).setArchived(_account!.id, false);
    if (!mounted) return;
    showMessage(context, context.l10n.accUnarchived);
    context.pop();
  }

  /// İşlemi olan hesapta silme yerine arşivleme önerilir (US-03).
  Future<void> _delete() async {
    final l = context.l10n;
    final repo = ref.read(accountRepoProvider);
    if (await repo.hasTransactions(_account!.id)) {
      if (mounted) await _archive(title: l.accHasTxTitle, message: l.accHasTxMessage);
      return;
    }
    if (!mounted ||
        !await confirm(context,
            title: l.accDeleteTitle,
            message: l.accDeleteMessage,
            confirmLabel: l.commonDelete,
            destructive: true)) {
      return;
    }
    await repo.delete(_account.id);
    if (!mounted) return;
    showMessage(context, l.accDeleted);
    context.pop(true);
  }

  // -------------------------------------------------------------------- arayüz

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = _account;
    final (icon, color) = _typeStyle[_type]!;
    const gap = SizedBox(height: Gap.lg);
    return DiscardGuard(
      dirty: () => _baseline != _snapshot,
      busy: _busy,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (a == null) ...[
                _Label(l.accType),
                Wrap(
                  spacing: Gap.sm,
                  runSpacing: isLargeText(context) ? Gap.sm : 0,
                  children: [
                    for (final t in AccountType.values)
                      ChoiceChip(
                        label: Text(accountTypeLabel(l, t)),
                        selected: _type == t,
                        onSelected: (_) => setState(() => _type = t),
                      ),
                  ],
                ),
                gap,
              ],
              TextField(
                controller: _name,
                focusNode: _nameFocus,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                inputFormatters: [LengthLimitingTextInputFormatter(60)],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: l.accName,
                  errorText: _nameTooLong
                      ? l.accNameTooLong
                      : _submitted && _name.text.trim().isEmpty
                          ? l.accNameRequired
                          : null,
                  helperText: a == null
                      ? null
                      : '${l.accType}: ${accountTypeLabel(l, _type)}. ${l.accTypeFixed}',
                ),
              ),
              gap,
              AmountField(
                controller: _opening,
                focusNode: _openingFocus,
                label: _isCard ? l.accOpeningDebt : l.accOpeningBalance,
                helperText: a != null
                    ? l.accOpeningEditHelp
                    : _isCard
                        ? l.accOpeningDebtHelp
                        : l.accOpeningHelp,
                errorText: _submitted && _amount(_opening) == null ? l.accAmountInvalid : null,
                onChanged: (_) => setState(() {}),
              ),
              if (!_isCard)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.accNegative),
                  subtitle: Text(l.accNegativeHelp),
                  value: _negative,
                  onChanged: (v) => setState(() => _negative = v),
                ),
              if (_isCard) ..._cardFields(l),
              const SizedBox(height: Gap.sm),
              _Label(l.accColor),
              _ColorPicker(
                value: _color ?? color,
                onChanged: (v) => setState(() => _color = v),
              ),
              gap,
              _Label(l.accIcon),
              _IconPicker(
                value: _icon ?? icon,
                onChanged: (v) => setState(() => _icon = v),
              ),
              const SizedBox(height: Gap.xl),
              FilledButton(onPressed: _busy ? null : _save, child: Text(l.commonSave)),
              if (a != null) ...[
                const SizedBox(height: Gap.sm),
                if (a.isArchived)
                  TextButton(
                    onPressed: _busy ? null : () => _run(_unarchive),
                    child: Text(l.commonUnarchive),
                  )
                else ...[
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() =>
                            _archive(title: l.accArchiveTitle, message: l.accArchiveMessage)),
                    child: Text(l.commonArchive),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: context.scheme.error),
                    onPressed: _busy ? null : () => _run(_delete),
                    child: Text(l.accDelete),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _cardFields(L10n l) {
    final draft = _card;
    final cycle = draft == null
        ? null
        : StatementCycle(
            statementDay: draft.statementDay,
            dueOffsetDays: draft.dueOffsetDays,
            dueDay: draft.dueDay,
            cutoffInclusive: draft.cutoffInclusive);
    final month = cycle?.statementMonthOf(ref.watch(todayProvider));
    return [
      SectionHeader(l.accStatementSection),
      const SizedBox(height: Gap.sm),
      _NumberField(
        controller: _statementDay,
        focusNode: _statementDayFocus,
        label: l.accStatementDay,
        helperText: l.accStatementDayHelp,
        errorText: _submitted && _day == null ? l.accDayInvalid : null,
        onChanged: () => setState(() {}),
      ),
      const SizedBox(height: Gap.lg),
      _Label(l.accDueSection),
      Wrap(
        spacing: Gap.sm,
        runSpacing: isLargeText(context) ? Gap.sm : 0,
        children: [
          for (final (fixed, label) in [(false, l.accDueAfter), (true, l.accDueFixed)])
            ChoiceChip(
              label: Text(label),
              selected: _fixedDue == fixed,
              onSelected: (_) => setState(() => _fixedDue = fixed),
            ),
        ],
      ),
      const SizedBox(height: Gap.lg),
      _NumberField(
        key: ValueKey(_fixedDue),
        controller: _fixedDue ? _dueDay : _dueOffset,
        focusNode: _dueFocus,
        label: _fixedDue ? l.accDueDay : l.accDueOffset,
        helperText: _fixedDue ? l.accDueDayHelp : l.accDueOffsetHelp,
        errorText: _submitted && _due == null
            ? (_fixedDue ? l.accDayInvalid : l.accDueOffsetInvalid)
            : null,
        onChanged: () => setState(() {}),
      ),
      if (month != null) ...[
        const SizedBox(height: Gap.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.event_outlined, size: 20, color: context.colors.secondaryText),
            const SizedBox(width: Gap.sm),
            Expanded(
              child: Text(
                l.accCyclePreview(
                    cycle!.closingDate(month).dayMonth, cycle.dueDate(month).dayMonth),
                style: context.text.titleSmall,
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: Gap.xl),
      AmountField(
        controller: _limit,
        focusNode: _limitFocus,
        label: l.accLimit,
        errorText: _submitted && _amount(_limit) == null ? l.accAmountInvalid : null,
        onChanged: (_) => setState(() {}),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l.accCutoffInclusive),
        subtitle: Text(l.accCutoffInclusiveHelp),
        value: _cutoffInclusive,
        onChanged: (v) => setState(() => _cutoffInclusive = v),
      ),
    ];
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Gap.xs),
        child: Text(text, style: context.text.titleSmall),
      );
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.helperText,
    required this.errorText,
    required this.onChanged,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;
  final String helperText;
  final String? errorText;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        focusNode: focusNode,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(2),
        ],
        onChanged: (_) => onChanged(),
        decoration:
            InputDecoration(labelText: label, helperText: helperText, errorText: errorText),
      );
}

class _ColorPicker extends StatelessWidget {
  const _ColorPicker({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  static String _name(L10n l, String key) => switch (key) {
        'blue' => l.accColorBlue,
        'teal' => l.accColorTeal,
        'amber' => l.accColorAmber,
        'pink' => l.accColorPink,
        'violet' => l.accColorViolet,
        'green' => l.accColorGreen,
        _ => l.accColorSlate,
      };

  @override
  Widget build(BuildContext context) => Wrap(
        children: [
          for (final e in context.colors.palette.entries)
            _Choice(
              label: _name(context.l10n, e.key),
              selected: e.key == value,
              onTap: () => onChanged(e.key),
              child: DecoratedBox(
                decoration: BoxDecoration(color: e.value, shape: BoxShape.circle),
                child: SizedBox.square(
                  dimension: 40,
                  child: e.key == value
                      ? Icon(Icons.check, size: 20, color: context.scheme.surface)
                      : null,
                ),
              ),
            ),
        ],
      );
}

class _IconPicker extends StatelessWidget {
  const _IconPicker({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  static String _name(L10n l, String key) => switch (key) {
        'wallet' => l.accIconWallet,
        'bank' => l.accIconBank,
        'card' => l.accIconCard,
        _ => l.accIconSavings,
      };

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: Gap.sm,
        runSpacing: Gap.sm,
        children: [
          for (final e in AppIcons.account.entries)
            _Choice(
              label: _name(context.l10n, e.key),
              selected: e.key == value,
              onTap: () => onChanged(e.key),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: e.key == value ? context.scheme.primaryContainer : null,
                  borderRadius: BorderRadius.circular(Radii.chip),
                  border: Border.all(
                    color: e.key == value ? context.scheme.primary : context.colors.inputBorder,
                    width: e.key == value ? 2 : 1,
                  ),
                ),
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(e.value,
                      size: 24,
                      color: e.key == value
                          ? context.scheme.primary
                          : context.colors.secondaryText),
                ),
              ),
            ),
        ],
      );
}

/// 48 dp dokunma alanlı, adı ekran okuyucuya bildirilen seçenek.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        inMutuallyExclusiveGroup: true,
        selected: selected,
        label: label,
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: InkResponse(
            onTap: onTap,
            radius: 24,
            child: SizedBox.square(dimension: 48, child: Center(child: child)),
          ),
        ),
      );
}
