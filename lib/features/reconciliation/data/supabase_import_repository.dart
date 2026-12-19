import 'package:clock/clock.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/domain/value_objects/money.dart';
import '../../../core/errors/failures.dart';
import '../../../core/utils/uuid.dart';
import '../../finance/data/datasources/house_expense_payload.dart';
import '../../finance/data/datasources/house_expense_row.dart';
import '../../finance/domain/entities/card_invoice_breakdown.dart';
import '../../p2p/data/datasources/p2p_loan_payload.dart';
import '../domain/entities/imported_statement_line.dart';
import '../domain/entities/installment_plan.dart';
import '../domain/repositories/import_repository.dart';
import '../domain/services/import_session.dart';
import '../domain/services/installment_purchase.dart';
import '../domain/services/invoice_check.dart';
import '../domain/services/invoice_breakdown_lines.dart';

String _dateOnly(DateTime date) => date.toIso8601String().split('T')[0];

String _destinationToDb(LineDestination destination) => switch (destination) {
      LineDestination.house => 'house',
      LineDestination.splitP2P => 'p2p_loan',
      LineDestination.cardOwnerPersonal => 'personal',
      LineDestination.ignored => 'ignored',
      LineDestination.thirdParty => 'third_party',
    };

InstallmentPlanStatus _planStatusFromDb(String? value) => switch (value) {
      'finished' => InstallmentPlanStatus.finished,
      'cancelled' => InstallmentPlanStatus.cancelled,
      _ => InstallmentPlanStatus.active,
    };

LineOutcome _outcomeFromDb(String? value) => switch (value) {
      'created' => LineOutcome.created,
      'linked' => LineOutcome.linked,
      'skipped' => LineOutcome.skipped,
      _ => LineOutcome.ignored,
    };

LineDestination _destinationFromDb(String? value) => switch (value) {
      'p2p_loan' => LineDestination.splitP2P,
      'personal' => LineDestination.cardOwnerPersonal,
      'ignored' => LineDestination.ignored,
      'third_party' => LineDestination.thirdParty,
      _ => LineDestination.house,
    };

/// Importação no formato da RPC `confirm_import`, que grava tudo em uma transação.
Map<String, dynamic> importPayload(
  ImportSession session,
  ImportPlan plan, {
  required String houseId,
  required String? currentUserId,
}) {
  return {
    'batch': {
      'house_id': houseId,
      'source_type': session.source.isCreditCard ? 'credit_card' : 'bank_statement',
      'account_name': session.source.name,
      if (isUuid(session.source.id)) 'payment_method_id': session.source.id,
      'file_name': session.fileName,
      if (session.invoiceDueDate != null) 'invoice_due_date': _dateOnly(session.invoiceDueDate!),
      if (isUuid(session.payerMemberId)) 'payer_id': session.payerMemberId,
      'total_cents': session.totals.file.cents,
      // As compras que já vieram na prévia também são gravadas (0135)
      'records_already_imported': true,
    },
    'expenses': [
      for (final expense in plan.newExpenses)
        houseExpensePayload(expense, houseId: houseId, currentUserId: currentUserId),
    ],
    'loans': [for (final loan in plan.loans) p2pLoanPayload(loan, houseId: houseId)],
    'expense_updates': [
      for (final expense in plan.expenseUpdates)
        {
          'id': expense.id,
          'amount_cents': expense.amount.cents,
          if (isUuid(expense.paymentMethodId)) 'payment_method_id': expense.paymentMethodId,
          if (isUuid(expense.paidByMemberId)) 'paid_by_id': expense.paidByMemberId,
          'paid_out_of_pocket': expense.paidOutOfPocket,
          if (expense.dueDate != null) 'due_date': _dateOnly(expense.dueDate!),
          'split_rules': splitRuleRows(expense),
        },
    ],
    'lines': [
      for (final record in plan.lineRecords)
        {
          'line_date': _dateOnly(record.line.date),
          'description': record.line.description,
          'amount_cents': record.line.amount.cents,
          'kind': record.line.kind.name,
          if (record.line.externalId != null) 'external_id': record.line.externalId,
          if (record.line.signature != null) 'signature': record.line.signature,
          if (record.title != null) 'title': record.title,
          'split_destination': _destinationToDb(record.line.destination),
          if (isUuid(record.line.categoryId)) 'category_id': record.line.categoryId,
          if (isUuid(record.line.assignedMemberId)) 'assigned_member_id': record.line.assignedMemberId,
          'decision': record.outcome.name,
          if (isUuid(record.expenseId)) 'expense_id': record.expenseId,
          if (isUuid(record.loanId)) 'loan_id': record.loanId,
          if (isUuid(record.installmentPlanId)) 'installment_plan_id': record.installmentPlanId,
          'installment_number': ?record.installmentNumber,
          if (record.alreadyImported) 'already_imported': true,
        },
    ],
    'installment_plans': [
      for (final installment in plan.installmentPlans)
        if (isUuid(installment.id) && isUuid(installment.paymentMethodId))
          {
            'id': installment.id,
            'payment_method_id': installment.paymentMethodId,
            'merchant_key': installment.merchantKey,
            'title': installment.title,
            'installments_total': installment.total,
            'installment_cents': installment.installmentAmount.cents,
            'anchor_number': installment.anchorNumber,
            'anchor_line_date': _dateOnly(installment.anchorLineDate),
            if (installment.anchorDueDate != null) 'anchor_due_date': _dateOnly(installment.anchorDueDate!),
            'destination': _destinationToDb(installment.destination),
            if (isUuid(installment.categoryId)) 'category_id': installment.categoryId,
            if (isUuid(installment.assignedMemberId)) 'assigned_member_id': installment.assignedMemberId,
            'status': installment.status.name,
          },
    ],
    'installment_links': [
      for (final link in plan.installmentLinks)
        if (isUuid(link.expenseId) && isUuid(link.planId))
          {
            'expense_id': link.expenseId,
            'plan_id': link.planId,
            'number': link.number,
            'is_forecast': link.isForecast,
          },
    ],
    'forecast_deletions': [
      for (final id in plan.forecastDeletions)
        if (isUuid(id)) id,
    ],
  };
}

class SupabaseImportRepository implements ImportRepository {
  final SupabaseClient client;
  final String Function() getCurrentHouseId;

  SupabaseImportRepository({required this.client, required this.getCurrentHouseId});

  String get _houseId => getCurrentHouseId();

  /// A mensagem do próprio banco (ciclo fechado, empréstimo já pago) vai para a tela.
  Failure _failure(String action, Object error) => error is PostgrestException
      ? ServerFailure(error.message)
      : ServerFailure('$action: $error');

  @override
  Future<void> confirmImport(ImportSession session, ImportPlan plan) async {
    try {
      await client.rpc('confirm_import', params: {
        'p_import': importPayload(
          session,
          plan,
          houseId: _houseId,
          currentUserId: client.auth.currentUser?.id,
        ),
      });
    } catch (e) {
      throw _failure('Erro ao gravar a importação', e);
    }
  }

  @override
  Future<Set<String>> importedSignatures(String paymentMethodId) async {
    if (!isUuid(paymentMethodId)) return const {};
    try {
      final rows = await client
          .from('import_lines')
          .select('signature, import_batches!inner(payment_method_id, status)')
          .eq('house_id', _houseId)
          .eq('import_batches.payment_method_id', paymentMethodId)
          .eq('import_batches.status', 'confirmed')
          .neq('decision', 'skipped')
          .not('signature', 'is', null);
      return {for (final row in rows) row['signature'] as String};
    } catch (e) {
      throw _failure('Erro ao consultar importações anteriores', e);
    }
  }

  @override
  Future<List<PriorInvoiceImport>> priorInvoiceImports({
    required String paymentMethodId,
    required DateTime dueDate,
  }) async {
    if (!isUuid(paymentMethodId)) return const [];
    try {
      final batches = await client
          .from('import_batches')
          .select('id, file_name, created_at')
          .eq('house_id', _houseId)
          .eq('payment_method_id', paymentMethodId)
          .eq('invoice_due_date', _dateOnly(dueDate))
          .eq('status', 'confirmed')
          .order('created_at');
      if (batches.isEmpty) return const [];
      final rows = await client
          .from('import_lines')
          .select('batch_id, line_date, amount_cents, kind')
          .eq('house_id', _houseId)
          .inFilter('batch_id', [for (final b in batches) b['id'] as String])
          .inFilter('kind', ['purchase', 'refund'])
          .neq('decision', 'skipped')
          .isFilter('superseded_at', null);
      return [
        for (final batch in batches)
          PriorInvoiceImport(
            batchId: batch['id'] as String,
            fileName: batch['file_name'] as String? ?? '',
            createdAt: DateTime.parse(batch['created_at'] as String).toLocal(),
            lines: [
              for (final row in rows)
                if (row['batch_id'] == batch['id'])
                  (
                    date: DateTime.parse(row['line_date'] as String),
                    cents: (row['amount_cents'] as num).toInt(),
                    isRefund: row['kind'] == 'refund',
                  ),
            ],
          ),
      ];
    } catch (e) {
      throw _failure('Erro ao consultar importações anteriores da fatura', e);
    }
  }

  @override
  Future<List<InvoiceCheckImport>> invoiceCheckImports({
    required String paymentMethodId,
    required DateTime dueDate,
  }) async {
    if (!isUuid(paymentMethodId)) return const [];
    final due = _dateOnly(dueDate);
    try {
      final batches = await client
          .from('import_batches')
          .select('id, file_name, total_cents, created_at, records_already_imported')
          .eq('house_id', _houseId)
          .eq('payment_method_id', paymentMethodId)
          .eq('invoice_due_date', due)
          .eq('status', 'confirmed')
          .order('created_at');
      if (batches.isEmpty) return const [];
      final rows = await client
          .from('import_lines')
          .select(
            'id, batch_id, line_date, description, title, amount_cents, decision, '
            'expense_id, loan_id, assigned_member_id',
          )
          .eq('house_id', _houseId)
          .inFilter('batch_id', [for (final b in batches) b['id'] as String])
          .eq('kind', 'purchase')
          .isFilter('superseded_at', null)
          .order('line_date');

      // Despesa excluída ou passada para outra fatura e empréstimo cancelado
      // não contam mais, como na fatura inteira
      final expenseIds = {for (final row in rows) ?row['expense_id'] as String?};
      final loanIds = {for (final row in rows) ?row['loan_id'] as String?};
      final gone = <String>{};
      if (expenseIds.isNotEmpty) {
        final linked = await client
            .from('house_expenses')
            .select('id, due_date, deleted_at')
            .inFilter('id', expenseIds.toList());
        final found = <String>{};
        for (final e in linked) {
          found.add(e['id'] as String);
          final moved = e['due_date'] != null && e['due_date'] != due;
          if (e['deleted_at'] != null || moved) gone.add(e['id'] as String);
        }
        gone.addAll(expenseIds.difference(found));
      }
      if (loanIds.isNotEmpty) {
        final loans = await client
            .from('p2p_loans')
            .select('id, status')
            .inFilter('id', loanIds.toList());
        final found = <String>{};
        for (final l in loans) {
          found.add(l['id'] as String);
          if (l['status'] == 'cancelled') gone.add(l['id'] as String);
        }
        gone.addAll(loanIds.difference(found));
      }

      return [
        for (final batch in batches)
          InvoiceCheckImport(
            batchId: batch['id'] as String,
            fileName: batch['file_name'] as String? ?? '',
            createdAt: DateTime.parse(batch['created_at'] as String).toLocal(),
            total: Money((batch['total_cents'] as num?)?.toInt() ?? 0),
            recordsAlreadyImported: batch['records_already_imported'] == true,
            lines: [
              for (final row in rows)
                if (row['batch_id'] == batch['id'])
                  InvoiceCheckLine(
                    id: row['id'] as String,
                    batchId: row['batch_id'] as String,
                    date: DateTime.parse(row['line_date'] as String),
                    title: (row['title'] as String?) ?? (row['description'] as String? ?? ''),
                    amount: Money((row['amount_cents'] as num).toInt()),
                    outcome: _outcomeFromDb(row['decision'] as String?),
                    expenseId: row['expense_id'] as String?,
                    loanId: row['loan_id'] as String?,
                    memberId: row['assigned_member_id'] as String?,
                    isAlive: !gone.contains(row['expense_id']) && !gone.contains(row['loan_id']),
                  ),
            ],
          ),
      ];
    } catch (e) {
      throw _failure('Erro ao conferir a fatura com a prévia', e);
    }
  }

  @override
  Future<void> resolveInvoiceDivergences(List<String> lineIds) async {
    final ids = [for (final id in lineIds) if (isUuid(id)) id];
    if (ids.isEmpty) return;
    try {
      await client.rpc('resolve_invoice_divergences', params: {'p_line_ids': ids});
    } catch (e) {
      throw _failure('Erro ao tirar as cópias da prévia', e);
    }
  }

  @override
  Future<List<ImportBatch>> getHistory({int limit = 20}) async {
    try {
      final rows = await client
          .from('import_batches')
          .select(
            'id, account_name, payment_method_id, file_name, invoice_due_date, total_cents, '
            'lines_count, status, created_at, import_lines(decision)',
          )
          .eq('house_id', _houseId)
          .order('created_at', ascending: false)
          .limit(limit);

      return [
        for (final row in rows)
          ImportBatch(
            id: row['id'] as String,
            sourceName: row['account_name'] as String? ?? '',
            paymentMethodId: row['payment_method_id'] as String?,
            fileName: row['file_name'] as String? ?? '',
            invoiceDueDate: DateTime.tryParse(row['invoice_due_date'] as String? ?? ''),
            total: Money((row['total_cents'] as num?)?.toInt() ?? 0),
            linesCount: (row['lines_count'] as num?)?.toInt() ?? 0,
            createdCount: ((row['import_lines'] as List?) ?? const [])
                .where((line) => (line as Map)['decision'] == 'created')
                .length,
            createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
            isUndone: row['status'] == 'undone',
          ),
      ];
    } catch (e) {
      throw _failure('Erro ao carregar o histórico de importações', e);
    }
  }

  @override
  Future<CardInvoiceBreakdown> cardInvoiceBreakdown({
    required String paymentMethodId,
    required DateTime dueDate,
  }) async {
    if (!isUuid(paymentMethodId)) return CardInvoiceBreakdown(lines: const [], houseExpenses: const {});
    final due = _dateOnly(dueDate);
    try {
      final batches = await client
          .from('import_batches')
          .select('id, payer_id, total_cents, created_at')
          .eq('house_id', _houseId)
          .eq('payment_method_id', paymentMethodId)
          .eq('invoice_due_date', due)
          .eq('status', 'confirmed')
          .order('created_at');
      final payerOf = {for (final b in batches) b['id'] as String: b['payer_id'] as String?};

      final lines = <InvoiceFileLine>[];
      if (payerOf.isNotEmpty) {
        final rows = await client
            .from('import_lines')
            .select(
              'batch_id, line_date, amount_cents, kind, signature, split_destination, '
              'assigned_member_id, decision, expense_id, loan_id',
            )
            .eq('house_id', _houseId)
            .inFilter('batch_id', payerOf.keys.toList())
            .inFilter('kind', ['purchase', 'refund'])
            // Cópia da prévia tirada na conferência da fatura fechada e
            // compra que a fatura fechada só registrou por já ter vindo (0135)
            .isFilter('superseded_at', null)
            .eq('already_imported', false);
        // Na ordem das importações, para a mais antiga ficar com a linha repetida
        final order = payerOf.keys.toList();
        final sorted = [...rows]
          ..sort((a, b) => order.indexOf(a['batch_id'] as String).compareTo(order.indexOf(b['batch_id'] as String)));
        // Despesa excluída ou passada para outra fatura, ou empréstimo
        // cancelado depois da importação, não conta mais (a duplicata que a
        // prévia criou, a compra que era da fatura seguinte)
        final expenseIds = {for (final row in sorted) ?row['expense_id'] as String?};
        final loanIds = {for (final row in sorted) ?row['loan_id'] as String?};
        final gone = <String>{};
        if (expenseIds.isNotEmpty) {
          final linked = await client
              .from('house_expenses')
              .select('id, due_date, deleted_at')
              .inFilter('id', expenseIds.toList());
          for (final e in linked) {
            final moved = e['due_date'] != null && e['due_date'] != due;
            if (e['deleted_at'] != null || moved) gone.add(e['id'] as String);
          }
        }
        if (loanIds.isNotEmpty) {
          final cancelled = await client
              .from('p2p_loans')
              .select('id')
              .inFilter('id', loanIds.toList())
              .eq('status', 'cancelled');
          gone.addAll([for (final l in cancelled) l['id'] as String]);
        }
        for (final row in sorted) {
          if (gone.contains(row['expense_id']) || gone.contains(row['loan_id'])) continue;
          final line = invoiceFileLineFromRow(row, payerId: payerOf[row['batch_id']]);
          if (line != null) lines.add(line);
        }
      }

      // Compras da Casa da fatura, como em getOpenCardInvoices (pagas ou não)
      final expenses = await client
          .from('house_expenses')
          .select('id, amount_cents, is_recurring')
          .eq('house_id', _houseId)
          .eq('payment_method_id', paymentMethodId)
          .eq('due_date', due)
          .isFilter('project_id', null)
          .isFilter('deleted_at', null);

      // Compras de morador lançadas à mão no cartão: empréstimo por parcela,
      // pelo plano do cartão, que sai do Caixa no dia do vencimento
      final plans = await client
          .from('installment_plans')
          .select('id')
          .eq('house_id', _houseId)
          .eq('payment_method_id', paymentMethodId);
      final planIds = [for (final p in plans) p['id'] as String];
      final linesLoans = {for (final line in lines) ?line.loanId};
      final manualLoans = <({String memberId, Money amount})>[];
      if (planIds.isNotEmpty) {
        final loans = await client
            .from('p2p_loans')
            .select('id, borrower_id, total_amount_cents')
            .eq('house_id', _houseId)
            .eq('funded_on', due)
            .neq('status', 'cancelled')
            .overlaps('installment_plan_ids', planIds);
        for (final loan in loans) {
          if (linesLoans.contains(loan['id'])) continue;
          manualLoans.add((
            memberId: loan['borrower_id'] as String,
            amount: Money((loan['total_amount_cents'] as num).toInt()),
          ));
        }
      }

      // O arquivo mais completo: a prévia e a fatura fechada têm totais diferentes
      final fileTotals = [for (final b in batches) (b['total_cents'] as num?)?.toInt() ?? 0];
      return CardInvoiceBreakdown(
        lines: lines,
        importedFileTotal: fileTotals.isEmpty ? null : Money(fileTotals.reduce((a, b) => a > b ? a : b)),
        lastFileTotal: fileTotals.isEmpty ? null : Money(fileTotals.last),
        lastFileImportedAt: batches.isEmpty ? null : DateTime.parse(batches.last['created_at'] as String).toLocal(),
        manualLoans: manualLoans,
        houseExpenses: {
          for (final e in expenses)
            if (e['is_recurring'] != true) e['id'] as String: Money((e['amount_cents'] as num).toInt()),
        },
      );
    } catch (e) {
      throw _failure('Erro ao montar a fatura inteira', e);
    }
  }

  @override
  Future<List<LoanPurchase>> purchasesOfLoan(String loanId) async {
    if (!isUuid(loanId)) return const [];
    try {
      final rows = await client
          .from('import_lines')
          .select('line_date, title, description, amount_cents, import_batches!inner(status)')
          .eq('house_id', _houseId)
          .eq('loan_id', loanId)
          .eq('import_batches.status', 'confirmed')
          .isFilter('superseded_at', null)
          .order('line_date');
      return [
        for (final row in rows)
          LoanPurchase(
            date: DateTime.parse(row['line_date'] as String),
            title: (row['title'] as String?) ?? (row['description'] as String? ?? ''),
            amount: Money((row['amount_cents'] as num).toInt()),
          ),
      ];
    } catch (e) {
      throw _failure('Erro ao carregar as compras do empréstimo', e);
    }
  }

  @override
  Future<List<InstallmentPlan>> installmentPlans(String paymentMethodId) async {
    if (!isUuid(paymentMethodId)) return const [];
    return _installmentPlans(paymentMethodId: paymentMethodId);
  }

  @override
  Future<List<InstallmentPlan>> houseInstallmentPlans() => _installmentPlans(activeOnly: true);

  @override
  Future<void> acceptInstallmentPlan(String planId) async {
    try {
      await client.rpc('accept_installment_plan', params: {'p_plan_id': planId});
    } catch (e) {
      throw _failure('Erro ao aceitar o parcelamento', e);
    }
  }

  @override
  Future<void> deleteInstallmentPurchase(String planId) async {
    try {
      await client.rpc('delete_installment_purchase', params: {'p_plan_id': planId});
    } catch (e) {
      throw _failure('Erro ao excluir a compra parcelada', e);
    }
  }

  @override
  Future<void> createInstallmentPurchase(InstallmentPurchase purchase) async {
    final plan = purchase.plan;
    final userId = client.auth.currentUser?.id;
    try {
      await client.rpc('create_installment_purchase', params: {
        'p_purchase': {
          'plan': {
            'id': plan.id,
            'house_id': _houseId,
            'payment_method_id': plan.paymentMethodId,
            'merchant_key': plan.merchantKey,
            'title': plan.title,
            'installments_total': plan.total,
            'installment_cents': plan.installmentAmount.cents,
            'anchor_number': plan.anchorNumber,
            'anchor_line_date': _dateOnly(plan.anchorLineDate),
            if (plan.anchorDueDate != null) 'anchor_due_date': _dateOnly(plan.anchorDueDate!),
            'destination': _destinationToDb(plan.destination),
            if (isUuid(plan.categoryId)) 'category_id': plan.categoryId,
            if (isUuid(plan.assignedMemberId)) 'assigned_member_id': plan.assignedMemberId,
          },
          'expenses': [
            for (final (index, expense) in purchase.expenses.indexed)
              {
                ...houseExpensePayload(expense, houseId: _houseId, currentUserId: userId),
                'installment_number': purchase.firstNumber + index,
              },
          ],
          'loans': [for (final loan in purchase.loans) p2pLoanPayload(loan, houseId: _houseId)],
          if (purchase.extraParts.isNotEmpty)
            'extra_parts': [
              for (final part in purchase.extraParts)
                houseExpensePayload(part, houseId: _houseId, currentUserId: userId),
            ],
        },
      });
    } catch (e) {
      throw _failure('Erro ao lançar a compra parcelada', e);
    }
  }

  Future<List<InstallmentPlan>> _installmentPlans({String? paymentMethodId, bool activeOnly = false}) async {
    try {
      var query = client.from('installment_plans').select().eq('house_id', _houseId);
      if (paymentMethodId != null) query = query.eq('payment_method_id', paymentMethodId);
      if (activeOnly) query = query.eq('status', 'active');
      final planRows = await query;
      // Plano cuja última parcela venceu há mais de dois meses já terminou
      final cutoff = clock.now().subtract(const Duration(days: 60));
      final rows = [
        for (final row in planRows)
          if (_lastDueOf(row)?.isBefore(cutoff) != true) row,
      ];
      if (rows.isEmpty) return const [];
      final ids = [for (final row in rows) row['id'] as String];

      final expenseRows = await client
          .from('house_expenses')
          .select('*, house_expense_items(*), split_rules(*)')
          .eq('house_id', _houseId)
          .inFilter('installment_plan_id', ids)
          .isFilter('deleted_at', null);
      final lineRows = await client
          .from('import_lines')
          .select('installment_plan_id, installment_number, import_batches!inner(status)')
          .eq('house_id', _houseId)
          .inFilter('installment_plan_id', ids)
          .eq('import_batches.status', 'confirmed')
          .neq('decision', 'skipped');

      final parcels = <String, Map<int, InstallmentParcel>>{};
      for (final row in expenseRows) {
        final number = (row['installment_number'] as num?)?.toInt();
        if (number == null) continue;
        parcels.putIfAbsent(row['installment_plan_id'] as String, () => {})[number] =
            InstallmentParcel(
          expense: houseExpenseFromRow(row),
          isForecast: row['is_forecast'] as bool? ?? false,
        );
      }
      final imported = <String, Set<int>>{};
      for (final row in lineRows) {
        final number = (row['installment_number'] as num?)?.toInt();
        if (number == null) continue;
        imported.putIfAbsent(row['installment_plan_id'] as String, () => {}).add(number);
      }

      return [
        for (final row in rows)
          InstallmentPlan(
            id: row['id'] as String,
            paymentMethodId: row['payment_method_id'] as String,
            merchantKey: row['merchant_key'] as String,
            title: row['title'] as String,
            total: (row['installments_total'] as num).toInt(),
            installmentAmount: Money((row['installment_cents'] as num).toInt()),
            anchorNumber: (row['anchor_number'] as num).toInt(),
            anchorLineDate: DateTime.parse(row['anchor_line_date'] as String),
            anchorDueDate: DateTime.tryParse(row['anchor_due_date'] as String? ?? ''),
            destination: _destinationFromDb(row['destination'] as String?),
            categoryId: row['category_id'] as String?,
            assignedMemberId: row['assigned_member_id'] as String?,
            status: _planStatusFromDb(row['status'] as String?),
            origin: row['origin'] == 'manual' ? InstallmentPlanOrigin.manual : InstallmentPlanOrigin.import,
            acceptedBy: row['accepted_by'] as String?,
            parcels: parcels[row['id']] ?? const {},
            importedNumbers: imported[row['id']] ?? const {},
          ),
      ];
    } catch (e) {
      throw _failure('Erro ao carregar as compras parceladas', e);
    }
  }

  static DateTime? _lastDueOf(Map<String, dynamic> row) {
    final anchorDue = DateTime.tryParse(row['anchor_due_date'] as String? ?? '');
    if (anchorDue == null) return null;
    return addMonths(
      anchorDue,
      (row['installments_total'] as num).toInt() - (row['anchor_number'] as num).toInt(),
    );
  }

  @override
  Future<void> undoImport(String batchId) async {
    try {
      await client.rpc('undo_import', params: {'p_batch_id': batchId});
    } catch (e) {
      throw _failure('Erro ao desfazer a importação', e);
    }
  }

  @override
  Future<List<ImportRule>> getRules(String paymentMethodId) async {
    if (!isUuid(paymentMethodId)) return const [];
    try {
      final rows = await client
          .from('import_rules')
          .select('id, match_key, merchant_name, destination, category_id, assigned_member_id')
          .eq('house_id', _houseId)
          .eq('payment_method_id', paymentMethodId)
          .order('merchant_name');
      return [
        for (final row in rows)
          ImportRule(
            id: row['id'] as String,
            matchKey: row['match_key'] as String,
            merchantName: row['merchant_name'] as String,
            destination: _destinationFromDb(row['destination'] as String?),
            categoryId: row['category_id'] as String?,
            assignedMemberId: row['assigned_member_id'] as String?,
          ),
      ];
    } catch (e) {
      throw _failure('Erro ao carregar as regras aprendidas', e);
    }
  }

  @override
  Future<void> saveRules(String paymentMethodId, List<ImportRule> rules) async {
    if (rules.isEmpty || !isUuid(paymentMethodId)) return;
    try {
      await client.from('import_rules').upsert(
        [
          for (final rule in rules)
            {
              'house_id': _houseId,
              'payment_method_id': paymentMethodId,
              'match_key': rule.matchKey,
              'merchant_name': rule.merchantName,
              'destination': _destinationToDb(rule.destination),
              'category_id': isUuid(rule.categoryId) ? rule.categoryId : null,
              'assigned_member_id': isUuid(rule.assignedMemberId) ? rule.assignedMemberId : null,
              'updated_at': clock.now().toUtc().toIso8601String(),
            },
        ],
        onConflict: 'house_id,payment_method_id,match_key',
      );
    } catch (e) {
      throw _failure('Erro ao guardar as regras aprendidas', e);
    }
  }

  @override
  Future<void> deleteRule(String ruleId) async {
    try {
      await client.from('import_rules').delete().eq('id', ruleId);
    } catch (e) {
      throw _failure('Erro ao excluir a regra', e);
    }
  }
}
