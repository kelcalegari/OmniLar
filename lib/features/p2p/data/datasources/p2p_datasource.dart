import '../../../../core/domain/value_objects/financial_cycle.dart';
import '../../domain/services/cycle_loan_settlement.dart';
import '../../domain/entities/p2p_loan.dart';
import '../../domain/entities/p2p_payment_record.dart';
import '../../../../core/domain/value_objects/money.dart';

abstract class P2PDataSource {
  Future<List<P2PLoan>> getLoans();
  Future<void> createLoan(P2PLoan loan);
  /// [vaultId]: Caixinha que recebe o pagamento de um acordo com o Lar.
  Future<void> payInstallment(String installmentId, Money amount, {String? vaultId});

  /// Abate [amount] do empréstimo, distribuindo das parcelas mais antigas para as mais novas.
  Future<void> payLoan(String loanId, Money amount, {String? vaultId});

  /// Baixa de uma vez as parcelas que o Fechamento do Ciclo cobraria (0127).
  /// [source] diz se o dinheiro veio à parte ou já estava no aporte do ciclo.
  Future<void> settleCycleLoans(FinancialCycle cycle, List<CycleLoanItem> items, CycleLoanSource source);

  /// Define se as parcelas são cobradas no Fechamento do Ciclo.
  Future<void> setSettleInCycle(String loanId, bool settleInCycle);
  Future<void> forgiveLoan(String loanId);
  Future<void> renegotiateLoan(String loanId, int newInstallmentsCount, DateTime newFirstDueDate);
  Future<void> deleteLoan(String loanId);

  /// O devedor aceita o empréstimo lançado por outra pessoa.
  Future<void> acceptLoan(String loanId);

  /// O devedor recusa o empréstimo ainda não aceito (ele é cancelado).
  Future<void> declineLoan(String loanId);

  /// Quem administra a casa aprova ([approve]) ou recusa o empréstimo que passou
  /// do limite de aprovação da casa (0104). Recusar cancela o empréstimo.
  Future<void> decideLoanApproval(String loanId, {required bool approve});

  /// Histórico de pagamentos/abatimentos registrados para o empréstimo (mais recente primeiro).
  Future<List<P2PPaymentRecord>> getLoanPayments(String loanId);

  /// Estorna um pagamento do empréstimo (0128): a parcela volta a ficar em
  /// aberto e o que foi para uma Caixinha sai dela.
  Future<void> reversePayment(String paymentId);
}
