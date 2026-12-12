import 'dart:math' as math;

import '../../../../core/domain/value_objects/financial_cycle.dart';
import '../../../../core/domain/value_objects/money.dart';
import '../../../settlement/domain/entities/member_net_balance.dart';
import '../entities/p2p_installment.dart';
import '../entities/p2p_loan.dart';

/// De onde veio o dinheiro da baixa dos empréstimos do ciclo.
enum CycleLoanSource {
  /// Pix ou dinheiro à parte: entra no Caixa (ou no credor) como pagamento.
  separate,

  /// Já veio junto com o aporte do ciclo: só para empréstimos com o Caixa.
  contribution,
}

/// Uma parcela que o Fechamento do Ciclo cobraria e pode ser baixada agora.
class CycleLoanItem {
  final P2PLoan loan;
  final P2PInstallment installment;

  const CycleLoanItem({required this.loan, required this.installment});

  Money get amount => installment.remainingAmount;

  /// O aporte está no Caixa: só paga o que se deve ao próprio Caixa do ciclo.
  /// Reposição de Caixinha volta para a Caixinha e fica de fora.
  bool get payableFromContribution => CycleLoanSettlement.payableFromContribution(loan);
}

/// Baixa, antes do fechamento, das parcelas que o Fechamento do Ciclo cobraria
/// (0127). Mesma regra do fechamento: [P2PLoan.installmentsChargedIn].
class CycleLoanSettlement {
  const CycleLoanSettlement._();

  static bool payableFromContribution(P2PLoan loan) =>
      loan.isHouseLender && loan.repayToVaultId == null && loan.houseFunding != HouseLoanFunding.vault;

  /// Parcelas em aberto que entram no fechamento de [cycle] e que
  /// [currentUserId] pode baixar: as que deve, as que emprestou e, para quem
  /// administra a casa, as do Caixa. Sem usuário (modo demo), todas.
  static List<CycleLoanItem> eligible(
    List<P2PLoan> loans,
    FinancialCycle cycle, {
    required String currentUserId,
    bool isHouseAdmin = false,
  }) {
    final items = <CycleLoanItem>[];
    for (final loan in loans) {
      if (loan.status == LoanStatus.paid || loan.status == LoanStatus.forgiven) continue;
      final allowed = currentUserId.isEmpty ||
          loan.borrowerMemberId == currentUserId ||
          loan.lenderMemberId == currentUserId ||
          (loan.isHouseLender && isHouseAdmin);
      if (!allowed) continue;
      for (final installment in loan.installmentsChargedIn(cycle)) {
        if (installment.remainingAmount.cents <= 0) continue;
        items.add(CycleLoanItem(loan: loan, installment: installment));
      }
    }
    items.sort((a, b) {
      final byDate = a.installment.dueDate.compareTo(b.installment.dueDate);
      return byDate != 0 ? byDate : a.loan.title.compareTo(b.loan.title);
    });
    return items;
  }

  /// Total escolhido por devedor.
  static Map<String, Money> totalsByBorrower(Iterable<CycleLoanItem> items) {
    final totals = <String, int>{};
    for (final item in items) {
      totals[item.loan.borrowerMemberId] = (totals[item.loan.borrowerMemberId] ?? 0) + item.amount.cents;
    }
    return {for (final e in totals.entries) e.key: Money(e.value)};
  }

  /// Quanto cada morador pagou acima da meta no ciclo e pode usar na baixa
  /// "Já veio no aporte". Conta o aporte e as contas da casa que ele pagou do
  /// bolso (boleto na conta dele): o fechamento credita as duas coisas, então
  /// quem pagou boletos e aportou só a diferença também tem aporte sobrando.
  /// Nunca passa do aporte que ainda está livre, que é o dinheiro no Caixa.
  static Map<String, Money> contributionExcess(Iterable<MemberNetBalance> balances) => {
        for (final b in balances)
          b.memberId: Money(
            math.max(
              0,
              math.min(
                b.contributionPaid.cents + b.outOfPocketExpenses.cents - b.contributionDue.cents,
                b.contributionPaid.cents,
              ),
            ),
          ),
      };

  /// Devedores cuja escolha passa do aporte acima da meta que cada um tem
  /// disponível ([available], por morador). Vazio = a baixa pelo aporte cabe.
  static Map<String, Money> overContribution(
    Iterable<CycleLoanItem> items,
    Map<String, Money> available,
  ) {
    final over = <String, Money>{};
    for (final entry in totalsByBorrower(items).entries) {
      final free = available[entry.key]?.cents ?? 0;
      if (entry.value.cents > free) over[entry.key] = Money(entry.value.cents - free);
    }
    return over;
  }
}
