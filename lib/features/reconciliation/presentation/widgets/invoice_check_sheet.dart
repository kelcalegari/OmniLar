import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/domain/value_objects/money.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/repositories/import_repository.dart';
import '../../domain/services/invoice_check.dart';

/// Confere a fatura fechada (a importação mais recente da fatura) com a
/// prévia importada antes: compra lançada pelas duas, valor lido diferente e
/// o que só a prévia tem, com a opção de tirar as cópias da prévia.
class InvoiceCheckSheet extends StatefulWidget {
  final String paymentMethodId;
  final DateTime dueDate;
  final String sourceName;

  /// Nomes dos moradores, pelo id (devedor dos empréstimos).
  final Map<String, String> memberNames;
  final ImportRepository? repository;

  /// Chamado depois que alguma cópia da prévia sai.
  final VoidCallback? onResolved;

  const InvoiceCheckSheet({
    super.key,
    required this.paymentMethodId,
    required this.dueDate,
    required this.sourceName,
    this.memberNames = const {},
    this.repository,
    this.onResolved,
  });

  /// Abre a conferência; devolve true se alguma cópia da prévia saiu.
  static Future<bool> show(
    BuildContext context, {
    required String paymentMethodId,
    required DateTime dueDate,
    required String sourceName,
    Map<String, String> memberNames = const {},
  }) async {
    var changed = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => InvoiceCheckSheet(
        paymentMethodId: paymentMethodId,
        dueDate: dueDate,
        sourceName: sourceName,
        memberNames: memberNames,
        onResolved: () => changed = true,
      ),
    );
    return changed;
  }

  @override
  State<InvoiceCheckSheet> createState() => _InvoiceCheckSheetState();
}

class _InvoiceCheckSheetState extends State<InvoiceCheckSheet> {
  static final _day = DateFormat('dd/MM');

  InvoiceCheck? _check;
  String? _error;
  bool _busy = false;

  ImportRepository get _repository => widget.repository ?? sl<ImportRepository>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final imports = await _repository.invoiceCheckImports(
        paymentMethodId: widget.paymentMethodId,
        dueDate: widget.dueDate,
      );
      if (!mounted) return;
      setState(() {
        _check = InvoiceCheck.compare(imports);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _resolve(List<InvoiceDivergence> divergences) async {
    if (divergences.isEmpty) return;
    final loans = divergences.where((d) => d.isLoan).length;
    final expenses = divergences.length - loans;
    final total = divergences.fold(const Money.zero(), (acc, d) => acc + d.preview.amount);
    final parts = [
      if (expenses > 0) expenses == 1 ? '1 despesa da prévia é excluída' : '$expenses despesas da prévia são excluídas',
      if (loans > 0)
        loans == 1
            ? '1 compra sai do empréstimo (que é cancelado se não sobrar nada)'
            : '$loans compras saem dos empréstimos (cancelados se não sobrar nada)',
    ];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          divergences.length == 1 ? 'Tirar a cópia da prévia?' : 'Tirar ${divergences.length} cópias da prévia?',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: Text('${parts.join(' e ')}: ${total.format()} a menos no app. A fatura fechada fica como está.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(
            key: const Key('invoice_check_confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Tirar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await _repository.resolveInvoiceDivergences([for (final d in divergences) d.preview.id]);
      widget.onResolved?.call();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: AppColors.debtRed));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  String _member(String? id) => id == null ? 'morador' : widget.memberNames[id] ?? 'morador';

  String _what(InvoiceCheckLine line) =>
      line.loanId != null ? 'empréstimo de ${_member(line.memberId)}' : 'despesa da Casa';

  @override
  Widget build(BuildContext context) {
    final check = _check;
    return PopScope(
      canPop: !_busy,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Fatura fechada × prévia',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Fechar',
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            Text(
              '${widget.sourceName} • vence em ${_day.format(widget.dueDate)}',
              style: const TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            if (_error != null)
              _note(_error!, AppColors.debtRed, Icons.error_outline_rounded)
            else if (check == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              ..._content(check),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(InvoiceCheck check) {
    if (!check.hasPreview) {
      return [
        _note(
          'Esta fatura só foi importada uma vez: não há prévia para comparar.',
          AppColors.primary,
          Icons.info_outline_rounded,
        ),
      ];
    }
    final closed = check.closed!;
    final previews = check.previews;
    final header = Text(
      'Fatura fechada: ${closed.fileName.isEmpty ? 'importada' : closed.fileName} em ${_day.format(closed.createdAt)}, '
      '${closed.total.format()}. '
      '${previews.length == 1 ? 'Prévia: ${previews.first.fileName.isEmpty ? 'importada' : previews.first.fileName} em ${_day.format(previews.first.createdAt)}.' : '${previews.length} prévias antes dela.'}',
      style: const TextStyle(fontSize: 12),
    );
    if (check.divergences.isEmpty) {
      return [
        header,
        const SizedBox(height: 12),
        if (check.closedIsLegacy)
          _note(
            'A fatura fechada foi importada antes desta conferência existir: só dá para ver compras lançadas duas vezes.',
            AppColors.primary,
            Icons.info_outline_rounded,
            key: const Key('invoice_check_legacy'),
          ),
        _note(
          'A prévia bate com a fatura fechada: nenhuma compra lançada duas vezes.',
          AppColors.creditGreen,
          Icons.check_circle_outline_rounded,
          key: const Key('invoice_check_ok'),
        ),
      ];
    }

    final resolvable = check.resolvable;
    final legacy = check.closedIsLegacy
        ? _note(
            'A fatura fechada foi importada antes desta conferência existir: daqui só saem as compras lançadas duas vezes. '
            'Compras que só a prévia tem não aparecem, porque a importação não registrava o que já tinha vindo.',
            AppColors.primary,
            Icons.info_outline_rounded,
            key: const Key('invoice_check_legacy'),
          )
        : null;
    final groups = <InvoiceDivergenceKind, List<InvoiceDivergence>>{};
    for (final d in check.divergences) {
      groups.putIfAbsent(d.kind, () => []).add(d);
    }
    return [
      header,
      const SizedBox(height: 12),
      ?legacy,
      _note(
        resolvable.isEmpty
            ? 'A prévia diverge da fatura fechada em ${_count(check.divergences.length)}. Ajuste à mão o que está abaixo.'
            : 'A prévia diverge da fatura fechada em ${_count(check.divergences.length)}. '
                  'Tirando as cópias da prévia, o app soma ${check.resolvableExtra.format()} a menos.',
        AppColors.folegoWarning,
        Icons.warning_amber_rounded,
        key: const Key('invoice_check_summary'),
      ),
      if (resolvable.isNotEmpty)
        FilledButton.icon(
          key: const Key('invoice_check_resolve_all'),
          onPressed: _busy ? null : () => _resolve(resolvable),
          icon: const Icon(Icons.cleaning_services_rounded),
          label: Text(
            resolvable.length == 1 ? 'Tirar a cópia da prévia' : 'Tirar as ${resolvable.length} cópias da prévia',
          ),
        ),
      for (final kind in InvoiceDivergenceKind.values)
        if (groups[kind] case final items?) ...[
          const SizedBox(height: 16),
          Text(_titleOf(kind), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          Text(_hintOf(kind), style: const TextStyle(fontSize: 12, color: Colors.grey)),
          for (final d in items) _row(d),
        ],
    ];
  }

  static String _count(int n) => n == 1 ? '1 compra' : '$n compras';

  static String _titleOf(InvoiceDivergenceKind kind) => switch (kind) {
    InvoiceDivergenceKind.duplicate => 'Lançadas duas vezes',
    InvoiceDivergenceKind.amountDiffers => 'Valor lido diferente',
    InvoiceDivergenceKind.onlyInPreview => 'Só na prévia',
  };

  static String _hintOf(InvoiceDivergenceKind kind) => switch (kind) {
    InvoiceDivergenceKind.duplicate => 'Mesma data e valor: a prévia e a fatura fechada lançaram cada uma a sua.',
    InvoiceDivergenceKind.amountDiffers => 'A prévia leu outro valor para a compra; vale o da fatura fechada.',
    InvoiceDivergenceKind.onlyInPreview =>
      'Não estão na fatura fechada: podem ter ido para a próxima fatura ou ter sido canceladas.',
  };

  Widget _row(InvoiceDivergence d) {
    final preview = d.preview;
    final closed = d.closed;
    final detail = switch (d.kind) {
      InvoiceDivergenceKind.duplicate => 'Prévia: ${_what(preview)}. A fatura fechada também tem "${closed!.title}".',
      InvoiceDivergenceKind.amountDiffers =>
        'Prévia: ${preview.amount.format()} (${_what(preview)}). Fatura fechada: ${closed!.amount.format()}'
            ' em ${_day.format(closed.date)}, "${closed.title}".'
            '${d.canResolve
                ? ''
                : !d.closedIsComplete
                ? ' Confira se é a mesma compra e, se for, exclua a da prévia à mão.'
                : ' A fatura fechada não lançou esta compra: corrija o valor para ${closed.amount.format()} à mão.'}',
      InvoiceDivergenceKind.onlyInPreview => 'Prévia: ${_what(preview)}.',
    };
    return Padding(
      key: Key('invoice_check_row_${preview.id}'),
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${preview.title} • ${_day.format(preview.date)} • ${preview.amount.format()}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                Text(detail, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
          if (d.canResolve)
            TextButton(
              key: Key('invoice_check_resolve_${preview.id}'),
              onPressed: _busy ? null : () => _resolve([d]),
              child: const Text('Tirar'),
            ),
        ],
      ),
    );
  }

  Widget _note(String text, Color color, IconData icon, {Key? key}) => Container(
    key: key,
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );
}
