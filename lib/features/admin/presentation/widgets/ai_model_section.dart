import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/save_feedback.dart';
import '../../domain/entities/ai_model_settings.dart';
import '../cubit/ai_model_settings_cubit.dart';

String _dayTime(DateTime? d) {
  if (d == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Seção "Modelo da IA" da aba Configurações do painel (migration 0131).
/// A lista vem do Google na hora (com cache de 12 h no servidor), então
/// modelo novo aparece sozinho e modelo desativado some.
class AiModelSection extends StatelessWidget {
  const AiModelSection({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => sl<AiModelSettingsCubit>()..load(),
      child: const _AiModelView(),
    );
  }
}

class _AiModelView extends StatelessWidget {
  const _AiModelView();

  static const _codeDefaultKey = '';

  Future<void> _save(BuildContext context) async {
    final cubit = context.read<AiModelSettingsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await cubit.save();
    showSaveFeedback(messenger, ok: ok, success: 'Modelo da IA salvo.', failure: cubit.state.errorMessage);
  }

  /// Itens do seletor: a lista do Google e, se a escolha salva sumiu dela, a escolha marcada.
  List<DropdownMenuItem<String>> _items(AiModelSettings s, {required String firstLabel, String? keep}) {
    final ids = {for (final m in s.models) m.id};
    return [
      DropdownMenuItem(value: _codeDefaultKey, child: Text(firstLabel, overflow: TextOverflow.ellipsis)),
      if (keep != null && keep.isNotEmpty && !ids.contains(keep) && s.models.isNotEmpty)
        DropdownMenuItem(
          value: keep,
          child: Text('$keep (saiu da lista do Google)', overflow: TextOverflow.ellipsis),
        ),
      if (keep != null && keep.isNotEmpty && s.models.isEmpty)
        DropdownMenuItem(value: keep, child: Text(keep, overflow: TextOverflow.ellipsis)),
      for (final m in s.models)
        DropdownMenuItem(
          value: m.id,
          child: Text(
            '${m.displayName} · ${m.id}${m.preview ? ' (prévia)' : ''}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AiModelSettingsCubit, AiModelSettingsState>(
      builder: (context, state) {
        final cubit = context.read<AiModelSettingsCubit>();
        final s = state.settings;
        final header = <Widget>[
          const Text('Modelo da IA', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text(
            'Vale para a IA do suporte, o assistente e as leituras por IA que usam a chave do app. '
            'Quem cadastrou a própria chave em Ajustes continua com o modelo que escolheu. '
            'Se o modelo escolhido sair do ar, a IA troca sozinha por outro parecido e avisa aqui.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
        ];

        if (s == null) {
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
                        state.errorMessage ?? 'Não foi possível carregar o modelo da IA.',
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ),
                    TextButton(onPressed: cubit.load, child: const Text('Tentar de novo')),
                  ],
                ),
            ],
          );
        }

        final fallback = s.lastFallback;
        final defaultValue = state.draftDefault ?? _codeDefaultKey;
        final effectiveDefault = state.draftDefault ?? s.codeDefaultModel;
        final busy = state.saving || state.loading;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...header,
            if (fallback != null)
              Card(
                color: Colors.orange.withValues(alpha: 0.12),
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  leading: const Icon(Icons.warning_amber_rounded, color: Colors.orange),
                  title: Text('O modelo ${fallback.from} saiu do ar'),
                  subtitle: Text(
                    'Em ${_dayTime(fallback.at)}${fallback.feature == null ? '' : ' (${fallback.feature!.label})'} '
                    'a IA passou a usar ${fallback.to} sozinha. Escolha um modelo da lista e salve.',
                  ),
                ),
              ),
            DropdownButtonFormField<String>(
              key: ValueKey('ai-default-$defaultValue-${s.models.length}'),
              initialValue: defaultValue,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Modelo padrão',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              items: _items(s, firstLabel: 'Padrão do app (${s.codeDefaultModel})', keep: state.draftDefault),
              onChanged: busy ? null : (v) => cubit.setDefault(v == null || v.isEmpty ? null : v),
            ),
            if (state.draftDefault != null && !s.isAvailable(state.draftDefault!))
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Esse modelo não está mais na lista do Google. Escolha outro.',
                  style: TextStyle(fontSize: 12, color: Colors.redAccent),
                ),
              ),
            const SizedBox(height: 8),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                initiallyExpanded: state.draftFeatures.isNotEmpty,
                title: const Text('Ajustar por uso', style: TextStyle(fontSize: 14)),
                subtitle: Text(
                  state.draftFeatures.isEmpty
                      ? 'Todos os usos seguem o modelo padrão.'
                      : '${state.draftFeatures.length} uso(s) com modelo próprio.',
                  style: const TextStyle(fontSize: 12),
                ),
                children: [
                  for (final f in AiFeature.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('ai-${f.value}-${state.draftFeatures[f]}-${s.models.length}'),
                        initialValue: state.draftFeatures[f] ?? _codeDefaultKey,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: f.label,
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        items: _items(
                          s,
                          firstLabel: 'Usar o modelo padrão ($effectiveDefault)',
                          keep: state.draftFeatures[f],
                        ),
                        onChanged: busy ? null : (v) => cubit.setFeature(f, v),
                      ),
                    ),
                ],
              ),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  s.models.isEmpty
                      ? 'Lista de modelos indisponível.'
                      : '${s.models.length} modelos · lista do Google de ${_dayTime(s.modelsFetchedAt)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                TextButton.icon(
                  onPressed: busy ? null : () => cubit.load(refresh: true),
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Atualizar lista'),
                ),
              ],
            ),
            if (s.modelsError != null)
              Text(s.modelsError!, style: const TextStyle(fontSize: 12, color: Colors.redAccent)),
            if (state.lastTestModel != null && (state.testing || state.lastTest != null))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  state.testing
                      ? 'Testando ${state.lastTestModel}…'
                      : state.lastTest!.ok
                          ? '${state.lastTestModel} respondeu em ${state.lastTest!.elapsedMs ?? 0} ms.'
                          : '${state.lastTestModel} não respondeu: ${state.lastTest!.error ?? 'erro desconhecido'}',
                  style: TextStyle(
                    fontSize: 12,
                    color: state.testing || state.lastTest!.ok ? Colors.green.shade700 : Colors.redAccent,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: state.testing || busy ? null : () => cubit.test(effectiveDefault),
                  child: const Text('Testar modelo padrão'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: busy || !state.hasChanges ? null : () => _save(context),
                  child: const Text('Salvar modelo'),
                ),
              ],
            ),
            // Sem autor, a linha nunca foi mudada por ninguém (só criada pela migration)
            if (s.updatedAt != null && s.updatedByName != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Última mudança em ${_dayTime(s.updatedAt)} por ${s.updatedByName}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
          ],
        );
      },
    );
  }
}
