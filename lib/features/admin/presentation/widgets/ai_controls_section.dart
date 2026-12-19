import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/ai/ai_availability.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/save_feedback.dart';
import '../../domain/entities/ai_controls.dart';
import '../cubit/ai_controls_cubit.dart';

/// Valor em dólar com 2 casas (ou 4 quando é menos de 1 centavo).
String usd(double v) {
  final digits = v > 0 && v < 0.01 ? 4 : 2;
  return 'US\$ ${v.toStringAsFixed(digits).replaceAll('.', ',')}';
}

double? _parseUsd(String text) {
  final t = text.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  return v == null || v <= 0 ? null : v;
}

String _tokens(int n) => n >= 1000000
    ? '${(n / 1000000).toStringAsFixed(1).replaceAll('.', ',')} mi'
    : n >= 1000
        ? '${(n / 1000).round()} mil'
        : '$n';

/// Seção "Uso e custo da IA" da aba Configurações do painel (migration 0134):
/// liga e desliga a IA (geral e por recurso), tetos de gasto e o gasto do mês.
class AiControlsSection extends StatelessWidget {
  const AiControlsSection({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => sl<AiControlsCubit>()..load(),
    child: const _AiControlsView(),
  );
}

class _AiControlsView extends StatelessWidget {
  const _AiControlsView();

  Future<void> _save(BuildContext context) async {
    final cubit = context.read<AiControlsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await cubit.save();
    showSaveFeedback(messenger, ok: ok, success: 'Configurações da IA salvas.', failure: cubit.state.errorMessage);
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AiControlsCubit, AiControlsState>(
      builder: (context, state) {
        final cubit = context.read<AiControlsCubit>();
        const header = [
          Text('Uso e custo da IA', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          SizedBox(height: 4),
          Text(
            'Liga e desliga a IA que usa a chave do app, no geral ou por recurso, e define um teto de gasto. '
            'Passou do teto, a IA para sozinha até virar o dia ou o mês (horário de Brasília). '
            'Com a IA desligada, cada tela oferece o caminho sem IA (lançar à mão, OFX/CSV, falar com a equipe).',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          SizedBox(height: 12),
        ];

        final d = state.draft;
        final saved = state.saved;
        if (d == null || saved == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...header,
              if (state.loading)
                const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
              else
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        state.errorMessage ?? 'Não foi possível carregar o uso da IA.',
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ),
                    TextButton(onPressed: cubit.load, child: const Text('Tentar de novo')),
                  ],
                ),
            ],
          );
        }

        // Muda quando o banco confirma: os campos de texto voltam ao valor salvo
        final formKey = '${saved.updatedAt?.millisecondsSinceEpoch}';
        final busy = state.saving || state.loading;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...header,
            _SpendCard(saved: saved),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('IA ligada', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                d.aiEnabled
                    ? 'Os recursos marcados abaixo funcionam com a chave do app.'
                    : 'Nenhum recurso usa a chave do app. Quem tem chave própria segue conforme a opção abaixo.',
                style: const TextStyle(fontSize: 12),
              ),
              value: d.aiEnabled,
              onChanged: busy ? null : cubit.setEnabled,
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4, bottom: 2),
              child: Text('Por recurso', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            for (final use in AiUse.values)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(use.label),
                subtitle: use.acceptsOwnKey ? null : const Text('Só chave do app', style: TextStyle(fontSize: 11)),
                value: !d.disabled.contains(use),
                onChanged: busy || !d.aiEnabled ? null : (v) => cubit.setUse(use, v ?? true),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Quem tem chave própria continua usando'),
              subtitle: const Text(
                'Vale para digitalizar, fatura, NFC-e e assistente quando a IA ou o recurso está desligado. '
                'No teto de gasto, a chave própria sempre continua (não custa nada ao app).',
                style: TextStyle(fontSize: 12),
              ),
              value: d.ownKeyWhenOff,
              onChanged: busy ? null : cubit.setOwnKeyWhenOff,
            ),
            const SizedBox(height: 8),
            const Text('Teto de gasto (chave do app)', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _UsdField(
                    key: ValueKey('daily-$formKey'),
                    label: 'Por dia (US\$)',
                    initial: saved.dailyBudgetUsd,
                    enabled: !busy,
                    onChanged: cubit.setDailyBudget,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _UsdField(
                    key: ValueKey('monthly-$formKey'),
                    label: 'Por mês (US\$)',
                    initial: saved.monthlyBudgetUsd,
                    enabled: !busy,
                    onChanged: cubit.setMonthlyBudget,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text('Vazio = sem teto.', style: TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 16),
            const Text('Limite por pessoa por dia (suporte)', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final action in supportLimitDefaults.keys)
                  SizedBox(
                    width: 170,
                    child: TextFormField(
                      key: ValueKey('limit-$action-$formKey'),
                      initialValue: saved.supportLimits[action]?.toString() ?? '',
                      enabled: !busy,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: supportLimitLabels[action],
                        hintText: 'Padrão: ${supportLimitDefaults[action]}',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (t) => cubit.setSupportLimit(action, int.tryParse(t)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (state.hasChanges)
                  TextButton(onPressed: busy ? null : cubit.discard, child: const Text('Descartar')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: busy || !state.hasChanges ? null : () => _save(context),
                  child: Text(state.saving ? 'Salvando…' : 'Salvar IA'),
                ),
              ],
            ),
            if (saved.byFeatureMonth.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('Gasto do mês por recurso', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              _SpendTable(rows: saved.byFeatureMonth),
            ],
            const SizedBox(height: 8),
            Text(
              'Estimativa pela tabela de preço do Google (plano pago); a conta oficial fica no Google AI Studio. '
              'O custo só é medido desde a versão com este painel.'
              '${saved.ownKeyCallsMonth > 0 ? ' Chamadas com chave própria no mês: ${saved.ownKeyCallsMonth} (sem custo para o app).' : ''}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        );
      },
    );
  }
}

class _SpendCard extends StatelessWidget {
  final AiControls saved;

  const _SpendCard({required this.saved});

  @override
  Widget build(BuildContext context) {
    final blocked = !saved.aiEnabled
        ? 'A IA está desligada.'
        : saved.monthBudgetReached
            ? 'Teto do mês atingido: a IA com a chave do app está parada até o mês virar.'
            : saved.dayBudgetReached
                ? 'Teto do dia atingido: a IA com a chave do app está parada até a meia-noite.'
                : null;
    final color = blocked != null ? Colors.orange : Theme.of(context).colorScheme.primary;
    String line(String what, double spent, double? budget) =>
        '$what: ${usd(spent)}${budget == null ? ' (sem teto)' : ' de ${usd(budget)} (${(spent / budget * 100).clamp(0, 999).round()}%)'}';
    return Card(
      margin: EdgeInsets.zero,
      color: color.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (blocked != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    const Icon(Icons.pause_circle_outline_rounded, color: Colors.orange, size: 20),
                    const SizedBox(width: 6),
                    Expanded(child: Text(blocked, style: const TextStyle(fontWeight: FontWeight.bold))),
                  ],
                ),
              ),
            Text(line('Hoje', saved.spentDayUsd, saved.dailyBudgetUsd)),
            Text(line('Este mês', saved.spentMonthUsd, saved.monthlyBudgetUsd)),
          ],
        ),
      ),
    );
  }
}

class _SpendTable extends StatelessWidget {
  final List<AiFeatureSpend> rows;

  const _SpendTable({required this.rows});

  @override
  Widget build(BuildContext context) {
    const bold = TextStyle(fontWeight: FontWeight.bold, fontSize: 12);
    const small = TextStyle(fontSize: 12);
    return Table(
      columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(1.2), 2: FlexColumnWidth(1.6), 3: FlexColumnWidth(1.4)},
      children: [
        const TableRow(children: [
          Text('Recurso', style: bold),
          Text('Chamadas', style: bold),
          Text('Tokens (entr./saída)', style: bold),
          Text('Custo', style: bold, textAlign: TextAlign.right),
        ]),
        for (final r in rows)
          TableRow(children: [
            Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(r.label, style: small)),
            Text('${r.calls}${r.errors > 0 ? ' (${r.errors} falhas)' : ''}', style: small),
            Text('${_tokens(r.tokensIn)} / ${_tokens(r.tokensOut)}', style: small),
            Text(usd(r.costUsd), style: small, textAlign: TextAlign.right),
          ]),
      ],
    );
  }
}

class _UsdField extends StatelessWidget {
  final String label;
  final double? initial;
  final bool enabled;
  final ValueChanged<double?> onChanged;

  const _UsdField({super.key, required this.label, required this.initial, required this.enabled, required this.onChanged});

  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: initial == null ? '' : initial!.toStringAsFixed(2).replaceAll('.', ','),
    enabled: enabled,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), LengthLimitingTextInputFormatter(9)],
    decoration: InputDecoration(
      isDense: true,
      labelText: label,
      hintText: 'Sem teto',
      floatingLabelBehavior: FloatingLabelBehavior.always,
      border: const OutlineInputBorder(),
    ),
    onChanged: (t) => onChanged(_parseUsd(t)),
  );
}
