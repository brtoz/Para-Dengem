import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../app/widgets/common.dart';
import '../../../core/date/local_date.dart';
import '../../../core/date/recurrence.dart';
import '../../../data/db/tables.dart';
import 'form_fields.dart';

typedef RepeatValue = ({Frequency frequency, int interval, LocalDate? endOn, RecurringMode mode});

const RepeatValue defaultRepeat =
    (frequency: Frequency.monthly, interval: 1, endOn: null, mode: RecurringMode.auto);

/// Yeni işlemi tekrarlayan kurala çeviren seçenekler (US-05).
class RepeatSection extends StatelessWidget {
  const RepeatSection({
    super.key,
    required this.value,
    required this.start,
    required this.today,
    required this.blockedText,
    required this.onChanged,
  });

  /// `null`: tekrar kapalı.
  final RepeatValue? value;
  final LocalDate start;
  final LocalDate today;

  /// Doluysa tekrar açılamaz; nedeni gösterilir.
  final String? blockedText;
  final ValueChanged<RepeatValue?> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final v = value;
    return SectionCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            title: Text(l.txFormRepeat),
            subtitle: Text(blockedText ?? l.txFormRepeatHint),
            value: v != null,
            onChanged: blockedText != null
                ? null
                : (on) {
                    FocusScope.of(context).unfocus();
                    onChanged(on ? defaultRepeat : null);
                  },
          ),
          if (v != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.lg),
              child: _options(context, v),
            ),
        ],
      ),
    );
  }

  Widget _options(BuildContext context, RepeatValue v) {
    final l = context.l10n;
    void set({Frequency? frequency, int? interval, RecurringMode? mode}) => onChanged((
          frequency: frequency ?? v.frequency,
          interval: interval ?? v.interval,
          endOn: v.endOn,
          mode: mode ?? v.mode,
        ));
    void setEnd(LocalDate? d) =>
        onChanged((frequency: v.frequency, interval: v.interval, endOn: d, mode: v.mode));

    final invalidEnd = v.endOn != null && v.endOn! < start;
    final schedule = Recurrence(
        frequency: v.frequency, start: start, interval: v.interval, end: v.endOn);
    final generated = schedule.occurrences(until: today).length;
    final next = schedule.nextAfter(today);
    final secondary = context.text.bodyMedium!.copyWith(color: context.colors.secondaryText);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.txFormFrequency, style: context.text.titleSmall),
        const SizedBox(height: Gap.xs),
        Wrap(
          spacing: Gap.sm,
          runSpacing: Gap.xs,
          children: [
            for (final (f, label) in [
              (Frequency.daily, l.txFormDaily),
              (Frequency.weekly, l.txFormWeekly),
              (Frequency.monthly, l.txFormMonthly),
              (Frequency.yearly, l.txFormYearly),
            ])
              ChoiceChip(
                label: Text(label),
                showCheckmark: false,
                selected: v.frequency == f,
                onSelected: (_) => set(frequency: f),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                    switch (v.frequency) {
                      Frequency.daily => l.txFormEveryDays(v.interval),
                      Frequency.weekly => l.txFormEveryWeeks(v.interval),
                      Frequency.monthly => l.txFormEveryMonths(v.interval),
                      Frequency.yearly => l.txFormEveryYears(v.interval),
                    },
                    style: context.text.bodyLarge),
              ),
            ),
            IconButton(
              tooltip: l.txFormIntervalLess,
              icon: const Icon(Icons.remove),
              onPressed: v.interval > 1 ? () => set(interval: v.interval - 1) : null,
            ),
            IconButton(
              tooltip: l.txFormIntervalMore,
              icon: const Icon(Icons.add),
              onPressed: v.interval < 99 ? () => set(interval: v.interval + 1) : null,
            ),
          ],
        ),
        const SizedBox(height: Gap.sm),
        Text(l.txFormEnd, style: context.text.titleSmall),
        const SizedBox(height: Gap.xs),
        Wrap(
          spacing: Gap.sm,
          runSpacing: Gap.xs,
          children: [
            ChoiceChip(
              label: Text(l.txFormNoEnd),
              showCheckmark: false,
              selected: v.endOn == null,
              onSelected: (_) => setEnd(null),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.calendar_today_outlined),
              label: Text(v.endOn?.short ?? l.txFormPickEnd),
              showCheckmark: false,
              selected: v.endOn != null,
              onSelected: (_) async {
                FocusScope.of(context).unfocus();
                final d = await pickDate(context, initial: v.endOn ?? start, first: start);
                if (d != null) setEnd(d);
              },
            ),
          ],
        ),
        if (invalidEnd)
          Text(l.errInvalidRange,
              style: context.text.bodyMedium!.copyWith(color: context.scheme.error)),
        const SizedBox(height: Gap.sm),
        Text(l.txFormMode, style: context.text.titleSmall),
        const SizedBox(height: Gap.sm),
        SizedBox(
          width: double.infinity,
          child: Segments(
            options: [
              (RecurringMode.auto, l.txFormAuto),
              (RecurringMode.confirm, l.txFormConfirm),
            ],
            selected: v.mode,
            onChanged: (m) => set(mode: m),
          ),
        ),
        if (!invalidEnd && (generated > 1 || next != null)) ...[
          const SizedBox(height: Gap.md),
          if (generated > 1) Text(l.txFormBackfill(generated), style: secondary),
          if (next != null) Text(l.txFormNextDate(next.long), style: secondary),
        ],
      ],
    );
  }
}
