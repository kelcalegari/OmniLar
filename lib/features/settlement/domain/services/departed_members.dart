import '../../../../core/domain/value_objects/financial_cycle.dart';
import '../../../finance/domain/entities/contribution.dart';
import '../../../finance/domain/entities/house_expense.dart';
import '../../../finance/domain/entities/house_member.dart';
import '../../../finance/domain/entities/split_rule.dart';
import '../../../p2p/domain/entities/p2p_loan.dart';

/// Se quem saiu ainda responde pelo rateio de uma despesa com esta data: só as
/// lançadas até o dia da saída. Morador atual responde sempre.
bool answersForExpense(HouseMember member, DateTime expenseDate) {
  final left = member.leftAt;
  if (left == null) return true;
  return expenseDate.isBefore(DateTime(left.year, left.month, left.day + 1));
}

/// Quem a regra cita pelo nome (fora o rateio padrão da casa).
Set<String> membersNamedInRule(SplitRule? rule) {
  if (rule == null) return const {};
  return switch (rule.type) {
    SplitType.categoryOwner => {?rule.singleResponsibleMemberId},
    SplitType.percentage => {
        for (final e in (rule.percentages ?? const <String, double>{}).entries)
          if (e.value > 0) e.key,
      },
    SplitType.fixed => {
        for (final e in (rule.fixedAmounts ?? const {}).entries)
          if (e.value.cents > 0) e.key,
      },
  };
}

/// Ex-moradores que ainda têm algo a acertar no ciclo: conta paga do bolso e
/// não reembolsada, rateio que cita a pessoa em despesa de antes da saída,
/// parcela cobrada no ciclo ou aporte. Sem isso, a parte deles cairia no Caixa.
List<HouseMember> departedMembersToSettle({
  required List<HouseMember> departed,
  required FinancialCycle cycle,
  required List<HouseExpense> expenses,
  required List<Contribution> contributions,
  required List<P2PLoan> loans,
}) {
  final houseExpenses =
      expenses.where((e) => !e.isProjectExpense && !e.isReconciliationAdjustment).toList();

  bool hasSomethingToSettle(HouseMember member) {
    for (final e in houseExpenses) {
      if (e.paidByMemberId == member.id && e.paidOutOfPocket && e.settledAt == null) return true;
      if (!answersForExpense(member, e.date)) continue;
      if (membersNamedInRule(e.splitRule).contains(member.id)) return true;
      for (final item in e.items) {
        if (item.responsibleMemberId == member.id ||
            membersNamedInRule(item.splitRule).contains(member.id)) {
          return true;
        }
      }
    }
    if (contributions.any((c) => c.memberId == member.id)) return true;
    return loans.any(
      (l) =>
          (l.lenderMemberId == member.id || l.borrowerMemberId == member.id) &&
          l.installmentsChargedIn(cycle).any((i) => i.remainingAmount.cents > 0),
    );
  }

  return departed.where(hasSomethingToSettle).toList();
}

/// Se o fechamento pode cobrar o empréstimo: as duas partes precisam estar na
/// conta. Com uma só, o valor da outra sobraria no Caixa da Casa.
bool canChargeLoan(P2PLoan loan, Set<String> memberIds) =>
    memberIds.contains(loan.borrowerMemberId) &&
    (loan.isHouseLender || memberIds.contains(loan.lenderMemberId));
