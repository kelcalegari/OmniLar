import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/domain/value_objects/money.dart';
import 'package:omni_lar/features/finance/domain/entities/payment_method.dart';
import 'package:omni_lar/features/reconciliation/domain/entities/imported_statement_line.dart';
import 'package:omni_lar/features/reconciliation/domain/repositories/import_repository.dart';
import 'package:omni_lar/features/reconciliation/domain/services/import_session.dart';

const _inter = PaymentMethod(
  id: 'inter',
  name: 'Inter Credito',
  type: PaymentMethodType.card,
  closingDay: 5,
  dueDay: 12,
);

ImportedStatementLine _line(String id, int day, int cents, String description) => ImportedStatementLine(
  id: id,
  date: DateTime(2026, 11, day),
  description: description,
  amount: Money(cents),
  signature: '2026-11-$day|$cents|${description.toLowerCase()}#1',
);

void main() {
  // A prévia de 04/12 trouxe estas compras, com o texto do app do banco
  final previa = PriorInvoiceImport(
    batchId: 'previa',
    fileName: 'print inter.png',
    createdAt: DateTime(2026, 12, 4),
    lines: [
      (date: DateTime(2026, 11, 12), cents: 6000, isRefund: false), // TIM
      (date: DateTime(2026, 11, 26), cents: 560, isRefund: false), // Koch
      (date: DateTime(2026, 11, 26), cents: 560, isRefund: false), // Koch
      (date: DateTime(2026, 11, 24), cents: 490, isRefund: false), // 99, lido errado
    ],
  );

  // A fatura fechada (PDF) escreve as mesmas compras de outro jeito
  final lines = [
    _line('tim', 12, 6000, 'TIM*Tim'),
    _line('koch1', 26, 560, 'KOCH HIPERMERCADO S/A'),
    _line('koch2', 26, 560, 'KOCH HIPERMERCADO S/A'),
    _line('koch3', 26, 560, 'KOCH HIPERMERCADO S/A'),
    _line('99', 24, 480, '99*'),
  ];

  ImportSession session() =>
      ImportSession.start(source: _inter, fileName: 'fatura.pdf', lines: lines, payerMemberId: 'kelvynn');

  test('compra que a prévia da mesma fatura já trouxe fica como já importada', () {
    final s = session().withPriorImports([previa]);

    expect(s.statusOf(lines[0]), LineStatus.alreadyImported);
    expect(s.statusOf(lines[1]), LineStatus.alreadyImported);
    expect(s.statusOf(lines[2]), LineStatus.alreadyImported);
    // Três Koch iguais no arquivo, duas na prévia: a terceira é nova
    expect(s.statusOf(lines[3]), isNot(LineStatus.alreadyImported));
    // Valor diferente não casa: fica para o usuário conferir
    expect(s.statusOf(lines[4]), isNot(LineStatus.alreadyImported));
    expect(s.sameAsPriorImportCount, 3);
  });

  test('sem importação anterior da fatura, nada muda', () {
    final s = session();
    expect(s.sameAsPriorImportCount, 0);
    expect(s.statusOf(lines[0]), isNot(LineStatus.alreadyImported));
  });

  test('o usuário pode mandar lançar de novo', () {
    final s = session().withPriorImports([previa]).withForcedLine('tim');
    expect(s.statusOf(lines[0]), isNot(LineStatus.alreadyImported));
    expect(s.sameAsPriorImportCount, 2);
  });
}
