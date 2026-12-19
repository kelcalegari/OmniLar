import 'package:clock/clock.dart';
import 'bill_code_field.dart';
import 'card_invoice_breakdown_view.dart';
import '../../domain/entities/card_invoice_breakdown.dart';
import '../../domain/services/pending_payment.dart';
import '../../../../core/domain/value_objects/cycle_schedule.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/domain/value_objects/financial_cycle.dart';
import '../../../../core/domain/value_objects/money.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/entities/card_invoice.dart';
import '../../domain/entities/payment_method.dart';
import '../../domain/entities/third_party_receipt.dart';
import '../../domain/repositories/finance_repository.dart';
import '../cubit/finance_cubit.dart';
import '../../../support/domain/entities/help_topic.dart';
import '../../../support/presentation/widgets/help_tip.dart';

/// Registra (ou desfaz) o dia em que a fatura de um cartão foi paga. As compras
/// daquela fatura contam no ciclo desse dia, e não no do vencimento.
class CardInvoicePaymentSheet extends StatefulWidget {
  final PaymentMethod card;
  final FinanceRepository repository;
  final FinanceCubit financeCubit;
  /// Calendário de ciclos da casa (sabe das trocas do dia de início).
  final CycleSchedule cycleSchedule;

  /// Informa se o ciclo já foi fechado: mexer em fatura de ciclo fechado
  /// tiraria as compras de um acerto já feito ou as cobraria duas vezes.
  final Future<bool> Function(FinancialCycle cycle) isCycleClosed;

  /// Vencimento da fatura que já vem escolhida (a aberta pela Casa).
  final DateTime? initialDueDate;

  /// Nomes dos moradores, para dizer de quem é o bolso.
  final Map<String, String> memberNames;

  /// Carrega a fatura inteira de um vencimento, para conferir com o banco.
  final Future<CardInvoiceBreakdown> Function(DateTime dueDate)? loadBreakdown;

  const CardInvoicePaymentSheet({
    super.key,
    required this.card,
    required this.repository,
    required this.financeCubit,
    required this.cycleSchedule,
    required this.isCycleClosed,
    this.initialDueDate,
    this.memberNames = const {},
    this.loadBreakdown,
  });

  @override
  State<CardInvoicePaymentSheet> createState() => _CardInvoicePaymentSheetState();
}

class _CardInvoicePaymentSheetState extends State<CardInvoicePaymentSheet> {
  static final _dayFormat = DateFormat('dd/MM/yyyy');

  late Future<({List<CardInvoice> open, List<CardInvoice> paid})> _invoices = _load();
  CardInvoice? _selected;
  DateTime _paidOn = clock.now();
  bool _busy = false;

  late final List<InvoicePaymentOption> _options = invoicePaymentOptions(
    widget.card,
    widget.financeCubit.state.paymentMethods,
    memberNames: widget.memberNames,
    usualPayerId: widget.card.usualInvoicePayerId,
  );

  /// Meio escolhido para pagar a fatura.
  late String _optionKey = _options.first.key;

  /// Repasses de terceiros guardados que podem ir para esta fatura: os do
  /// cartão e os sem cartão definido.
  late final List<ThirdPartyReceipt> _receipts = widget.financeCubit.state.heldThirdPartyReceipts
      .where((r) => r.fitsCard(widget.card.id))
      .toList();

  /// Repasses marcados para usar no pagamento: de saída, os deste cartão.
  late final Set<String> _receiptIds = {
    for (final r in _receipts)
      if (r.paymentMethodId == widget.card.id) r.id,
  };

  bool get _paidByHouse =>
      _options.where((o) => o.key == _optionKey).firstOrNull?.byHouse ?? widget.card.ownerMemberId == null;

  Future<({List<CardInvoice> open, List<CardInvoice> paid})> _load() async {
    final open = await widget.repository.getOpenCardInvoices(widget.card.id);
    final paid = await widget.repository.getPaidCardInvoices(widget.card.id);
    return (open: open, paid: paid);
  }

  FinancialCycle _cycleOf(DateTime date) => widget.cycleSchedule.cycleFor(date);

  /// Primeiro ciclo já fechado entre [dates], ou null se todos estão abertos.
  Future<FinancialCycle?> _firstClosedCycle(List<DateTime> dates) async {
    for (final cycle in dates.map(_cycleOf).toSet()) {
      if (await widget.isCycleClosed(cycle)) return cycle;
    }
    return null;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.debtRed),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _paidOn,
      firstDate: DateTime(_paidOn.year - 1),
      lastDate: clock.now(),
    );
    if (picked != null) setState(() => _paidOn = picked);
  }

  Future<void> _run({
    required List<DateTime> affectedDates,
    required Future<bool> Function() action,
    required String successMessage,
    required bool closeOnSuccess,
  }) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      final closedCycle = await _firstClosedCycle(affectedDates);
      if (!mounted) return;
      if (closedCycle != null) {
        _showError(
          'O ciclo ${closedCycle.label} já foi fechado. Reabra esse ciclo no '
          'Fechamento para alterar o pagamento desta fatura.',
        );
        return;
      }

      final ok = await action();
      if (!mounted) return;
      if (!ok) {
        _showError(
          widget.financeCubit.state.errorMessage ?? 'Não foi possível concluir a operação.',
        );
        return;
      }

      messenger.showSnackBar(SnackBar(content: Text(successMessage)));
      if (closeOnSuccess) {
        navigator.pop();
      } else {
        setState(() {
          _selected = null;
          _invoices = _load();
        });
      }
    } catch (e) {
      if (mounted) _showError('Não foi possível verificar o ciclo: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(CardInvoice invoice) => _run(
    // Nem o ciclo de onde as compras saem nem o de destino podem estar fechados
    affectedDates: [invoice.dueDate, _paidOn],
    action: () => widget.financeCubit.payCardInvoice(
      paymentMethodId: invoice.paymentMethodId,
      invoiceDueDate: invoice.dueDate,
      paidAt: _paidOn,
      paidByHouse: _paidByHouse,
      thirdPartyReceiptIds: _receiptIds.toList(),
    ),
    successMessage:
        'Pagamento da fatura registrado em ${_dayFormat.format(_paidOn)}. '
        'As compras contam no ciclo ${_cycleOf(_paidOn).label}.'
        '${_receiptIds.isEmpty ? '' : ' ${_receiptsOutcome()}'}',
    closeOnSuccess: true,
  );

  Money get _chosenReceiptsTotal =>
      ThirdPartyReceipt.total(_receipts.where((r) => _receiptIds.contains(r.id)));

  /// O que acontece com os repasses marcados, conforme quem paga a fatura.
  String _receiptsOutcome() {
    final total = _chosenReceiptsTotal.formatted;
    if (_paidByHouse) return 'Os $total de repasse saem da caixinha para pagar a fatura.';
    final owner = widget.memberNames[widget.card.ownerMemberId] ?? 'titular';
    return 'Repasse $total a $owner: o valor sai da caixinha.';
  }

  String _vaultName(String vaultId) =>
      widget.financeCubit.state.savingsVaults.where((v) => v.id == vaultId).firstOrNull?.name ?? 'caixinha';

  List<Widget> _receiptsSection() => [
        const SizedBox(height: 12),
        const Text(
          'Repasses de terceiros',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const Text(
          'Dinheiro de fora guardado em caixinha para esta fatura. O marcado sai da caixinha junto com o pagamento.',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
        for (final receipt in _receipts)
          CheckboxListTile(
            key: ValueKey('invoice_receipt_${receipt.id}'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: _receiptIds.contains(receipt.id),
            onChanged: _busy
                ? null
                : (checked) => setState(() {
                      if (checked == true) {
                        _receiptIds.add(receipt.id);
                      } else {
                        _receiptIds.remove(receipt.id);
                      }
                    }),
            title: Text('${receipt.payerName} • ${receipt.amount.formatted}'),
            subtitle: Text(
              '${_dayFormat.format(receipt.receivedOn)} • ${_vaultName(receipt.vaultId)}'
              '${receipt.paymentMethodId == null ? ' • sem cartão definido' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        if (_receiptIds.isNotEmpty)
          Text(
            _receiptsOutcome(),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
      ];

  Future<void> _undo(CardInvoice invoice) => _run(
    affectedDates: [invoice.dueDate, invoice.paidAt!],
    action: () => widget.financeCubit.undoCardInvoicePayment(
      paymentMethodId: invoice.paymentMethodId,
      invoiceDueDate: invoice.dueDate,
    ),
    successMessage:
        'Pagamento desfeito. As compras voltam a contar no ciclo '
        '${_cycleOf(invoice.dueDate).label}. Repasses usados nesta fatura voltam para a caixinha.',
    closeOnSuccess: false,
  );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: FutureBuilder<({List<CardInvoice> open, List<CardInvoice> paid})>(
          future: _invoices,
          builder: (context, snapshot) {
            final open = snapshot.data?.open ?? const <CardInvoice>[];
            final paid = snapshot.data?.paid ?? const <CardInvoice>[];
            final initial = widget.initialDueDate;
            final selected = _selected ??
                (initial == null
                    ? null
                    : open
                        .where((i) =>
                            i.dueDate.year == initial.year &&
                            i.dueDate.month == initial.month &&
                            i.dueDate.day == initial.day)
                        .firstOrNull) ??
                open.firstOrNull;
            final owner = widget.memberNames[widget.card.ownerMemberId] ?? 'titular';

            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Pagamento da fatura • ${widget.card.name}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const HelpTip(HelpTopics.invoicePayment),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'As compras de uma fatura contam no ciclo do vencimento. '
                    'Se você pagou antes, registre o dia: elas passam a contar no ciclo em que foram pagas.',
                    style: TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  if (snapshot.connectionState != ConnectionState.done)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (snapshot.hasError)
                    Text(
                      'Não foi possível carregar as faturas: ${snapshot.error}',
                      style: const TextStyle(color: AppColors.debtRed),
                    )
                  else ...[
                    if (open.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('Nenhuma fatura em aberto para este cartão.'),
                      )
                    else ...[
                      for (final invoice in open)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            invoice == selected
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            color: invoice == selected ? AppColors.primary : Colors.grey,
                          ),
                          title: Text(
                            'Vence em ${_dayFormat.format(invoice.dueDate)} • ${invoice.total.formatted}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            invoice.importOnly
                                ? 'Fatura importada sem compra da casa: registre quem pagou'
                                : '${invoice.purchasesCount} ${invoice.purchasesCount == 1 ? 'compra' : 'compras'} • '
                                    'hoje conta no ciclo ${_cycleOf(invoice.dueDate).label}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onTap: _busy ? null : () => setState(() => _selected = invoice),
                        ),
                      if (selected != null && widget.loadBreakdown != null)
                        CardInvoiceBreakdownLoader(
                          key: ValueKey('sheet_breakdown_${selected.dueDate}'),
                          reloadKey: selected.dueDate,
                          load: () => widget.loadBreakdown!(selected.dueDate),
                          builder: (context, breakdown) => breakdown == null
                              ? const SizedBox.shrink()
                              : CardInvoiceBreakdownView(breakdown: breakdown, memberNames: widget.memberNames),
                        ),
                      if (selected != null) ...[
                        const SizedBox(height: 4),
                        BillCodeField(
                          key: ValueKey('invoice_code_${selected.dueDate}'),
                          code: widget.financeCubit.state.invoiceCodeFor(selected.paymentMethodId, selected.dueDate),
                          enabled: !_busy,
                          onSave: (line) => widget.financeCubit.saveCardInvoiceCode(
                            paymentMethodId: selected.paymentMethodId,
                            invoiceDueDate: selected.dueDate,
                            barcode: line,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickDate,
                        icon: const Icon(Icons.event_rounded, size: 18),
                        label: Text('Paga em ${_dayFormat.format(_paidOn)}'),
                      ),
                      const SizedBox(height: 12),
                      const Text('Meio de pagamento', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      DropdownButton<String>(
                        key: const Key('invoice_payment_method'),
                        isExpanded: true,
                        value: _optionKey,
                        onChanged: _busy ? null : (key) => setState(() => _optionKey = key ?? _optionKey),
                        items: [
                          for (final option in _options)
                            DropdownMenuItem(value: option.key, child: Text(option.label, overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                      Text(
                        _paidByHouse
                            ? 'Paga pela casa: sai do caixa, sem reembolso. Em fatura importada, os gastos pessoais '
                                'e os de outros moradores viram dívida com o Caixa.'
                            : 'Paga por $owner, que é reembolsado no fechamento do ciclo.',
                        style: const TextStyle(fontSize: 12),
                      ),
                      if (_receipts.isNotEmpty) ..._receiptsSection(),
                      const SizedBox(height: 8),
                      Text(
                        'Com essa data, a fatura conta no ciclo ${_cycleOf(_paidOn).label}.',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _busy || selected == null ? null : () => _save(selected),
                        child: Text(_busy ? 'Aguarde...' : 'Registrar pagamento'),
                      ),
                    ],
                    if (paid.isNotEmpty) ...[
                      const Divider(height: 32),
                      const Text(
                        'Pagamentos registrados',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      for (final invoice in paid)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Vence em ${_dayFormat.format(invoice.dueDate)} • ${invoice.total.formatted}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            'Paga em ${_dayFormat.format(invoice.paidAt!)} • '
                            '${invoice.importOnly ? 'fatura importada sem compra da casa' : 'conta no ciclo ${_cycleOf(invoice.paidAt!).label}'}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: TextButton(
                            onPressed: _busy ? null : () => _undo(invoice),
                            child: const Text('Desfazer'),
                          ),
                        ),
                    ],
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
