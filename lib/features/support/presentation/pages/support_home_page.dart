import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/widgets/empty_state_view.dart';
import '../../domain/entities/support_models.dart';
import '../cubit/support_list_cubit.dart';
import '../widgets/support_widgets.dart';

/// Ajuda e feedback: os chamados da pessoa e o botão de abrir um novo.
class SupportHomePage extends StatelessWidget {
  const SupportHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(create: (_) => sl<SupportListCubit>()..load(), child: const _SupportHomeView());
  }
}

class _SupportHomeView extends StatelessWidget {
  const _SupportHomeView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajuda e feedback', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/suporte/novo'),
        icon: const Icon(Icons.add_comment_rounded),
        label: const Text('Novo chamado'),
      ),
      body: BlocBuilder<SupportListCubit, SupportListState>(
        builder: (context, state) {
          if (state.status == SupportLoadStatus.loading && state.tickets.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state.status == SupportLoadStatus.failure && state.tickets.isEmpty) {
            return EmptyStateView(
              icon: Icons.cloud_off_rounded,
              title: 'Não foi possível carregar',
              message: state.errorMessage ?? 'Tente de novo em instantes.',
              actionLabel: 'Tentar de novo',
              onAction: () => context.read<SupportListCubit>().load(),
            );
          }
          return RefreshIndicator(
            onRefresh: () => context.read<SupportListCubit>().load(),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                const _HelpCenterCard(),
                const _StartCards(),
                if (state.tickets.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text('Seus chamados', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                for (final t in state.tickets)
                  SupportTicketTile(ticket: t, onTap: () => context.push('/suporte/${t.id}')),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Atalhos por tipo: abrem o novo chamado já com o tipo escolhido.
class _StartCards extends StatelessWidget {
  const _StartCards();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Fale com a equipe do Omni Lar. A conversa fica aqui e você recebe um aviso quando chegar resposta.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth > 640 ? 4 : 2;
              final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final kind in SupportKind.values)
                    SizedBox(
                      width: width,
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => context.push('/suporte/novo?tipo=${kind.value}'),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(kind.icon),
                                const SizedBox(height: 8),
                                Text(kind.label, style: const TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 2),
                                Text(kind.description, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Atalho para a Central de ajuda: muitas dúvidas se resolvem ali, na hora.
class _HelpCenterCard extends StatelessWidget {
  const _HelpCenterCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        margin: EdgeInsets.zero,
        color: scheme.primaryContainer.withValues(alpha: 0.35),
        child: ListTile(
          leading: Icon(Icons.menu_book_rounded, color: scheme.primary),
          title: const Text('Central de ajuda', style: TextStyle(fontWeight: FontWeight.bold)),
          subtitle: const Text('Busque nos temas ou pergunte à IA e tenha a resposta na hora.'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/ajuda'),
        ),
      ),
    );
  }
}
