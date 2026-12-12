import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/domain/value_objects/financial_cycle.dart';
import '../../../../core/domain/value_objects/money.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../finance/presentation/cubit/finance_cubit.dart';
import '../../../settlement/domain/entities/settlement_summary.dart';
import '../../../settlement/domain/repositories/settlement_repository.dart';
import '../../domain/services/cycle_loan_settlement.dart';
import '../cubit/p2p_cubit.dart';

/// "Baixar empréstimos do ciclo" (0127): quita de uma vez as parcelas que o
/// Fechamento do Ciclo cobraria, sem esperar o fechamento. Empréstimos sem
/// data ou fora do ciclo não aparecem.
class CycleLoanSettlementSheet extends StatefulWidget {
  /// Ciclo das parcelas (padrão: o ciclo de hoje).
  final FinancialCycle? cycle;

  /// Aporte acima da meta de cada morador (padrão: lido do fechamento do ciclo).
  final Future<Map<String, Money>> Function(FinancialCycle cycle)? loadContributionExcess;

  const CycleLoanSettlementSheet({super.key, this.cycle, this.loadContributionExcess});

  @override
  State<CycleLoanSettlementSheet> createState() => _CycleLoanSettlementSheetState();
}

class _CycleLoanSettlementSheetState extends State<CycleLoanSettlementSheet> {
  late final FinancialCycle _cycle;
  late final List<CycleLoanItem> _items;
  late final Map<String, String> _memberNames;
  final Set<String> _selected = {};
  CycleLoanSource _source = CycleLoanSource.separate;

  /// Aporte acima da meta por morador; null enquanto carrega ou sem leitura.
  Map<String, Money>? _available;
  String? _availableError;
  bool _loadingAvailable = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    FinanceCubit? finance;
    try {
      finance = context.read<FinanceCubit>();
    } catch (_) {}
    _cycle = widget.cycle ??
        finance?.cycleSchedule.cycleFor(clock.now()) ??
        FinancialCycle.fromDate(date: clock.now(), cycleStartDay: FinanceCubit.defaultCycleStartDay);
    final members = finance?.state.members ?? const [];
    _memberNames = {for (final m in members) m.id: m.name};
    final p2p = context.read<P2PCubit>().state;
    final me = members.where((m) => m.id == p2p.currentUserId).firstOrNull;
    _items = CycleLoanSettlement.eligible(
      p2p.allLoans,
      _cycle,
      currentUserId: p2p.currentUserId,
      isHouseAdmin: me != null && (me.role == 'owner' || me.role == 'admin'),
    );
    _selected.addAll(_items.map((i) => i.installment.id));
  }

  bool get _anyFromContribution => _items.any((i) => i.payableFromContribution);

  List<CycleLoanItem> get _chosen => [
        for (final item in _items)
          if (_selected.contains(item.installment.id) &&
              (_source == CycleLoanSource.separate || item.payableFromContribution))
            item,
      ];

  Money get _total => Money(_chosen.fold<int>(0, (acc, i) => acc + i.amount.cents));

  Map<String, Money> get _over => _source == CycleLoanSource.contribution && _available != null
      ? CycleLoanSettlement.overContribution(_chosen, _available!)
      : const {};

  String _name(String memberId) => _memberNames[memberId] ?? 'Morador';

  Future<Map<String, Money>> _defaultContributionExcess(FinancialCycle cycle) async {
    final summary = await sl<SettlementRepository>().getSettlementSummary(cycle);
    if (summary.status == SettlementStatus.settled) {
      throw StateError('Este ciclo já foi fechado.');
    }
    return {
      for (final b in summary.memberBalances)
        b.memberId: Money(math.max(0, b.contributionPaid.cents - b.contributionDue.cents)),
    };
  }

  Future<void> _selectSource(CycleLoanSource source) async {
    setState(() => _source = source);
    if (source != CycleLoanSource.contribution || _available != null || _loadingAvailable) return;
    setState(() {
      _loadingAvailable = true;
      _availableError = null;
    });
    try {
      final loader = widget.loadContributionExcess ?? _defaultContributionExcess;
      final available = await loader(_cycle);
      if (!mounted) return;
      setState(() => _available = available);
    } catch (e) {
      if (!mounted) return;
      setState(() => _availableError = e is StateError
          ? e.message
          : 'Não foi possível calcular o aporte acima da meta. Tente de novo.');
    } finally {
      if (mounted) setState(() => _loadingAvailable = false);
    }
  }

  bool get _canConfirm =>
      !_saving &&
      _chosen.isNotEmpty &&
      (_source == CycleLoanSource.separate || (_available != null && _over.isEmpty));

  Future<void> _confirm() async {
    final chosen = _chosen;
    final total = _total;
    final fromContribution = _source == CycleLoanSource.contribution;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Baixar empréstimos?'),
        content: Text(
          fromContribution
              ? 'Vai baixar ${chosen.length} parcela(s), total de ${total.formatted}, usando o aporte já feito neste ciclo. '
                  'No fechamento, esse valor sai do aporte de quem pagou. Dá para estornar depois no histórico do empréstimo.'
              : 'Vai registrar o pagamento de ${chosen.length} parcela(s), total de ${total.formatted}, feito à parte. '
                  'Dá para estornar depois no histórico do empréstimo.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Baixar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final error = await context.read<P2PCubit>().settleCycleLoans(_cycle, chosen, _source);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error == null) {
      try {
        context.read<FinanceCubit>().loadCycleData();
      } catch (_) {}
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text('${chosen.length} parcela(s) baixada(s), total de ${total.formatted}. ✅')),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Não foi possível baixar'),
        content: Text(error),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dateFmt = DateFormat('dd/MM');
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Baixar empréstimos do ciclo',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Ciclo ${_cycle.formattedPeriod}. Só as parcelas que o fechamento cobraria; sem data ou fora do ciclo ficam de fora.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 12),
            if (_items.isEmpty)
              const Padding(
                key: Key('cycle_loans_empty'),
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('Nenhuma parcela para baixar neste ciclo 🎉')),
              )
            else ...[
              if (_anyFromContribution) ...[
                const Text('De onde veio o dinheiro?', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                SegmentedButton<CycleLoanSource>(
                  key: const Key('cycle_loans_source'),
                  segments: const [
                    ButtonSegment(value: CycleLoanSource.separate, label: Text('Pix à parte')),
                    ButtonSegment(value: CycleLoanSource.contribution, label: Text('Já veio no aporte')),
                  ],
                  selected: {_source},
                  onSelectionChanged: (s) => _selectSource(s.first),
                ),
                const SizedBox(height: 8),
                if (_source == CycleLoanSource.contribution) _buildContributionInfo(),
              ],
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final item in _items)
                      CheckboxListTile(
                        key: Key('cycle_loan_${item.installment.id}'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: _selected.contains(item.installment.id) &&
                            (_source == CycleLoanSource.separate || item.payableFromContribution),
                        onChanged: _source == CycleLoanSource.contribution && !item.payableFromContribution
                            ? null
                            : (v) => setState(() {
                                  if (v == true) {
                                    _selected.add(item.installment.id);
                                  } else {
                                    _selected.remove(item.installment.id);
                                  }
                                }),
                        title: Text(item.loan.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${_name(item.loan.borrowerMemberId)} → '
                          '${item.loan.isHouseLender ? 'Caixa da Casa' : _name(item.loan.lenderMemberId)}'
                          ' • parcela ${item.installment.number}/${item.loan.installments.length}'
                          ' • vence ${dateFmt.format(item.installment.dueDate)}'
                          '${_source == CycleLoanSource.contribution && !item.payableFromContribution ? ' • só Pix à parte' : ''}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        secondary: Text(item.amount.formatted, style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                  ],
                ),
              ),
              const Divider(),
              Row(
                children: [
                  const Text('Total', style: TextStyle(fontWeight: FontWeight.bold)),
                  const Spacer(),
                  Text(
                    _total.formatted,
                    key: const Key('cycle_loans_total'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  key: const Key('cycle_loans_confirm'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.done_all_rounded),
                  label: const Text('Baixar selecionados', style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: _canConfirm ? _confirm : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildContributionInfo() {
    if (_loadingAvailable) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(),
      );
    }
    if (_availableError != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(_availableError!, style: const TextStyle(color: AppColors.debtRed, fontSize: 12)),
      );
    }
    final available = _available ?? const {};
    final over = _over;
    final borrowers = CycleLoanSettlement.totalsByBorrower(_chosen).keys;
    return Container(
      key: const Key('cycle_loans_contribution_info'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: (over.isEmpty ? AppColors.primary : AppColors.debtRed).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Só empréstimos com o Caixa, até o aporte acima da meta de hoje. Se a meta subir até o fechamento, a diferença vira aporte a pagar.',
            style: TextStyle(fontSize: 11),
          ),
          for (final id in borrowers)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                over.containsKey(id)
                    ? '${_name(id)}: aporte acima da meta ${(available[id] ?? const Money.zero()).formatted}, faltam ${over[id]!.formatted}. Desmarque parcelas ou use Pix à parte.'
                    : '${_name(id)}: aporte acima da meta ${(available[id] ?? const Money.zero()).formatted}.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: over.containsKey(id) ? AppColors.debtRed : null,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
