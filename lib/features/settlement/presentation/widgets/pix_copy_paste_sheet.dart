import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../../../../core/domain/value_objects/money.dart';
import '../../../../core/utils/clipboard_helper.dart';
import '../../domain/services/pix_br_code.dart';

/// Pix copia-e-cola e QR de uma transferência do fechamento.
///
/// Tudo é gerado no aparelho a partir da chave já cadastrada: nenhum banco,
/// gateway ou taxa no meio. Quem paga escaneia o QR ou cola o código no app
/// do próprio banco, que abre o Pix com chave e valor preenchidos.
class PixCopyPasteSheet extends StatelessWidget {
  final String payload;
  final String receiverName;
  final String pixKey;
  final Money amount;

  const PixCopyPasteSheet({
    super.key,
    required this.payload,
    required this.receiverName,
    required this.pixKey,
    required this.amount,
  });

  /// Abre a folha; devolve sem fazer nada se a chave não gerar um payload válido.
  static Future<void> show(
    BuildContext context, {
    required String pixKey,
    required String receiverName,
    required Money amount,
  }) {
    final String payload;
    try {
      payload = PixBrCode.build(
        pixKey: pixKey,
        amountCents: amount.cents,
        merchantName: receiverName,
      );
    } on ArgumentError {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível gerar o Pix com essa chave. Copie a chave e pague pelo app do banco.'),
        ),
      );
      return Future.value();
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PixCopyPasteSheet(
        payload: payload,
        receiverName: receiverName,
        pixKey: pixKey,
        amount: amount,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Pix para $receiverName',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  amount.formatted,
                  key: const Key('pix_sheet_amount'),
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    // QR sempre preto no branco, também no tema escuro
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: PixQrCode(data: payload, size: 220),
                ),
                const SizedBox(height: 12),
                Text(
                  'Escaneie no app do banco ou use o copia-e-cola. '
                  'Chave: $pixKey',
                  style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.withValues(alpha: 0.3)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(
                    payload,
                    key: const Key('pix_sheet_payload'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('pix_sheet_copy'),
                    onPressed: () => copyWithFeedback(
                      context,
                      payload,
                      onCopied: const SnackBar(content: Text('Pix copia-e-cola copiado.')),
                    ),
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copiar código Pix'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// QR code desenhado com o pacote `qr` (Dart puro), sem plugin nativo.
class PixQrCode extends StatelessWidget {
  final String data;
  final double size;

  const PixQrCode({super.key, required this.data, this.size = 200});

  @override
  Widget build(BuildContext context) {
    final image = QrImage(
      QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M),
    );
    return Semantics(
      label: 'QR code do Pix',
      child: CustomPaint(
        size: Size.square(size),
        painter: _QrPainter(image),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrImage image;

  _QrPainter(this.image);

  @override
  void paint(Canvas canvas, Size size) {
    final count = image.moduleCount;
    final cell = size.width / count;
    final paint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (var y = 0; y < count; y++) {
      for (var x = 0; x < count; x++) {
        if (image.isDark(y, x)) {
          // +0.5 evita frestas entre módulos vizinhos no arredondamento
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + 0.5, cell + 0.5), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.image != image;
}
