import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../app/widgets/common.dart';
import 'publisher.dart';

/// Gizlilik politikası ve KVKK aydınlatma metni (§9.2, §9.3). Metin uygulamanın
/// gerçek davranışını anlatır; izin, SDK ya da saklama biçimi değişirse güncellenmelidir.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final body = context.text.bodyLarge;
    List<Widget> section(String title, String text) => [
          const SizedBox(height: Gap.lg),
          Semantics(header: true, child: Text(title, style: context.text.titleMedium)),
          const SizedBox(height: Gap.xs),
          Text(text, style: body),
        ];
    Widget part(String title) => Padding(
          padding: const EdgeInsets.only(top: Gap.xl),
          child: Semantics(
              header: true, child: Text(title, style: context.text.headlineSmall)),
        );
    return Scaffold(
      appBar: AppBar(title: Text(l.privTitle)),
      body: SelectionArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xxl + MediaQuery.paddingOf(context).bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                        header: true,
                        child: Text(l.privSummaryTitle, style: context.text.titleMedium)),
                    const SizedBox(height: Gap.xs),
                    Text(l.privSummary, style: body),
                  ],
                ),
              ),
              part(l.privPolicy),
              ...section(l.privDataTitle, l.privDataBody),
              ...section(l.privStorageTitle, l.privStorageBody),
              ...section(l.privBackupTitle, l.privBackupBody),
              ...section(l.privPermissionsTitle, l.privPermissionsBody),
              ...section(l.privDeleteTitle, l.privDeleteBody),
              const SizedBox(height: Gap.xl),
              const Divider(),
              part(l.privKvkk),
              ...section(l.privControllerTitle, l.privControllerBody),
              const SizedBox(height: Gap.sm),
              Text(Publisher.name, style: context.text.titleMedium),
              Text(l.privControllerContact(Publisher.email), style: body),
              ...section(l.privPurposeTitle, l.privPurposeBody),
              ...section(l.privTransferTitle, l.privTransferBody),
              ...section(l.privRightsTitle, l.privRightsBody),
              const SizedBox(height: Gap.xl),
              Text(l.privUpdated(Publisher.privacyUpdated),
                  style: context.text.bodyMedium!
                      .copyWith(color: context.colors.secondaryText)),
            ],
          ),
        ),
      ),
    );
  }
}
