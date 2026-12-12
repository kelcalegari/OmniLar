import 'package:flutter/material.dart';
import '../../../../core/domain/value_objects/money.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/entities/card_invoice_breakdown.dart';

/// Carrega a fatura inteira uma vez por [reloadKey] e entrega ao [builder]
/// (null enquanto carrega ou se falhar: a tela segue só com a parte da Casa).
class CardInvoiceBreakdownLoader extends StatefulWidget {
  final Object reloadKey;
  final Future<CardInvoiceBreakdown> Function()? load;
  final Widget Function(BuildContext context, CardInvoiceBreakdown? breakdown) builder;

  const CardInvoiceBreakdownLoader({super.key, required this.reloadKey, required this.load, required this.builder});

  @override
  State<CardInvoiceBreakdownLoader> createState() => _CardInvoiceBreakdownLoaderState();
}

class _CardInvoiceBreakdownLoaderState extends State<CardInvoiceBreakdownLoader> {
  Future<CardInvoiceBreakdown?>? _future;

  @override
  void initState() {
    super.initState();
    _future = _start();
  }

  @override
  void didUpdateWidget(CardInvoiceBreakdownLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadKey != widget.reloadKey) _future = _start();
  }

  Future<CardInvoiceBreakdown?>? _start() {
    final load = widget.load;
    if (load == null) return null;
    return load().then<CardInvoiceBreakdown?>((b) => b).catchError((Object _) => null);
  }

  @override
  Widget build(BuildContext context) {
    if (_future == null) return widget.builder(context, null);
    return FutureBuilder<CardInvoiceBreakdown?>(
      future: _future,
      builder: (context, snapshot) => widget.builder(context, snapshot.data),
    );
  }
}

/// A fatura inteira, parte por parte, com o total para conferir com o banco.
class CardInvoiceBreakdownView extends StatelessWidget {
  final CardInvoiceBreakdown breakdown;

  /// Nomes dos moradores, pelo id.
  final Map<String, String> memberNames;

  /// Mostra o campo para digitar o valor do banco e ver a diferença.
  final bool showBankCheck;

  const CardInvoiceBreakdownView({
    super.key,
    required this.breakdown,
    this.memberNames = const {},
    this.showBankCheck = true,
  });

  String _name(String? id) => (id == null ? null : memberNames[id]) ?? 'morador';

  static String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

  String _label(InvoicePart part) {
    switch (part.extra) {
      case InvoicePartExtra.refunds:
        return 'Estornos e créditos';
      case InvoicePartExtra.ignoredCredits:
        return 'Créditos ignorados (fora do total)';
      case InvoicePartExtra.notLaunched:
        return 'No arquivo, sem lançamento no app';
      case InvoicePartExtra.outsideFile:
        return breakdown.hasImport ? 'Casa, lançado à mão' : 'Casa';
      case InvoicePartExtra.manualLoan:
        return 'Empréstimo a ${_name(part.memberId)}, lançado à mão';
      case null:
        break;
    }
    return switch (part.kind!) {
      InvoicePartKind.house => 'Casa',
      InvoicePartKind.loan => 'Empréstimo a ${_name(part.memberId)}',
      InvoicePartKind.personal => 'Pessoal de ${_name(part.memberId)}',
      InvoicePartKind.thirdParty => 'Pago por terceiros',
      InvoicePartKind.ignored => 'Ignorado na importação',
      InvoicePartKind.skipped => 'Fora (ciclo fechado)',
    };
  }

  String _detail(InvoicePart part) => switch (part.extra) {
    InvoicePartExtra.refunds || InvoicePartExtra.ignoredCredits => _count(part.count, 'linha', 'linhas'),
    InvoicePartExtra.notLaunched => 'a importação deu como já importadas; confira se estão no app',
    InvoicePartExtra.manualLoan => _count(part.count, 'compra', 'compras'),
    InvoicePartExtra.outsideFile when !breakdown.hasImport => _count(part.count, 'compra', 'compras'),
    InvoicePartExtra.outsideFile =>
      '${_count(part.count, 'compra', 'compras')} que não ${part.count == 1 ? 'está' : 'estão'} no arquivo importado',
    null => _count(part.count, 'compra', 'compras'),
  };

  /// Confere o total do app com o arquivo importado por último (a fatura
  /// fechada): compra repetida ou lançada na fatura errada aparece aqui.
  static List<Widget> _lastFileCheck(CardInvoiceBreakdown breakdown, TextStyle? small) {
    final file = breakdown.lastFileTotal!;
    final difference = breakdown.differenceFromLastFile!;
    final at = breakdown.lastFileImportedAt;
    final when = at == null ? '' : ' em ${at.day.toString().padLeft(2, '0')}/${at.month.toString().padLeft(2, '0')}';
    return [
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(child: Text('Arquivo importado$when', style: small)),
          Text(file.format(), key: const Key('invoice_breakdown_file_total'), style: small),
        ],
      ),
      if (!difference.isZero)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'O app soma ${difference.abs().format()} a ${difference.isPositive ? 'mais' : 'menos'} que o arquivo. '
            '${difference.isPositive ? 'Confira compras repetidas e lançamentos à mão que não são desta fatura.' : 'Confira compras do arquivo que não foram lançadas.'}',
            key: const Key('invoice_breakdown_file_difference'),
            style: const TextStyle(fontSize: 12, color: AppColors.folegoWarning, fontWeight: FontWeight.w600),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(fontSize: 11, color: Colors.grey);

    if (!breakdown.knowsMoreThanHouse) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          'Fatura ainda não importada: o app só conhece a parte da Casa '
          '(${breakdown.houseInApp.format()}). Importe o arquivo do cartão para ver a fatura inteira.',
          style: small,
        ),
      );
    }

    return Container(
      key: const Key('invoice_breakdown'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Fatura inteira', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          if (!breakdown.hasImport) Text('Fatura ainda não importada: só o que foi lançado no app.', style: small),
          const SizedBox(height: 6),
          for (final part in breakdown.parts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_label(part), style: const TextStyle(fontSize: 13)),
                        Text(_detail(part), style: small),
                      ],
                    ),
                  ),
                  Text(
                    part.amount.format(),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: part.needsAttention ? AppColors.folegoWarning : (part.counted ? null : Colors.grey),
                    ),
                  ),
                ],
              ),
            ),
          const Divider(height: 14),
          Row(
            children: [
              const Expanded(
                child: Text('Total da fatura', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              ),
              Text(
                breakdown.total.format(),
                key: const Key('invoice_breakdown_total'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ],
          ),
          if (breakdown.lastFileTotal != null) ..._lastFileCheck(breakdown, small),
          if (showBankCheck) ...[const SizedBox(height: 10), BankAmountCheck(total: breakdown.total)],
        ],
      ),
    );
  }
}

/// Campo para digitar o valor que o banco cobra e ver se bate com o app.
class BankAmountCheck extends StatefulWidget {
  final Money total;

  const BankAmountCheck({super.key, required this.total});

  @override
  State<BankAmountCheck> createState() => _BankAmountCheckState();
}

class _BankAmountCheckState extends State<BankAmountCheck> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _controller.text.trim();
    final bank = text.isEmpty ? null : Money.parse(text);
    final difference = bank == null ? null : bank - widget.total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('invoice_bank_amount'),
          controller: _controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Valor da fatura no banco',
            hintText: 'Ex.: 3.691,72',
            prefixText: 'R\$ ',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (difference != null) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                difference.isZero ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                size: 16,
                color: difference.isZero ? AppColors.creditGreen : AppColors.debtRed,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  difference.isZero
                      ? 'Bate com o app.'
                      : 'Diferença de ${difference.abs().format()}: o banco cobra '
                            '${difference.isPositive ? 'mais' : 'menos'} que o app.',
                  key: const Key('invoice_bank_difference'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: difference.isZero ? AppColors.creditGreen : AppColors.debtRed,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
