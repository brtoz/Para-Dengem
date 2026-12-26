import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../lock/lock_controller.dart';

/// Sistem dosya seçicisi (Android'de Drive gibi bulut sağlayıcılarını da içerir).
abstract interface class FileGateway {
  /// Kullanıcı vazgeçerse `false`; yazılamazsa hata verir.
  Future<bool> save({required String name, required Uint8List bytes, required String mimeType});

  /// Kullanıcı vazgeçerse `null`.
  Future<Uint8List?> pick();
}

final fileGatewayProvider = Provider<FileGateway>((ref) => _SystemFiles(ref));

class _SystemFiles implements FileGateway {
  _SystemFiles(this._ref);
  final Ref _ref;

  /// Yanlışlıkla seçilen büyük bir video belleği doldurmasın.
  static const _maxBytes = 200 * 1024 * 1024;

  // Seçici uygulamayı arka plana atar; dönüşte gereksiz yere kilitlenmesin.
  Future<T> _external<T>(Future<T> Function() f) =>
      _ref.read(lockProvider.notifier).external(f);

  @override
  Future<bool> save(
          {required String name, required Uint8List bytes, required String mimeType}) async =>
      await _external(
          () => FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: mimeType)) !=
      null;

  @override
  Future<Uint8List?> pick() async {
    final file = await _external(FilePicker.pickFile);
    if (file == null) return null;
    try {
      // Boş liste "yedek değil" olarak reddedilir.
      if ((await file.length() ?? 0) > _maxBytes) return Uint8List(0);
      return await file.readAsBytes();
    } finally {
      // Eklenti seçilen dosyanın önbelleğe bir kopyasını bırakır.
      FilePicker.clearTemporaryFiles().ignore();
    }
  }
}
