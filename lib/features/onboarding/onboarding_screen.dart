import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../app/theme/tokens.dart';
import '../../app/widgets/amount.dart';
import '../../app/widgets/common.dart';
import '../../core/money/money.dart';
import '../../data/db/tables.dart';
import '../recovery/restore_flow.dart';

/// Üç adımlı karşılama (§5): değer önerisi, para birimi, ilk hesap.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _steps = 3;

  final _name = TextEditingController();
  final _opening = TextEditingController();
  int _step = 0;
  AccountType _type = AccountType.cash;
  bool _overdrawn = false;
  bool _saving = false;
  String? _nameError;
  String? _openingError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_name.text.isEmpty) _name.text = _defaultName(_type);
  }

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    super.dispose();
  }

  String _defaultName(AccountType t) =>
      t == AccountType.cash ? context.l10n.onbCash : context.l10n.onbBankDefaultName;

  void _go(int step) {
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
  }

  void _setType(AccountType type) => setState(() {
        // Kullanıcının kendi yazdığı ad korunur.
        final name = _name.text.trim();
        if (name.isEmpty || name == _defaultName(_type)) {
          _name.text = _defaultName(type);
          _nameError = null;
        }
        _type = type;
      });

  Future<void> _finish() async {
    if (_saving) return;
    final l = context.l10n;
    final name = _name.text.trim();
    final opening = _opening.text.trim().isEmpty ? 0 : Money.parse(_opening.text);
    setState(() {
      _nameError = name.isEmpty ? l.onbAccountNameRequired : null;
      _openingError = opening == null ? l.onbOpeningInvalid : null;
    });
    if (name.isEmpty || opening == null) return;

    setState(() => _saving = true);
    final bank = _type == AccountType.bank;
    final accounts = ref.read(accountRepoProvider);
    final settings = ref.read(settingsRepoProvider);
    try {
      // Tek işlem: yarıda kalırsa yeniden denemek ikinci bir hesap oluşturmaz.
      await ref.read(dbProvider).transaction(() async {
        await accounts.create(
          name: name,
          type: _type,
          openingBalance: bank && _overdrawn ? -opening : opening,
          color: bank ? 'blue' : 'teal',
          icon: bank ? 'bank' : 'wallet',
        );
        await settings.setOnboardingDone();
      });
      // Router, ayar değişince Özet'e yönlendirir.
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, l.onbSaveError);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _go(_step - 1);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _Progress(
                step: _step + 1,
                count: _steps,
                onBack: _step == 0 || _saving ? null : () => _go(_step - 1),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [...previous, ?current],
                  ),
                  child: SingleChildScrollView(
                    key: ValueKey(_step),
                    padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.xl, Gap.lg, Gap.lg),
                    child: switch (_step) {
                      0 => const _ValueStep(),
                      1 => const _CurrencyStep(),
                      _ => _accountStep(context),
                    },
                  ),
                ),
              ),
              if (_step == 0)
                TextButton(
                  onPressed: () => restoreFromBackup(context),
                  child: Text(l.onbRestore),
                ),
              Padding(
                padding: const EdgeInsets.all(Gap.lg),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving
                        ? null
                        : _step == _steps - 1
                            ? _finish
                            : () => _go(_step + 1),
                    child: Text(switch (_step) {
                      0 => l.onbStart,
                      1 => l.commonContinue,
                      _ => l.onbFinish,
                    }),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountStep(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepTitle(l.onbAccountTitle),
        Text(l.onbAccountText, style: _secondary(context)),
        const SizedBox(height: Gap.lg),
        Wrap(
          spacing: Gap.sm,
          runSpacing: Gap.sm,
          children: [
            for (final (type, label) in [
              (AccountType.cash, l.onbCash),
              (AccountType.bank, l.onbBank),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _type == type,
                onSelected: (_) => _setType(type),
              ),
          ],
        ),
        const SizedBox(height: Gap.lg),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          inputFormatters: [LengthLimitingTextInputFormatter(40)],
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
          decoration: InputDecoration(labelText: l.onbAccountName, errorText: _nameError),
        ),
        const SizedBox(height: Gap.lg),
        AmountField(
          controller: _opening,
          label: l.onbOpening,
          helperText: l.onbOpeningHelper,
          errorText: _openingError,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_openingError != null) setState(() => _openingError = null);
          },
        ),
        if (_type == AccountType.bank)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.onbOverdrawn),
            subtitle: Text(l.onbOverdrawnText),
            value: _overdrawn,
            onChanged: (v) => setState(() => _overdrawn = v),
          ),
      ],
    );
  }
}

TextStyle _secondary(BuildContext context) =>
    context.text.bodyLarge!.copyWith(color: context.colors.secondaryText);

class _Progress extends StatelessWidget {
  const _Progress({required this.step, required this.count, required this.onBack});
  final int step;
  final int count;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.onbStep(step, count);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Row(
        children: [
          if (step > 1)
            IconButton(
              tooltip: context.l10n.onbBack,
              icon: const Icon(Icons.arrow_back),
              onPressed: onBack,
            )
          else
            const SizedBox(width: Gap.lg),
          Expanded(
            child: ExcludeSemantics(
              child: LinearProgressIndicator(
                value: step / count,
                minHeight: Gap.xs,
                borderRadius: BorderRadius.circular(Gap.xs),
              ),
            ),
          ),
          const SizedBox(width: Gap.md),
          Semantics(
            liveRegion: true,
            child: Text(label, style: context.text.bodySmall),
          ),
          const SizedBox(width: Gap.lg),
        ],
      ),
    );
  }
}

class _StepTitle extends StatelessWidget {
  const _StepTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Gap.sm),
        child: Semantics(
            header: true, child: Text(title, style: context.text.headlineMedium)),
      );
}

class _ValueStep extends StatelessWidget {
  const _ValueStep();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StepTitle(l.onbValueTitle),
        for (final (icon, title, text) in [
          (Icons.credit_card, l.onbValueCards, l.onbValueCardsText),
          (Icons.lock_outline, l.onbValuePrivate, l.onbValuePrivateText),
          (Icons.block, l.onbValueFree, l.onbValueFreeText),
        ])
          Padding(
            padding: const EdgeInsets.only(top: Gap.xl),
            child: MergeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: context.colors.secondaryText),
                  const SizedBox(width: Gap.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: context.text.titleMedium),
                        Text(text, style: _secondary(context)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CurrencyStep extends StatelessWidget {
  const _CurrencyStep();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepTitle(l.onbCurrencyTitle),
        Text(l.onbCurrencyNote, style: _secondary(context)),
        const SizedBox(height: Gap.xl),
        Semantics(
          selected: true,
          child: SectionCard(
            child: Row(
              children: [
                Expanded(child: Text(l.onbCurrencyName, style: context.text.titleMedium)),
                const SizedBox(width: Gap.sm),
                Icon(Icons.check_circle, color: context.scheme.primary),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
