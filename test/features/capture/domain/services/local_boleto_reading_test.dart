import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/services/ai_config_service.dart';
import 'package:omni_lar/features/capture/domain/entities/capture_proposal.dart';
import 'package:omni_lar/features/capture/domain/services/boleto_code.dart';
import 'package:omni_lar/features/capture/domain/services/capture_service.dart';
import 'package:omni_lar/features/capture/domain/services/pdf_text.dart';
import 'package:pdf/widgets.dart' as pw;

String _bankBarcode({String factor = '1368', String value = '0000021540'}) {
  const free = '0000000123456789012345678';
  final withoutDigit = '0019$factor$value$free';
  final digit = BoletoCodeReader.bankGeneralDigit(withoutDigit);
  return '${withoutDigit.substring(0, 4)}$digit${withoutDigit.substring(4)}';
}

String _utilityBarcode({String value = '00000015090'}) {
  final withoutDigit = '836${value}00482'.padRight(43, '0');
  final digit = BoletoCodeReader.mod10(withoutDigit);
  return '${withoutDigit.substring(0, 3)}$digit${withoutDigit.substring(3)}';
}

Future<Uint8List> _pdfWith(String text) async {
  final doc = pw.Document(); // compressão ligada por padrão
  doc.addPage(pw.Page(build: (_) => pw.Column(children: [
        pw.Text('Banco do Brasil - Ficha de compensação'),
        pw.Text(text),
        pw.Text('Pagável em qualquer banco até o vencimento'),
      ])));
  return doc.save();
}

void main() {
  group('Boleto achado no texto, sem IA', () {
    test('linha digitável do boleto bancário formatada', () {
      final line = BoletoCodeReader.read(_bankBarcode()).digitableLine;
      final proposal = CaptureService.findBoletoInText('Linha digitável: $line\nVencimento 25/02/2026')!;

      expect(proposal.documentType, DocumentType.boleto);
      expect(proposal.totalAmount.cents, 21540);
      expect(proposal.dueDate, DateTime(2026, 2, 25));
    });

    test('conta de consumo (48 dígitos, com hífens) também é reconhecida', () {
      final line = BoletoCodeReader.read(_utilityBarcode()).digitableLine;
      expect(BoletoCodeReader.digitsOf(line), hasLength(48));

      final proposal = CaptureService.findBoletoInText('Conta de energia\n$line')!;
      expect(proposal.totalAmount.cents, 15090);
      expect(proposal.title, isNot('Boleto Bancário'));
    });

    test('sequência de dígitos que não confere não vira boleto', () {
      expect(CaptureService.findBoletoInText('Pedido ${'1' * 47}'), isNull);
    });
  });

  group('Texto de PDF no aparelho', () {
    test('acha a linha digitável dentro do PDF comprimido', () async {
      final line = BoletoCodeReader.read(_bankBarcode()).digitableLine;
      final bytes = await _pdfWith(line);

      // Os bytes crus não trazem o texto: está comprimido
      expect(String.fromCharCodes(bytes).contains(line), isFalse);
      expect(PdfText.looksLikePdf(bytes), isTrue);
      expect(BoletoCodeReader.digitsOf(PdfText.extract(bytes)), contains(BoletoCodeReader.digitsOf(line)));

      final proposal = CaptureService.localBoletoFromFile(bytes, fileName: 'boleto.pdf')!;
      expect(proposal.totalAmount.cents, 21540);
    });

    test('PDF de condomínio ganha o título de taxa de condomínio', () async {
      final bytes = await _pdfWith(BoletoCodeReader.read(_bankBarcode()).digitableLine);
      final proposal = CaptureService.localBoletoFromFile(bytes, fileName: 'condominio_dez.pdf')!;
      expect(proposal.title, 'Taxa de Condomínio');
    });

    test('PDF sem boleto não inventa nada', () async {
      final bytes = await _pdfWith('Extrato de dezembro, saldo R\$ 1.234,56');
      expect(CaptureService.localBoletoFromFile(bytes, fileName: 'extrato.pdf'), isNull);
    });
  });

  group('Sem IA disponível, o boleto lido no aparelho vale', () {
    test('sem conexão com o servidor, o boleto do PDF vira a proposta', () async {
      final bytes = await _pdfWith(BoletoCodeReader.read(_bankBarcode()).digitableLine);
      // Sem cliente do Supabase nos testes: a IA não roda e o código local resolve
      final proposal = await CaptureService(aiConfigService: _NoAiConfig()).processDocumentFile(
        bytes: bytes,
        fileName: 'boleto.pdf',
        mimeType: 'application/pdf',
      );
      expect(proposal.totalAmount.cents, 21540);
      expect(proposal.rawCode, isNotNull);
    });
  });
}

class _NoAiConfig extends Fake implements AiConfigService {}
