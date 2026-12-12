import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/domain/value_objects/financial_cycle.dart';
import 'package:omni_lar/core/domain/value_objects/money.dart';
import 'package:omni_lar/features/finance/data/datasources/mock_finance_datasource.dart';
import 'package:omni_lar/features/finance/domain/entities/contribution.dart';
import 'package:omni_lar/features/finance/domain/entities/house_expense.dart';
import 'package:omni_lar/features/finance/domain/entities/split_rule.dart';
import 'package:omni_lar/features/finance/domain/services/self_funded_expenses.dart';

/// Boleto da casa pago direto da conta de um morador: ele aporta só a
/// diferença, e o Fôlego não pode descontar o boleto do Caixa (dez/2026).
void main() {
  final cycle = FinancialCycle(start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 31));

  HouseExpense expense(
    String id,
    int cents, {
    required String paidBy,
    required String methodId,
    bool outOfPocket = false,
    bool paid = true,
  }) =>
      HouseExpense(
        id: id,
        title: id,
        amount: Money(cents),
        date: DateTime(2026, 12, 5),
        dueDate: DateTime(2026, 12, 10),
        paidByMemberId: paidBy,
        paidOutOfPocket: outOfPocket,
        status: paid ? ExpenseStatus.paid : ExpenseStatus.pending,
        categoryId: 'cat_casa',
        paymentMethodId: methodId,
        splitRule: const SplitRule.percentage({'k': 50, 'c': 50}),
      );

  test('Pago do bolso do morador fica fora de Despesas Pagas e do Fôlego', () async {
    final dataSource = MockFinanceDataSource();
    final expenses = [
      expense('mercado', 260988, paidBy: 'k', methodId: 'pm_caixa'),
      expense('boleto_1', 27517, paidBy: 'c', methodId: 'pm_conta_cris', outOfPocket: true),
      expense('boleto_2', 52150, paidBy: 'c', methodId: 'pm_conta_cris', outOfPocket: true),
      expense('boleto_3', 12990, paidBy: 'c', methodId: 'pm_conta_cris', outOfPocket: true),
    ];
    final contributions = [
      Contribution(id: 'a1', memberId: 'k', amount: const Money(200000), date: DateTime(2026, 12, 9)),
      Contribution(id: 'a2', memberId: 'c', amount: const Money(60988), date: DateTime(2026, 12, 9)),
    ];

    final summary = await dataSource.getCycleSummary(cycle, expenses: expenses, contributions: contributions);
    final opening = await dataSource.getOpeningBalance(cycle);

    expect(summary.totalExpensesPaid, const Money(260988));
    expect(summary.paidByMembers, const Money(92657));
    // O aporte cobriu exatamente o que saiu do Caixa
    expect(summary.folego, opening);
    // Quem pagou continua com o boleto na conta dele
    expect(summary.memberExpensesPaid['c'], const Money(92657));
  });

  test('Só despesa paga, do bolso e fora do Caixa conta como paga pelo morador', () {
    expect(
      SelfFundedExpenses.paidByMemberOutsideCaixa(
        expense('x', 100, paidBy: 'c', methodId: 'pm_conta_cris', outOfPocket: true),
      ),
      isTrue,
    );
    expect(
      SelfFundedExpenses.paidByMemberOutsideCaixa(expense('x', 100, paidBy: 'c', methodId: 'pm_caixa')),
      isFalse,
    );
    expect(
      SelfFundedExpenses.paidByMemberOutsideCaixa(
        expense('x', 100, paidBy: 'c', methodId: 'pm_caixa', outOfPocket: true),
      ),
      isFalse,
    );
    expect(
      SelfFundedExpenses.paidByMemberOutsideCaixa(
        expense('x', 100, paidBy: 'c', methodId: 'pm_conta_cris', outOfPocket: true, paid: false),
      ),
      isFalse,
    );
  });
}
