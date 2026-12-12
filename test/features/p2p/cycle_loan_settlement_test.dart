import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/domain/value_objects/financial_cycle.dart';
import 'package:omni_lar/core/domain/value_objects/money.dart';
import 'package:omni_lar/features/finance/domain/entities/contribution.dart';
import 'package:omni_lar/features/finance/domain/entities/house_expense.dart';
import 'package:omni_lar/features/finance/domain/entities/house_member.dart';
import 'package:omni_lar/features/finance/domain/entities/house_settings.dart';
import 'package:omni_lar/features/finance/domain/entities/opening_inflows.dart';
import 'package:omni_lar/features/finance/domain/entities/split_rule.dart';
import 'package:omni_lar/features/p2p/domain/entities/p2p_installment.dart';
import 'package:omni_lar/features/p2p/domain/entities/p2p_loan.dart';
import 'package:omni_lar/features/p2p/domain/entities/p2p_payment_record.dart';
import 'package:omni_lar/features/p2p/domain/repositories/p2p_repository.dart';
import 'package:omni_lar/features/p2p/domain/services/cycle_loan_settlement.dart';
import 'package:omni_lar/features/p2p/presentation/cubit/p2p_cubit.dart';
import 'package:omni_lar/features/p2p/presentation/widgets/cycle_loan_settlement_sheet.dart';
import 'package:omni_lar/features/settlement/data/settlement_summary_codec.dart';
import 'package:omni_lar/features/settlement/domain/entities/member_net_balance.dart';
import 'package:omni_lar/features/settlement/domain/entities/settlement_summary.dart';
import 'package:omni_lar/features/settlement/domain/services/global_clearing_engine.dart';

final _cycle = FinancialCycle.fromDate(date: DateTime(2026, 12, 10), cycleStartDay: 7);

P2PLoan _loan({
  required String id,
  required int cents,
  String borrower = 'bia',
  String lender = P2PLoan.houseLenderId,
  DateTime? due,
  bool paid = false,
  bool settleInCycle = true,
  LoanRepaymentMode mode = LoanRepaymentMode.installments,
  String? repayToVaultId,
  HouseLoanFunding? funding = HouseLoanFunding.cycle,
  DateTime? fundedOn,
  bool awaitingAcceptance = false,
}) {
  final dueDate = due ?? DateTime(2026, 12, 12);
  return P2PLoan(
    id: id,
    title: 'Empréstimo $id',
    totalAmount: Money(cents),
    lenderMemberId: lender,
    borrowerMemberId: borrower,
    installmentsCount: 1,
    createdAt: DateTime(2026, 12, 7),
    firstDueDate: dueDate,
    settleInCycle: settleInCycle,
    repaymentMode: mode,
    repayToVaultId: repayToVaultId,
    houseFunding: lender == P2PLoan.houseLenderId ? funding : null,
    fundedOn: fundedOn,
    awaitingAcceptance: awaitingAcceptance,
    installments: [
      P2PInstallment(
        id: 'inst_$id',
        loanId: id,
        number: 1,
        totalCount: 1,
        amount: Money(cents),
        paidAmount: paid ? Money(cents) : const Money.zero(),
        paidAt: paid ? DateTime(2026, 12, 10) : null,
        dueDate: dueDate,
      ),
    ],
  );
}

class _FakeRepo implements P2PRepository {
  final List<P2PLoan> loans;
  final settled = <(List<String>, CycleLoanSource)>[];
  final reversed = <String>[];
  String? reverseError;
  _FakeRepo(this.loans);

  @override
  Future<List<P2PLoan>> getLoans() async => loans;
  @override
  Future<void> reversePayment(String paymentId) async {
    if (reverseError != null) throw Exception(reverseError);
    reversed.add(paymentId);
  }

  @override
  Future<void> settleCycleLoans(FinancialCycle cycle, List<CycleLoanItem> items, CycleLoanSource source) async {
    settled.add(([for (final i in items) i.installment.id], source));
  }

  @override
  Future<void> createLoan(P2PLoan loan) async {}
  @override
  Future<void> payInstallment(String installmentId, Money amount, {String? vaultId}) async {}
  @override
  Future<void> payLoan(String loanId, Money amount, {String? vaultId}) async {}
  @override
  Future<void> setSettleInCycle(String loanId, bool settleInCycle) async {}
  @override
  Future<void> forgiveLoan(String loanId) async {}
  @override
  Future<void> renegotiateLoan(String loanId, int newInstallmentsCount, DateTime newFirstDueDate) async {}
  @override
  Future<void> deleteLoan(String loanId) async {}
  @override
  Future<void> acceptLoan(String loanId) async {}
  @override
  Future<void> declineLoan(String loanId) async {}
  @override
  Future<void> decideLoanApproval(String loanId, {required bool approve}) async {}
  @override
  Future<List<P2PPaymentRecord>> getLoanPayments(String loanId) async => const [];
}

void main() {
  group('Quais parcelas entram na baixa do ciclo', () {
    test('Só as que o fechamento cobraria', () {
      final loans = [
        _loan(id: 'ok', cents: 1000),
        _loan(id: 'futura', cents: 1000, due: DateTime(2027, 1, 12)),
        _loan(id: 'sem_data', cents: 1000, mode: LoanRepaymentMode.openEnded),
        _loan(id: 'fora', cents: 1000, settleInCycle: false),
        _loan(id: 'aceite', cents: 1000, awaitingAcceptance: true),
        _loan(id: 'paga', cents: 1000, paid: true),
      ];
      final items = CycleLoanSettlement.eligible(loans, _cycle, currentUserId: 'bia');
      expect(items.map((i) => i.loan.id), ['ok']);
    });

    test('Cada um vê o que deve, o que emprestou e, se administra, o do Caixa', () {
      final loans = [
        _loan(id: 'caixa_ana', cents: 1000, borrower: 'ana'),
        _loan(id: 'bia_deve', cents: 1000, borrower: 'bia', lender: 'ana'),
        _loan(id: 'caio_deve', cents: 1000, borrower: 'caio', lender: 'ana'),
      ];
      expect(
        CycleLoanSettlement.eligible(loans, _cycle, currentUserId: 'bia').map((i) => i.loan.id),
        ['bia_deve'],
      );
      expect(
        CycleLoanSettlement.eligible(loans, _cycle, currentUserId: 'bia', isHouseAdmin: true).map((i) => i.loan.id),
        containsAll(['caixa_ana', 'bia_deve']),
      );
    });

    test('Pelo aporte, só empréstimo com o Caixa do ciclo e até o excedente', () {
      expect(CycleLoanSettlement.payableFromContribution(_loan(id: 'a', cents: 1)), isTrue);
      expect(CycleLoanSettlement.payableFromContribution(_loan(id: 'b', cents: 1, lender: 'ana')), isFalse);
      expect(
        CycleLoanSettlement.payableFromContribution(_loan(id: 'c', cents: 1, repayToVaultId: 'v')),
        isFalse,
      );
      expect(
        CycleLoanSettlement.payableFromContribution(_loan(id: 'd', cents: 1, funding: HouseLoanFunding.vault)),
        isFalse,
      );

      final items = CycleLoanSettlement.eligible(
        [_loan(id: 'x', cents: 30000), _loan(id: 'y', cents: 20000)],
        _cycle,
        currentUserId: 'bia',
      );
      expect(CycleLoanSettlement.overContribution(items, {'bia': const Money(50000)}), isEmpty);
      expect(
        CycleLoanSettlement.overContribution(items, {'bia': const Money(40000)})['bia']!.cents,
        10000,
      );
    });
  });

  group('Fechamento depois da baixa pelo aporte', () {
    const engine = GlobalClearingEngine();
    const members = [
      HouseMember(id: 'ana', name: 'Ana', defaultFixedAmountCents: 100000),
      HouseMember(id: 'bia', name: 'Bia', defaultFixedAmountCents: 100000),
    ];
    final targets = {for (final m in members) m.id: Money(m.defaultFixedAmountCents!)};

    SettlementSummary compute({
      required int biaPaidCents,
      required List<P2PLoan> loans,
      Map<String, Money> usedForLoans = const {},
    }) =>
        engine.computeSettlement(
          cycle: _cycle,
          members: members,
          expenses: [
            HouseExpense(
              id: 'e1',
              title: 'Contas do mês',
              amount: const Money(200000),
              date: DateTime(2026, 12, 10),
              categoryId: 'c',
              paidByMemberId: 'ana',
              paymentMethodId: 'pm_caixa',
              splitRule: const SplitRule.percentage(null),
            ),
          ],
          contributions: [
            Contribution(id: 'c_ana', memberId: 'ana', amount: const Money(100000), date: DateTime(2026, 12, 8)),
            Contribution(id: 'c_bia', memberId: 'bia', amount: Money(biaPaidCents), date: DateTime(2026, 12, 8)),
          ],
          loans: loans,
          customContributionTargets: targets,
          loanPaymentsFromContributions: usedForLoans,
        );

    test('Dá o mesmo resultado que abater no fechamento', () {
      // Meta R$ 1.000,00, aportou R$ 1.800,00 e deve R$ 800,00 ao Caixa
      final atClosing = compute(biaPaidCents: 180000, loans: [_loan(id: 'l', cents: 80000)]);
      final prepaid = compute(
        biaPaidCents: 180000,
        loans: [_loan(id: 'l', cents: 80000, paid: true)],
        usedForLoans: {'bia': const Money(80000)},
      );
      final bia = prepaid.memberBalances.firstWhere((b) => b.memberId == 'bia');

      expect(bia.contributionPaid.cents, 100000);
      expect(bia.contributionUsedForLoans.cents, 80000);
      expect(bia.netBalance.cents, 0);
      expect(prepaid.transfers, isEmpty);
      expect(prepaid.houseLoanReceipts.cents, 80000);
      expect(prepaid.houseTreasuryBalance, atClosing.houseTreasuryBalance);
      expect(atClosing.memberBalances.firstWhere((b) => b.memberId == 'bia').netBalance.cents, 0);
    });

    test('Se o aporte não cobre mais a meta, a diferença vira aporte a pagar', () {
      final summary = compute(
        biaPaidCents: 150000,
        loans: [_loan(id: 'l', cents: 80000, paid: true)],
        usedForLoans: {'bia': const Money(80000)},
      );
      final bia = summary.memberBalances.firstWhere((b) => b.memberId == 'bia');

      expect(bia.contributionPaid.cents, 70000);
      expect(bia.netBalance.cents, -30000);
      expect(summary.transfers.single.amount.cents, 30000);
    });

    test('O valor usado sobrevive ao retrato gravado do fechamento', () {
      final summary = compute(
        biaPaidCents: 180000,
        loans: [_loan(id: 'l', cents: 80000, paid: true)],
        usedForLoans: {'bia': const Money(80000)},
      );
      final restored = settlementSummaryFromJson(settlementSummaryToJson(summary), cycle: _cycle)!;

      expect(restored.memberBalances.firstWhere((b) => b.memberId == 'bia').contributionUsedForLoans.cents, 80000);
      expect(restored.auditTrails['bia']!.contributionUsedForLoans.cents, 80000);
    });
  });

  test('Divisão por percentual: empréstimo do ciclo pago de volta não abate os aportes', () {
    const members = [
      HouseMember(id: 'ana', name: 'Ana', defaultSplitPercent: 60),
      HouseMember(id: 'bia', name: 'Bia', defaultSplitPercent: 40),
    ];
    SettlementSummary compute({required bool withRepaid}) => const GlobalClearingEngine().computeSettlement(
          cycle: _cycle,
          members: members,
          expenses: [
            HouseExpense(
              id: 'e1',
              title: 'Mercado',
              amount: const Money(100000),
              date: DateTime(2026, 12, 10),
              categoryId: 'c',
              paidByMemberId: 'ana',
              paymentMethodId: 'pm_caixa',
              splitRule: const SplitRule.percentage(null),
            ),
          ],
          contributions: const [],
          loans: [_loan(id: 'l', cents: 50000, paid: withRepaid, fundedOn: DateTime(2026, 12, 8))],
          openingBalance: Money(withRepaid ? 50000 : 0),
          openingInflows: OpeningInflows(houseLoansRepaid: Money(withRepaid ? 50000 : 0)),
          openingInflowRules: const OpeningInflowRules(houseLoansRepaid: OpeningBalanceRule.reduceQuotas),
        );
    final before = compute(withRepaid: false);
    final after = compute(withRepaid: true);
    for (final id in ['ana', 'bia']) {
      expect(
        after.memberBalances.firstWhere((b) => b.memberId == id).contributionDue,
        before.memberBalances.firstWhere((b) => b.memberId == id).contributionDue,
      );
    }
  });

  group('Folha "Baixar empréstimos do ciclo"', () {
    Future<_FakeRepo> pump(WidgetTester tester, List<P2PLoan> loans, {Map<String, Money>? available}) async {
      final repo = _FakeRepo(loans);
      final cubit = P2PCubit(repo);
      await cubit.loadLoans();
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<P2PCubit>.value(
            value: cubit,
            child: Scaffold(
              body: CycleLoanSettlementSheet(
                cycle: _cycle,
                loadContributionExcess: (_) async => available ?? const {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('Lista as parcelas do ciclo e baixa com Pix à parte', (tester) async {
      final repo = await pump(tester, [
        _loan(id: 'a', cents: 30000),
        _loan(id: 'sem_data', cents: 1000, mode: LoanRepaymentMode.openEnded),
      ]);

      expect(find.byKey(const Key('cycle_loan_inst_a')), findsOneWidget);
      expect(find.byKey(const Key('cycle_loan_inst_sem_data')), findsNothing);
      expect(find.text(const Money(30000).formatted), findsWidgets);

      await tester.tap(find.byKey(const Key('cycle_loans_confirm')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Baixar'));
      await tester.pumpAndSettle();

      expect(repo.settled.single.$1, ['inst_a']);
      expect(repo.settled.single.$2, CycleLoanSource.separate);
    });

    testWidgets('Pelo aporte, trava quando passa do aporte acima da meta', (tester) async {
      final repo = await pump(
        tester,
        [_loan(id: 'a', cents: 30000), _loan(id: 'b', cents: 20000, lender: 'ana')],
        available: {'bia': const Money(10000)},
      );

      await tester.tap(find.text('Já veio no aporte'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cycle_loans_contribution_info')), findsOneWidget);
      expect(find.textContaining('faltam'), findsOneWidget);
      final button = tester.widget<ElevatedButton>(find.byKey(const Key('cycle_loans_confirm')));
      expect(button.onPressed, isNull);
      // O empréstimo entre moradores sai do total pelo aporte
      expect(
        tester.widget<Text>(find.byKey(const Key('cycle_loans_total'))).data,
        const Money(30000).formatted,
      );
      expect(repo.settled, isEmpty);
    });

    testWidgets('Pelo aporte, baixa só o que é do Caixa', (tester) async {
      final repo = await pump(
        tester,
        [_loan(id: 'a', cents: 30000), _loan(id: 'b', cents: 20000, lender: 'ana')],
        available: {'bia': const Money(50000)},
      );

      await tester.tap(find.text('Já veio no aporte'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cycle_loans_confirm')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Baixar'));
      await tester.pumpAndSettle();

      expect(repo.settled.single.$1, ['inst_a']);
      expect(repo.settled.single.$2, CycleLoanSource.contribution);
    });
  });

  group('Estorno de pagamento', () {
    test('Só pagamento identificado, não estornado e fora do fechamento', () {
      final base = P2PPaymentRecord(amount: const Money(1000), paidAt: DateTime(2026, 12, 10), paymentId: 'p1');
      expect(base.canReverse, isTrue);
      expect(P2PPaymentRecord(amount: const Money(1000), paidAt: DateTime(2026, 12, 10)).canReverse, isFalse);
      expect(
        P2PPaymentRecord(amount: const Money(1000), paidAt: DateTime(2026, 12, 10), paymentId: 'p1', reversed: true)
            .canReverse,
        isFalse,
      );
      expect(
        P2PPaymentRecord(
          amount: const Money(1000),
          paidAt: DateTime(2026, 12, 10),
          paymentId: 'p1',
          notes: 'Fechamento do ciclo',
        ).canReverse,
        isFalse,
      );
    });

    test('O cubit estorna e devolve a mensagem do banco quando falha', () async {
      final repo = _FakeRepo([]);
      final cubit = P2PCubit(repo);
      expect(await cubit.reversePayment('p1'), isNull);
      expect(repo.reversed, ['p1']);

      repo.reverseError = 'O ciclo deste pagamento já foi fechado.';
      expect(await cubit.reversePayment('p2'), contains('já foi fechado'));
    });
  });

  group('Aporte acima da meta com boletos pagos do bolso', () {
    MemberNetBalance balance(String id, {required int due, required int paid, int outOfPocket = 0}) =>
        MemberNetBalance(
          memberId: id,
          memberName: id,
          contributionDue: Money(due),
          contributionPaid: Money(paid),
          outOfPocketExpenses: Money(outOfPocket),
          p2pLentDue: const Money.zero(),
          p2pBorrowedDue: const Money.zero(),
        );

    test('Boleto pago do bolso conta como aporte (dez/2026: Cris)', () {
      final excess = CycleLoanSettlement.contributionExcess([
        balance('cris', due: 134250, paid: 187124, outOfPocket: 92657),
        balance('kel', due: 219395, paid: 260146),
      ]);
      expect(excess['cris'], const Money(145531));
      expect(excess['kel'], const Money(40751));
    });

    test('Nunca passa do aporte livre nem fica negativo', () {
      final excess = CycleLoanSettlement.contributionExcess([
        balance('a', due: 10000, paid: 5000, outOfPocket: 50000),
        balance('b', due: 10000, paid: 5000, outOfPocket: 1000),
      ]);
      expect(excess['a'], const Money(5000));
      expect(excess['b'], const Money.zero());
    });
  
    test('Fechamento só registra o aporte que falta depois dos boletos', () {
      // Depois de baixar os empréstimos pelo aporte, sobra 425,83 de aporte livre
      final cris = balance('cris', due: 134250, paid: 42583, outOfPocket: 92657);
      expect(cris.pendingContribution, const Money(91667));
      expect(cris.contributionMissingAfterOutOfPocket, const Money.zero());
      expect(cris.netBalance, const Money(990));
      expect(
        balance('bia', due: 100000, paid: 60000, outOfPocket: 10000).contributionMissingAfterOutOfPocket,
        const Money(30000),
      );
    });
});
}
