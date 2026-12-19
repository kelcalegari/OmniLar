import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:omni_lar/features/finance/domain/services/receipt_image_compressor.dart';

/// Foto "de celular": grande e com ruído, para o JPEG não ficar trivial.
Uint8List _photo({int width = 3000, int height = 4000, bool png = false}) {
  final random = Random(7);
  final image = img.Image(width: width, height: height);
  for (final p in image) {
    final base = (p.x ~/ 40 + p.y ~/ 40).isEven ? 230 : 40;
    final n = random.nextInt(40);
    p.setRgb(base - n.clamp(0, base), base - n.clamp(0, base), base - n.clamp(0, base));
  }
  return png ? img.encodePng(image) : img.encodeJpg(image, quality: 98);
}

void main() {
  test('foto grande vira JPEG menor com o lado maior em 1600 px', () {
    final original = _photo();
    final out = ReceiptImageCompressor.encodeSync(original)!;
    final decoded = img.decodeJpg(out)!;
    expect(decoded.height, ReceiptImageCompressor.maxSide);
    expect(decoded.width, 1200);
    expect(out.length, lessThan(original.length ~/ 3));
  });

  test('PNG com transparência vira JPEG com fundo branco', () {
    final image = img.Image(width: 2000, height: 1000, numChannels: 4)..clear(img.ColorRgba8(0, 0, 0, 0));
    final out = ReceiptImageCompressor.encodeSync(img.encodePng(image))!;
    final pixel = img.decodeJpg(out)!.getPixel(10, 10);
    expect(pixel.r, greaterThan(240));
  });

  test('PDF, imagem pequena e arquivo ilegível passam como vieram', () async {
    final big = _photo(width: 2000, height: 2000);
    expect(await ReceiptImageCompressor.compress(big, 'application/pdf'), isNull);
    expect(await ReceiptImageCompressor.compress(big, 'image/webp'), isNull);
    expect(await ReceiptImageCompressor.compress(Uint8List(1000), 'image/jpeg'), isNull);
    expect(await ReceiptImageCompressor.compress(Uint8List(400 * 1024), 'image/jpeg'), isNull);
  });

  test('compress devolve JPEG para foto grande', () async {
    final out = await ReceiptImageCompressor.compress(_photo(width: 2400, height: 1800), 'image/jpeg');
    expect(out, isNotNull);
    expect(out!.contentType, 'image/jpeg');
    expect(out.extension, 'jpg');
  });
}
