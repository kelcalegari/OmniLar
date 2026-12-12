import '../../../../core/domain/value_objects/money.dart';

class MemberNetBalance {
  final String memberId;
  final String memberName;
  final Money contributionDue;
  final Money contributionPaid;
  final Money outOfPocketExpenses; // Crédito que a Casa deve ao membro
  final Money
  p2pLentDue; // Total de parcelas P2P que outros devem a ele no ciclo
  final Money
  p2pBorrowedDue; // Total de parcelas P2P que ele deve a outros no ciclo
  final Money contributionRefund; // Sobra devolvida que ele já tinha aportado
  /// Aporte acima da meta usado para abater o que ele deve ao Caixa da Casa
  final Money contributionExcessApplied;

  /// Parte do aporte do ciclo que já baixou empréstimos com o Caixa antes do
  /// fechamento (0127). Já está descontada de [contributionPaid].
  final Money contributionUsedForLoans;

  const MemberNetBalance({
    required this.memberId,
    required this.memberName,
    required this.contributionDue,
    required this.contributionPaid,
    required this.outOfPocketExpenses,
    required this.p2pLentDue,
    required this.p2pBorrowedDue,
    this.contributionRefund = const Money.zero(),
    this.contributionExcessApplied = const Money.zero(),
    this.contributionUsedForLoans = const Money.zero(),
  });

  /// Aporte ainda pendente de pagamento para a Casa
  Money get pendingContribution {
    final diff = contributionDue.cents - contributionPaid.cents;
    return diff > 0 ? Money(diff) : const Money.zero();
  }

  /// Aporte que ainda falta entrar no Caixa: o devido menos o aporte e as
  /// contas da casa que ele pagou do bolso (o boleto já vale como aporte). É
  /// o aporte que o fechamento registra para ele.
  Money get contributionMissingAfterOutOfPocket {
    final diff = contributionDue.cents - contributionPaid.cents - outOfPocketExpenses.cents;
    return diff > 0 ? Money(diff) : const Money.zero();
  }

  /// Saldo líquido do membro para o fechamento:
  /// Positivo (+) = Credor líquido (tem a receber)
  /// Negativo (-) = Devedor líquido (tem a pagar)
  ///
  /// Fórmula:
  /// Despesas da Casa pagas do bolso próprio (reembolso a receber)
  /// - Aporte pendente a pagar para a Casa
  /// + Sobra devolvida que já tinha sido aportada (o Caixa devolve)
  /// + Aporte acima da meta que abate empréstimos com o Caixa da Casa
  /// + Empréstimos P2P a receber de outros membros
  /// - Empréstimos P2P a pagar para outros membros
  Money get netBalance {
    final houseNet = outOfPocketExpenses.cents -
        pendingContribution.cents +
        contributionRefund.cents +
        contributionExcessApplied.cents;
    final p2pNet = p2pLentDue.cents - p2pBorrowedDue.cents;
    return Money(houseNet + p2pNet);
  }

  bool get isDebtor => netBalance.cents < 0;
  bool get isCreditor => netBalance.cents > 0;
  bool get isSettled => netBalance.cents == 0;
}
