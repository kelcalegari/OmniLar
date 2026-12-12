import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/errors/failures.dart';
import 'package:omni_lar/core/domain/value_objects/money.dart';
import 'package:omni_lar/features/p2p/data/datasources/mock_p2p_datasource.dart';
import 'package:omni_lar/features/p2p/domain/entities/p2p_loan.dart';

void main() {
  group('Estorno no modo demonstração', () {
    late MockP2PDataSource ds;

    setUp(() => ds = MockP2PDataSource());

    Future<P2PLoan> furadeira() async => (await ds.getLoans()).firstWhere((l) => l.id == 'loan_furadeira');

    test('pagamento estornado volta a parcela para aberto e fica no histórico', () async {
      final before = await furadeira();
      final inst = before.installments.first;
      await ds.payInstallment(inst.id, inst.amount);
      expect((await furadeira()).status, LoanStatus.paid);

      final records = await ds.getLoanPayments('loan_furadeira');
      expect(records.single.canReverse, isTrue);

      await ds.reversePayment(records.single.paymentId!);

      final after = await furadeira();
      expect(after.status, LoanStatus.active);
      expect(after.installments.first.paidAmount, const Money.zero());
      expect(after.installments.first.paidAt, isNull);
      final history = await ds.getLoanPayments('loan_furadeira');
      expect(history.single.reversed, isTrue);
      expect(history.single.canReverse, isFalse);
    });

    test('estorno parcial mantém o que já tinha sido pago antes', () async {
      final inst = (await furadeira()).installments.first;
      await ds.payInstallment(inst.id, const Money(10000));
      await ds.payInstallment(inst.id, const Money(5000));
      final latest = (await ds.getLoanPayments('loan_furadeira')).first;
      await ds.reversePayment(latest.paymentId!);
      expect((await furadeira()).installments.first.paidAmount, const Money(10000));
    });

    test('não estorna duas vezes nem o pagamento do fechamento', () async {
      final inst = (await furadeira()).installments.first;
      await ds.payInstallment(inst.id, const Money(1000));
      final id = (await ds.getLoanPayments('loan_furadeira')).single.paymentId!;
      await ds.reversePayment(id);
      expect(() => ds.reversePayment(id), throwsA(isA<ServerFailure>()));

      await ds.payInstallmentFromClosing(inst.id, inst.remainingAmount);
      final closing = (await ds.getLoanPayments('loan_furadeira')).first;
      expect(closing.isFromCycleClosing, isTrue);
      expect(closing.canReverse, isFalse);
      expect(() => ds.reversePayment(closing.paymentId!), throwsA(isA<ServerFailure>()));
    });
  });
}
