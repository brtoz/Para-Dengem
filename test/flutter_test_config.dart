import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Golden görüntüler okunur olsun diye Flutter SDK'sındaki Roboto ve ikon yazı
/// tiplerini yükler; tarih biçimlerini hazırlar.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await initializeDateFormatting('tr_TR');
  // .../bin/cache/artifacts/engine/linux-x64/flutter_tester
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final fonts = '${artifacts.path}/material_fonts';
  Future<ByteData> font(String name) async =>
      ByteData.sublistView(await File('$fonts/$name').readAsBytes());

  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    roboto.addFont(font('Roboto-$w.ttf'));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(font('MaterialIcons-Regular.otf'))).load();
  await testMain();
}
