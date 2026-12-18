import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/entities/house.dart';
import '../cubit/archived_houses_cubit.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';

/// Tela de casa arquivada: aparece uma vez para os moradores quando quem criou
/// a casa a arquiva (antes ela só sumia da lista) e pelo aviso do sino.
class ArchivedHousePage extends StatelessWidget {
  /// Casa do aviso do sino ou do push; sem ela, a casa do aviso pendente.
  final String? houseId;

  const ArchivedHousePage({super.key, this.houseId});

  House? _houseFrom(ArchivedHousesState state) {
    final id = houseId;
    if (id == null) return state.notice;
    return state.houses.where((h) => h.id == id).firstOrNull ??
        (state.notice?.id == id ? state.notice : null);
  }

  Future<void> _continue(BuildContext context, {required bool hasHouse}) async {
    final router = GoRouter.of(context);
    await sl<ArchivedHousesCubit>().acknowledge();
    // Outro aviso pendente: o roteador abre a tela de novo com ele
    if (sl<ArchivedHousesCubit>().state.notice != null) return;
    router.go(hasHouse ? '/casa' : '/onboarding/house');
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      bloc: sl<AuthCubit>(),
      builder: (context, auth) {
        return BlocBuilder<ArchivedHousesCubit, ArchivedHousesState>(
          bloc: sl<ArchivedHousesCubit>(),
          builder: (context, state) {
            final house = _houseFrom(state);
            final hasHouse = auth.hasHouse;
            final isCreator = house != null && house.createdBy == auth.user?.id;
            return Scaffold(
              body: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: house == null
                          ? _NotArchived(onContinue: () => _continue(context, hasHouse: hasHouse))
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Icon(Icons.archive_outlined, size: 56, color: Colors.amber.shade800),
                                const SizedBox(height: 16),
                                Text(
                                  'A casa "${house.name}" foi arquivada',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                                ),
                                if (house.archivedAt != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Em ${DateFormat('dd/MM/yyyy').format(house.archivedAt!)}, '
                                    '${isCreator ? 'por você' : 'por quem criou a casa'}.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.grey),
                                  ),
                                ],
                                const SizedBox(height: 24),
                                const _Point(
                                  icon: Icons.visibility_off_outlined,
                                  text: 'Ela saiu da sua lista de casas e não recebe mais lançamentos, '
                                      'lembretes nem fechamentos.',
                                ),
                                const _Point(
                                  icon: Icons.inventory_2_outlined,
                                  text: 'Nada foi apagado: despesas, empréstimos e o histórico ficam guardados. '
                                      'Se a casa for desarquivada, ela volta para a sua lista do jeito que estava.',
                                ),
                                if (!isCreator)
                                  const _Point(
                                    icon: Icons.forum_outlined,
                                    text: 'Ficou alguma conta para acertar ou quer a casa de volta? '
                                        'Fale com quem criou a casa: só essa pessoa pode desarquivá-la.',
                                  ),
                                const SizedBox(height: 24),
                                FilledButton(
                                  onPressed: () => _continue(context, hasHouse: hasHouse),
                                  child: Text(
                                    hasHouse ? 'Ir para ${auth.house!.name}' : 'Criar ou entrar em outra casa',
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _Point extends StatelessWidget {
  final IconData icon;
  final String text;

  const _Point({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14, height: 1.35))),
        ],
      ),
    );
  }
}

/// Aviso antigo de uma casa que já voltou (ou de que a pessoa saiu).
class _NotArchived extends StatelessWidget {
  final VoidCallback onContinue;

  const _NotArchived({required this.onContinue});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.home_outlined, size: 56, color: AppColors.primary),
        const SizedBox(height: 16),
        const Text(
          'Esta casa não está mais arquivada',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'Ela pode ter sido desarquivada. Se voltou, aparece na sua lista de casas.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: onContinue, child: const Text('Continuar')),
      ],
    );
  }
}
