import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/domain/value_objects/financial_cycle.dart';
import 'package:omni_lar/core/domain/value_objects/money.dart';
import 'package:omni_lar/features/finance/data/datasources/house_expense_payload.dart';
import 'package:omni_lar/features/finance/domain/entities/house_expense.dart';
import 'package:omni_lar/features/finance/domain/entities/house_member.dart';
import 'package:omni_lar/features/finance/domain/entities/split_rule.dart';
import 'package:omni_lar/features/p2p/domain/entities/p2p_installment.dart';
import 'package:omni_lar/features/p2p/domain/entities/p2p_loan.dart';
import 'package:omni_lar/features/settlement/domain/entities/settlement_summary.dart';
import 'package:omni_lar/features/settlement/domain/services/departed_members.dart';
import 'package:omni_lar/features/settlement/domain/services/global_clearing_engine.dart';

void main() {
  const engine = GlobalClearingEngine();
  final cycle = FinancialCycle.fromDate(date: DateTime(2026, 12, 10), cycleStartDay: 1);
  const ana = HouseMember(id: 'ana', name: 'Ana', defaultSplitPercent: 50);
  const beto = HouseMember(id: 'beto', name: 'Beto', defaultSplitPercent: 50);
  final carla = HouseMember(
    id: 'carla',
    name: 'Carla',
    defaultSplitPercent: 0,
    leftAt: DateTime(2026, 12, 15, 18),
  );

  HouseExpense expense(
    int cents, {
    String paidBy = 'ana',
    bool outOfPocket = false,
    int day = 10,
    SplitRule rule = const SplitRule.percentage(null),
  }) =>
      HouseExpense(
        id: 'e$cents$day',
        title: 'Conta',
        amount: Money(cents),
        date: DateTime(2026, 12, day),
        categoryId: 'c',
        paidByMemberId: paidBy,
        paymentMethodId: 'pix',
        paidOutOfPocket: outOfPocket,
        splitRule: rule,
      );

  P2PLoan loan(String lender, String borrower) => P2PLoan(
        id: 'l1',
        title: 'Empréstimo',
        totalAmount: const Money(10000),
        lenderMemberId: lender,
        borrowerMemberId: borrower,
        installmentsCount: 1,
        createdAt: DateTime(2026, 11, 1),
        firstDueDate: DateTime(2026, 12, 10),
        installments: [
          P2PInstallment(
            id: 'i1',
            loanId: 'l1',
            number: 1,
            totalCount: 1,
            amount: const Money(10000),
            dueDate: DateTime(2026, 12, 10),
          ),
        ],
      );

  SettlementSummary compute(List<HouseExpense> expenses, {List<P2PLoan> loans = const [], bool fixed = false}) =>
      engine.computeSettlement(
        cycle: cycle,
        members: [
          ana,
          beto,
          ...departedMembersToSettle(
            departed: [carla],
            cycle: cycle,
            expenses: expenses,
            contributions: const [],
            loans: loans,
          ),
        ],
        expenses: expenses,
        contributions: const [],
        loans: loans,
        customContributionTargets: fixed ? const {'ana': Money(5000), 'beto': Money(5000)} : null,
      );

  Map<String, int> dues(SettlementSummary s) =>
      {for (final b in s.memberBalances) b.memberId: b.contributionDue.cents};
  Map<String, int> nets(SettlementSummary s) =>
      {for (final b in s.memberBalances) b.memberId: b.netBalance.cents};

  test('quem saiu sem nada a acertar não aparece', () {
    expect(dues(compute([expense(10000)])), {'ana': 5000, 'beto': 5000});
  });

  for (final fixed in [false, true]) {
    test('reembolsa quem saiu e pagou do bolso, e divide só entre quem ficou (fixo: $fixed)', () {
      final s = compute([expense(10000, paidBy: 'carla', outOfPocket: true)], fixed: fixed);
      expect(dues(s), {'ana': 5000, 'beto': 5000, 'carla': 0});
      expect(nets(s)['carla'], 10000);
      expect(s.transfers.every((t) => t.toMemberId == 'carla'), isTrue);
      expect(s.transfers.fold<int>(0, (acc, t) => acc + t.amount.cents), 10000);
      expect(s.houseTreasuryBalance.cents, 0);
    });
  }

  test('rateio que cita quem saiu vale até o dia da saída', () {
    const rule = SplitRule.percentage({'ana': 50, 'beto': 25, 'carla': 25});
    expect(dues(compute([expense(10000, day: 15, rule: rule)])), {'ana': 5000, 'beto': 2500, 'carla': 2500});
    // Depois da saída, a parte dela vai para os outros na proporção deles
    expect(dues(compute([expense(9000, day: 16, rule: rule)])), {'ana': 6000, 'beto': 3000});
  });

  test('valor fixo de quem saiu é repartido na proporção dos outros', () {
    const rule = SplitRule.fixed({'ana': Money(4000), 'beto': Money(2000), 'carla': Money(3000)});
    expect(dues(compute([expense(9000, day: 20, rule: rule)])), {'ana': 6000, 'beto': 3000});
  });

  test('responsável único que saiu antes da despesa: vale o rateio padrão', () {
    const rule = SplitRule.singleResponsible('carla');
    expect(dues(compute([expense(8000, day: 20, rule: rule)])), {'ana': 4000, 'beto': 4000});
    expect(dues(compute([expense(8000, day: 10, rule: rule)])), {'ana': 0, 'beto': 0, 'carla': 8000});
  });

  test('empréstimo com quem saiu é cobrado dos dois lados', () {
    final s = compute(const [], loans: [loan('carla', 'beto')]);
    expect(nets(s), {'ana': 0, 'beto': -10000, 'carla': 10000});
    expect(s.totalP2PCleared.cents, 10000);
  });

  test('empréstimo com alguém fora da conta não é cobrado nem cai no Caixa', () {
    final s = compute(const [], loans: [loan('desconhecido', 'beto')]);
    expect(nets(s), {'ana': 0, 'beto': 0});
    expect(s.transfers, isEmpty);
    expect(s.totalP2PCleared.cents, 0);
  });

  test('rateio igual ao gravado não é regravado', () {
    const id = '11111111-1111-4111-8111-111111111111';
    final wanted = splitRuleRows(expense(1000, rule: const SplitRule.singleResponsible(id)));
    final saved = [
      {...wanted.single, 'fixed_amount_cents': null},
    ];
    expect(sameSplitRules(saved, wanted), isTrue);
    expect(sameSplitRules(const [], wanted), isFalse);
    expect(sameSplitRules([{...saved.single, 'calculated_cents': 999}], wanted), isFalse);
  });
}
