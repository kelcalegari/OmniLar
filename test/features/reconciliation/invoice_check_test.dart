import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omni_lar/core/domain/value_objects/cycle_schedule.dart';
import 'package:omni_lar/core/domain/value_objects/money.dart';
import 'package:omni_lar/core/utils/uuid.dart';
import 'package:omni_lar/features/finance/data/datasources/mock_finance_datasource.dart';
import 'package:omni_lar/features/finance/domain/entities/category.dart';
import 'package:omni_lar/features/finance/domain/entities/house_member.dart';
import 'package:omni_lar/features/finance/domain/entities/payment_method.dart';
import 'package:omni_lar/features/p2p/data/datasources/mock_p2p_datasource.dart';
import 'package:omni_lar/features/reconciliation/data/mock_import_repository.dart';
import 'package:omni_lar/features/reconciliation/domain/entities/imported_statement_line.dart';
import 'package:omni_lar/features/reconciliation/domain/services/import_session.dart';
import 'package:omni_lar/features/reconciliation/domain/services/invoice_check.dart';
import 'package:omni_lar/features/reconciliation/presentation/widgets/invoice_check_sheet.dart';

const _members = [
  HouseMember(id: 'kelvynn', name: 'Kelvynn Calegari', defaultSplitPercent: 60),
  HouseMember(id: 'cristiano', name: 'Cristiano', defaultSplitPercent: 40),
];

const _categories = [ExpenseCategory(id: 'cat_casa', name: 'Casa', icon: 'home', colorHex: '#10B981')];

const _card = PaymentMethod(
  id: 'pm_inter',
  name: 'Inter Credito',
  type: PaymentMethodType.card,
  ownerMemberId: 'kelvynn',
  closingDay: 5,
  dueDay: 12,
);

final _due = DateTime(2026, 12, 12);

InvoiceCheckLine _check(
  String id,
  String batch,
  int day,
  int cents, {
  String title = 'COMPRA',
  LineOutcome outcome = LineOutcome.created,
  String? expense,
  String? loan,
  String? member,
  bool alive = true,
}) => InvoiceCheckLine(
  id: id,
  batchId: batch,
  date: DateTime(2026, 11, day),
  title: title,
  amount: Money(cents),
  outcome: outcome,
  expenseId: expense,
  loanId: loan,
  memberId: member,
  isAlive: alive,
);

InvoiceCheckImport _import(String id, int day, List<InvoiceCheckLine> lines) => InvoiceCheckImport(
  batchId: id,
  fileName: '$id.pdf',
  createdAt: DateTime(2026, 12, day),
  total: Money(lines.fold(0, (acc, l) => acc + l.amount.cents)),
  lines: lines,
);

ImportedStatementLine _line(
  String id,
  String description,
  int cents, {
  int day = 20,
  LineDestination destination = LineDestination.house,
  String? member,
}) => ImportedStatementLine(
  id: id,
  date: DateTime(2026, 11, day),
  description: description,
  amount: Money(cents),
  destination: destination,
  assignedMemberId: member,
  categoryId: 'cat_casa',
  signature: '2026-11-$day|$cents|${description.toLowerCase()}#1',
);

Future<void> _confirm(
  MockImportRepository repository,
  String fileName,
  List<ImportedStatementLine> lines, {
  bool withPrior = false,
}) async {
  var session = ImportSession.start(
    source: _card,
    fileName: fileName,
    lines: lines,
    payerMemberId: 'kelvynn',
  ).withInvoiceDueDate(_due).withExpenses(const []);
  if (withPrior) {
    session = session.withPriorImports(await repository.priorInvoiceImports(paymentMethodId: _card.id, dueDate: _due));
  }
  final plan = session.buildPlan(
    members: _members,
    categories: _categories,
    schedule: const CycleSchedule(7),
    now: DateTime(2026, 12, 6),
    newId: generateUuidV4,
  );
  await repository.confirmImport(session, plan);
}

void main() {
  group('InvoiceCheck.compare', () {
    // A fatura Inter de 12/12: prévia de 04/12 e fatura fechada de 06/12
    final previa = _import('previa', 4, [
      _check('p_tim', 'previa', 12, 6000, title: 'TIM', expense: 'e_tim'),
      _check('p_koch', 'previa', 26, 560, title: 'Koch', expense: 'e_koch'),
      _check('p_99', 'previa', 24, 490, title: 'Transporte 99 SAO PAULO BRA', expense: 'e_99'),
      _check('p_outback', 'previa', 18, 1809, title: 'Outback', loan: 'l_previa', member: 'cristiano'),
      _check('p_mercado', 'previa', 15, 2500, title: 'Mercado', expense: 'e_mercado'),
      _check('p_cinema', 'previa', 3, 4000, title: 'Cinema', expense: 'e_cinema'),
      _check('p_farmacia', 'previa', 9, 1500, title: 'Farmácia', expense: 'e_farmacia', alive: false),
    ]);
    final fechada = _import('fechada', 6, [
      // Já importada pela prévia: a fatura fechada não lançou de novo
      _check('f_tim', 'fechada', 12, 6000, title: 'TIM*Tim', outcome: LineOutcome.ignored),
      _check('f_koch', 'fechada', 26, 560, title: 'KOCH HIPERMERCADO', outcome: LineOutcome.ignored),
      _check('f_99', 'fechada', 24, 480, title: '99*', expense: 'e_99_f'),
      _check('f_outback', 'fechada', 18, 1890, title: 'OUTBACK', loan: 'l_fechada', member: 'cristiano'),
      // Importada antes da trava por data e valor: lançada de novo
      _check('f_mercado', 'fechada', 15, 2500, title: 'MERCADO', expense: 'e_mercado_f'),
      _check('f_nova', 'fechada', 30, 9900, title: 'Nova', expense: 'e_nova'),
    ]);

    test('aponta a compra repetida, o valor lido diferente e o que só a prévia tem', () {
      final check = InvoiceCheck.compare([previa, fechada]);

      expect(check.hasPreview, isTrue);
      expect(
        {for (final d in check.divergences) d.preview.id: (d.kind, d.closed?.id, d.canResolve)},
        {
          'p_mercado': (InvoiceDivergenceKind.duplicate, 'f_mercado', true),
          'p_99': (InvoiceDivergenceKind.amountDiffers, 'f_99', true),
          'p_outback': (InvoiceDivergenceKind.amountDiffers, 'f_outback', true),
          'p_cinema': (InvoiceDivergenceKind.onlyInPreview, null, true),
        },
      );
      expect(check.divergences.singleWhere((d) => d.preview.id == 'p_outback').isLoan, isTrue);
      // Tirando as cópias, o app deixa de somar o que a prévia lançou
      expect(check.resolvableExtra, const Money(2500 + 490 + 1809 + 4000));
    });

    test('a fatura fechada ligada à despesa da prévia não é repetição', () {
      final check = InvoiceCheck.compare([
        _import('previa', 4, [_check('p', 'previa', 10, 1000, expense: 'e1')]),
        _import('fechada', 6, [
          _check('f', 'fechada', 10, 990, outcome: LineOutcome.linked, expense: 'e1'),
        ]),
      ]);
      expect(check.divergences, isEmpty);
    });

    test('valor diferente sem lançamento na fatura fechada fica para ajustar à mão', () {
      final check = InvoiceCheck.compare([
        _import('previa', 4, [_check('p', 'previa', 10, 1809, expense: 'e1')]),
        _import('fechada', 6, [_check('f', 'fechada', 10, 1890, outcome: LineOutcome.ignored)]),
      ]);
      final divergence = check.divergences.single;
      expect(divergence.kind, InvoiceDivergenceKind.amountDiffers);
      expect(divergence.canResolve, isFalse);
      expect(check.resolvable, isEmpty);
      expect(divergence.extra, const Money(-81));
    });

    test('mesma loja no mesmo dia casa mesmo com valor bem diferente', () {
      final check = InvoiceCheck.compare([
        _import('previa', 4, [_check('p', 'previa', 10, 18090, title: 'SUPERMERCADO KOCH', expense: 'e1')]),
        _import('fechada', 6, [_check('f', 'fechada', 10, 1809, title: 'KOCH HIPERMERCADO', expense: 'e2')]),
      ]);
      expect(check.divergences.single.kind, InvoiceDivergenceKind.amountDiffers);
    });

    test('compras longe na data ou no valor não casam', () {
      final check = InvoiceCheck.compare([
        _import('previa', 4, [_check('p', 'previa', 10, 1000, title: 'A', expense: 'e1')]),
        _import('fechada', 6, [
          _check('f1', 'fechada', 14, 1000, title: 'B', expense: 'e2'),
          _check('f2', 'fechada', 10, 5000, title: 'C', expense: 'e3'),
        ]),
      ]);
      expect(check.divergences.single.kind, InvoiceDivergenceKind.onlyInPreview);
    });

    test('fatura fechada importada antes da conferência: só a repetida sai', () {
      final legacy = InvoiceCheckImport(
        batchId: 'fechada',
        fileName: 'fechada.pdf',
        createdAt: DateTime(2026, 12, 6),
        total: const Money(0),
        recordsAlreadyImported: false,
        // A compra de R$ 9,90 da prévia foi reconhecida e não ficou registrada
        lines: [
          _check('f_uber', 'fechada', 21, 909, title: 'UBER', expense: 'e_uber2'),
          _check('f_mercado', 'fechada', 15, 2500, title: 'MERCADO', expense: 'e_m2'),
        ],
      );
      final check = InvoiceCheck.compare([
        _import('previa', 4, [
          _check('p_uber', 'previa', 21, 990, title: 'Uber', expense: 'e_uber'),
          _check('p_mercado', 'previa', 15, 2500, title: 'Mercado', expense: 'e_m'),
          _check('p_cinema', 'previa', 3, 4000, title: 'Cinema', expense: 'e_cinema'),
        ]),
        legacy,
      ]);
      expect(check.closedIsLegacy, isTrue);
      expect(
        {for (final d in check.divergences) d.preview.id: (d.kind, d.canResolve)},
        {
          'p_mercado': (InvoiceDivergenceKind.duplicate, true),
          'p_uber': (InvoiceDivergenceKind.amountDiffers, false),
        },
      );
    });

    test('uma importação só não tem com o que comparar', () {
      final check = InvoiceCheck.compare([fechada]);
      expect(check.hasPreview, isFalse);
      expect(check.divergences, isEmpty);
    });
  });

  group('MockImportRepository', () {
    test('a conferência tira as cópias da prévia e a fatura inteira volta ao total do banco', () async {
      final finance = MockFinanceDataSource();
      final p2p = MockP2PDataSource();
      final repository = MockImportRepository(finance: finance, p2p: p2p);

      await withClock(Clock.fixed(DateTime(2026, 12, 4, 10)), () async {
        await _confirm(repository, 'print inter.png', [
          _line('koch', 'Koch', 10000),
          _line('99', 'Transporte 99 SAO PAULO BRA', 490, day: 24),
          _line('outback', 'Outback', 1809, day: 18, destination: LineDestination.splitP2P, member: 'cristiano'),
          _line('mercado', 'Mercado', 2500, day: 15, destination: LineDestination.splitP2P, member: 'cristiano'),
        ]);
      });
      await withClock(Clock.fixed(DateTime(2026, 12, 6, 10)), () async {
        await _confirm(repository, 'fatura.pdf', [
          _line('koch', 'KOCH HIPERMERCADO', 10000),
          _line('99', '99*', 480, day: 24),
          _line('outback', 'OUTBACK', 1890, day: 18, destination: LineDestination.splitP2P, member: 'cristiano'),
          _line('mercado', 'MERCADO', 2500, day: 15, destination: LineDestination.splitP2P, member: 'cristiano'),
        ]);
      });

      final before = await repository.cardInvoiceBreakdown(paymentMethodId: _card.id, dueDate: _due);
      // O 99 e o Outback lidos diferente contam duas vezes, e a despesa do
      // Koch da prévia aparece como compra lançada à mão fora do arquivo
      expect(before.total, const Money(10000 + 10000 + 490 + 480 + 1809 + 1890 + 2500));

      final check = InvoiceCheck.compare(
        await repository.invoiceCheckImports(paymentMethodId: _card.id, dueDate: _due),
      );
      expect(check.divergences.map((d) => d.kind).toList(), [
        InvoiceDivergenceKind.duplicate,
        InvoiceDivergenceKind.duplicate,
        InvoiceDivergenceKind.amountDiffers,
        InvoiceDivergenceKind.amountDiffers,
      ]);
      expect(check.resolvable, hasLength(4));

      await repository.resolveInvoiceDivergences([for (final d in check.resolvable) d.preview.id]);

      final after = await repository.cardInvoiceBreakdown(paymentMethodId: _card.id, dueDate: _due);
      expect(after.total, const Money(10000 + 480 + 1890 + 2500));
      // O empréstimo da prévia ficou sem compra e saiu; o da fatura fechada fica
      final seeded = {for (final l in await MockP2PDataSource().getLoans()) l.id};
      final loans = [for (final l in await p2p.getLoans()) if (!seeded.contains(l.id)) l];
      expect(loans.map((l) => l.totalAmount).toList(), [const Money(1890 + 2500)]);
      final again = InvoiceCheck.compare(
        await repository.invoiceCheckImports(paymentMethodId: _card.id, dueDate: _due),
      );
      expect(again.divergences, isEmpty);
    });

    test('a fatura fechada registra o que já veio na prévia sem lançar de novo', () async {
      final finance = MockFinanceDataSource();
      final repository = MockImportRepository(finance: finance, p2p: MockP2PDataSource());
      await withClock(Clock.fixed(DateTime(2026, 12, 4)), () async {
        await _confirm(repository, 'previa.png', [
          _line('koch', 'Koch', 10000),
          _line('99', 'Transporte 99 SAO PAULO BRA', 490, day: 24),
          _line('cinema', 'Cinema', 4000, day: 3),
        ]);
      });
      await withClock(Clock.fixed(DateTime(2026, 12, 6)), () async {
        await _confirm(repository, 'fatura.pdf', withPrior: true, [
          _line('koch', 'KOCH HIPERMERCADO', 10000),
          _line('99', '99*', 480, day: 24),
        ]);
      });

      final imports = await repository.invoiceCheckImports(paymentMethodId: _card.id, dueDate: _due);
      final koch = imports.last.lines.singleWhere((l) => l.amount == const Money(10000));
      expect((koch.outcome, koch.record), (LineOutcome.ignored, null));

      final check = InvoiceCheck.compare(imports);
      expect(
        {for (final d in check.divergences) d.preview.title: (d.kind, d.canResolve)},
        {
          'Transporte 99 SAO PAULO BRA': (InvoiceDivergenceKind.amountDiffers, true),
          'Cinema': (InvoiceDivergenceKind.onlyInPreview, true),
        },
      );

      // A linha só registrada não conta de novo na fatura inteira
      final breakdown = await repository.cardInvoiceBreakdown(paymentMethodId: _card.id, dueDate: _due);
      expect(breakdown.total, const Money(10000 + 490 + 480 + 4000));
      final history = await repository.getHistory();
      expect(history.first.linesCount, 1);
    });

    test('compra da fatura fechada não sai pela conferência', () async {
      final repository = MockImportRepository(finance: MockFinanceDataSource(), p2p: MockP2PDataSource());
      await withClock(Clock.fixed(DateTime(2026, 12, 4)), () => _confirm(repository, 'previa', [_line('a', 'A', 1000)]));
      await withClock(Clock.fixed(DateTime(2026, 12, 6)), () => _confirm(repository, 'fechada', [_line('a', 'A', 1000)]));
      final imports = await repository.invoiceCheckImports(paymentMethodId: _card.id, dueDate: _due);
      expect(
        () => repository.resolveInvoiceDivergences([imports.last.lines.single.id]),
        throwsA(anything),
      );
    });
  });

  testWidgets('a conferência mostra as divergências e tira as cópias em um toque', (tester) async {
    final repository = MockImportRepository(finance: MockFinanceDataSource(), p2p: MockP2PDataSource());
    await withClock(Clock.fixed(DateTime(2026, 12, 4)), () async {
      await _confirm(repository, 'previa.png', [_line('a', 'Padaria', 1500), _line('b', 'Uber', 990, day: 21)]);
    });
    await withClock(Clock.fixed(DateTime(2026, 12, 6)), () async {
      await _confirm(repository, 'fatura.pdf', [_line('a', 'PADARIA', 1500), _line('b', 'UBER *TRIP', 909, day: 21)]);
    });

    var resolved = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InvoiceCheckSheet(
            paymentMethodId: _card.id,
            dueDate: _due,
            sourceName: _card.name,
            repository: repository,
            onResolved: () => resolved = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('invoice_check_summary')), findsOneWidget);
    expect(find.text('Lançadas duas vezes'), findsOneWidget);
    expect(find.text('Valor lido diferente'), findsOneWidget);

    await tester.tap(find.byKey(const Key('invoice_check_resolve_all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice_check_confirm')));
    await tester.pumpAndSettle();

    expect(resolved, isTrue);
    expect(find.byKey(const Key('invoice_check_ok')), findsOneWidget);
  });
}
