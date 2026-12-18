import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/domain/value_objects/money.dart';
import 'package:omni_lar/features/settlement/domain/services/pix_br_code.dart';
import 'package:omni_lar/features/settlement/presentation/widgets/pix_copy_paste_sheet.dart';

void main() {
  Widget host(void Function(BuildContext) onTap) => MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => onTap(context),
              child: const Text('abrir'),
            ),
          ),
        ),
      );

  testWidgets('mostra QR, valor e o copia-e-cola com CRC válido', (tester) async {
    await tester.pumpWidget(host((context) => PixCopyPasteSheet.show(
          context,
          pixKey: 'cris@banco.com',
          receiverName: 'Cris',
          amount: const Money(5000),
        )));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Pix para Cris'), findsOneWidget);
    expect(find.byType(PixQrCode), findsOneWidget);
    expect(find.byKey(const Key('pix_sheet_copy')), findsOneWidget);

    final payload = tester
        .widget<SelectableText>(find.byKey(const Key('pix_sheet_payload')))
        .data!;
    expect(payload, contains('br.gov.bcb.pix'));
    expect(payload, contains('cris@banco.com'));
    expect(payload, contains('540550.00'));
    expect(PixBrCode.hasValidCrc(payload), isTrue);
  });

  testWidgets('chave vazia avisa em vez de abrir um QR inválido', (tester) async {
    await tester.pumpWidget(host((context) => PixCopyPasteSheet.show(
          context,
          pixKey: '  ',
          receiverName: 'Cris',
          amount: const Money(5000),
        )));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.byType(PixQrCode), findsNothing);
    expect(find.textContaining('Não foi possível gerar o Pix'), findsOneWidget);
  });
}
