import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/service_locator.dart';
import '../../domain/entities/support_models.dart';
import '../cubit/support_list_cubit.dart';
import 'support_widgets.dart';

/// Aba "Suporte" do painel: todos os chamados, com filtro por situação e tipo.
class AdminSupportTab extends StatelessWidget {
  const AdminSupportTab({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => sl<SupportListCubit>(param1: true)..setFilters(status: SupportStatus.open),
      child: const _AdminSupportView(),
    );
  }
}

class _AdminSupportView extends StatefulWidget {
  const _AdminSupportView();

  @override
  State<_AdminSupportView> createState() => _AdminSupportViewState();
}

class _AdminSupportViewState extends State<_AdminSupportView> {
  @override
  void initState() {
    super.initState();
    context.read<SupportListCubit>().load();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SupportListCubit, SupportListState>(
      builder: (context, state) {
        final cubit = context.read<SupportListCubit>();
        return Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('Todos'),
                    selected: state.statusFilter == null,
                    onSelected: (_) => cubit.setFilters(kind: state.kindFilter),
                  ),
                  for (final s in SupportStatus.values) ...[
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: Text(s.label),
                      selected: state.statusFilter == s,
                      onSelected: (_) => cubit.setFilters(status: s, kind: state.kindFilter),
                    ),
                  ],
                  const SizedBox(width: 12),
                  DropdownButton<SupportKind?>(
                    value: state.kindFilter,
                    hint: const Text('Todos os tipos'),
                    underline: const SizedBox.shrink(),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Todos os tipos')),
                      for (final k in SupportKind.values) DropdownMenuItem(value: k, child: Text(k.shortLabel)),
                    ],
                    onChanged: (k) => cubit.setFilters(status: state.statusFilter, kind: k),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: switch (state.status) {
                SupportLoadStatus.initial || SupportLoadStatus.loading when state.tickets.isEmpty => const Center(
                  child: CircularProgressIndicator(),
                ),
                SupportLoadStatus.failure when state.tickets.isEmpty => Center(
                  child: Text(state.errorMessage ?? 'Não foi possível carregar os chamados.'),
                ),
                _ when state.tickets.isEmpty => const Center(
                  child: Text('Nenhum chamado aqui.', style: TextStyle(color: Colors.grey)),
                ),
                _ => RefreshIndicator(
                  onRefresh: cubit.load,
                  child: ListView.separated(
                    itemCount: state.tickets.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final t = state.tickets[i];
                      return SupportTicketTile(
                        ticket: t,
                        showRequester: true,
                        onTap: () => context.push('/admin/suporte/${t.id}'),
                      );
                    },
                  ),
                ),
              },
            ),
          ],
        );
      },
    );
  }
}
