import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/entities/support_models.dart';

/// Escolhe um print de tela para anexar ao chamado.
///
/// No Android e no iPhone usa a galeria (com redução para até 1920 px, o que
/// deixa o arquivo leve). No computador e no navegador abre o seletor de
/// arquivos de imagem.
class SupportImagePicker {
  const SupportImagePicker();

  static String _typeFor(String name, String? mime) {
    if (mime != null && mime.startsWith('image/')) {
      return switch (mime) {
        'image/png' => 'image/png',
        'image/webp' => 'image/webp',
        _ => 'image/jpeg',
      };
    }
    final lower = name.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  /// Nulo se a pessoa desistiu. Lança [SupportImageTooLarge] acima de 5 MB.
  Future<SupportImage?> pick() async {
    final isPhone =
        !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
    if (isPhone) {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (file == null) return null;
      final bytes = await file.readAsBytes();
      return _checked(SupportImage(bytes: bytes, contentType: _typeFor(file.name, file.mimeType), name: file.name));
    }
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['png', 'jpg', 'jpeg', 'webp']);
    if (files.isEmpty) return null;
    final file = files.first;
    final bytes = await file.readAsBytes();
    return _checked(SupportImage(bytes: bytes, contentType: _typeFor(file.name, null), name: file.name));
  }

  SupportImage _checked(SupportImage image) {
    if (image.bytes.length > SupportImage.maxBytes) throw const SupportImageTooLarge();
    return image;
  }
}

class SupportImageTooLarge implements Exception {
  const SupportImageTooLarge();

  @override
  String toString() => 'A imagem passa de 5 MB. Recorte o print ou escolha outra.';
}
