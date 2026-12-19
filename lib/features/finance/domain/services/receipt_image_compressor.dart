import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Foto já reduzida para subir como comprovante.
class CompressedReceiptImage {
  final Uint8List bytes;
  final String contentType;
  final String extension;

  const CompressedReceiptImage({required this.bytes, required this.contentType, required this.extension});
}

/// Reduz fotos de comprovante antes de subir para o armazenamento.
///
/// Uma foto de celular chega com 1 a 4 MB; com o lado maior em [maxSide] px e
/// JPEG [quality] fica em torno de 200 a 400 KB e continua legível (valor,
/// data e CNPJ). Isso corta armazenamento e tráfego do Supabase por 3 a 4.
///
/// PDF, WebP, GIF e imagens que já são pequenas passam como vieram. Se a imagem não
/// puder ser lida ou a versão nova não ficar menor, vale a original.
class ReceiptImageCompressor {
  ReceiptImageCompressor._();

  static const int maxSide = 1600;
  static const int quality = 75;

  /// Abaixo disso não vale gastar processamento.
  static const int minBytesToCompress = 300 * 1024;

  /// Só JPEG e PNG: usar os decodificadores desses dois (e não o
  /// `decodeImage`, que embute todos os formatos do pacote) mantém o APK
  /// abaixo do limite de 50 MB do armazenamento do Supabase.
  static bool shouldTry(Uint8List bytes, String contentType) =>
      bytes.length >= minBytesToCompress && (contentType == 'image/jpeg' || contentType == 'image/png');

  /// Versão reduzida, ou null quando a original deve subir como está.
  static Future<CompressedReceiptImage?> compress(Uint8List bytes, String contentType) async {
    if (!shouldTry(bytes, contentType)) return null;
    try {
      // Fora da thread da tela no celular; na web roda na mesma
      final out = await compute(_encode, bytes);
      if (out == null || out.length >= bytes.length) return null;
      return CompressedReceiptImage(bytes: out, contentType: 'image/jpeg', extension: 'jpg');
    } catch (_) {
      return null;
    }
  }

  /// Decodifica, endireita pela orientação da câmera (EXIF), reduz e grava em JPEG.
  @visibleForTesting
  static Uint8List? encodeSync(Uint8List bytes) => _encode(bytes);

  static Uint8List? _encode(Uint8List bytes) {
    final jpeg = img.JpegDecoder();
    final decoded = jpeg.isValidFile(bytes) ? jpeg.decode(bytes) : img.PngDecoder().decode(bytes);
    if (decoded == null) return null;
    var image = img.bakeOrientation(decoded);
    final longest = image.width > image.height ? image.width : image.height;
    if (longest > maxSide) {
      image = image.width >= image.height
          ? img.copyResize(image, width: maxSide, interpolation: img.Interpolation.average)
          : img.copyResize(image, height: maxSide, interpolation: img.Interpolation.average);
    }
    // PNG com transparência vira fundo branco, não preto
    if (image.hasAlpha) {
      final background = img.Image(width: image.width, height: image.height)..clear(img.ColorRgb8(255, 255, 255));
      image = img.compositeImage(background, image);
    }
    return img.encodeJpg(image, quality: quality);
  }
}
