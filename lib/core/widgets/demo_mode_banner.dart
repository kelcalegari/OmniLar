import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/auth/presentation/cubit/auth_cubit.dart';
import '../../features/auth/presentation/cubit/auth_state.dart';
import '../di/service_locator.dart';
import '../router/app_router.dart';
import '../theme/app_colors.dart';

/// Um passo do roteiro da demonstração.
class DemoTourStep {
  final IconData icon;
  final String title;
  final String detail;
  final String route;

  const DemoTourStep(this.icon, this.title, this.detail, this.route);
}

/// O que vale a pena ver na casa de exemplo, na ordem em que faz sentido.
const kDemoTour = <DemoTourStep>[
  DemoTourStep(
    Icons.home_rounded,
    'Caixa da Casa e Fôlego',
    'Quanto entrou, quanto saiu e quanto a casa ainda tem para o resto do ciclo.',
    '/casa',
  ),
  DemoTourStep(
    Icons.flash_on_rounded,
    'Fechamento do ciclo',
    'O app cruza tudo e mostra quem paga quanto para quem, num Pix só.',
    '/casa/fechamento',
  ),
  DemoTourStep(
    Icons.file_upload_outlined,
    'Importar uma fatura',
    'Toque em "Usar fatura de exemplo" e veja o app separar o que é da casa.',
    '/casa/importar',
  ),
  DemoTourStep(
    Icons.handshake_rounded,
    'Empréstimos entre moradores',
    'Registre um pagamento, depois estorne pelo histórico do empréstimo.',
    '/pessoal',
  ),
  DemoTourStep(
    Icons.bar_chart_rounded,
    'Relatórios',
    'Prévia do fechamento, próximos ciclos e exportação.',
    '/relatorios',
  ),
  DemoTourStep(
    Icons.event_rounded,
    'Agenda, tarefas e compras',
    'A rotina da casa, compartilhada entre os moradores.',
    '/agenda',
  ),
];

/// Faixa fixa no topo enquanto alguém usa a demonstração: deixa claro que os
/// dados são de exemplo e dá o caminho para sair ou criar a própria conta.
class DemoModeBanner extends StatelessWidget {
  final Widget child;

  /// Trocado nos testes; no app vem do [AuthRepository].
  final bool Function()? isDemoMode;

  const DemoModeBanner({super.key, required this.child, this.isDemoMode});

  bool get _isDemo => (isDemoMode ?? () => sl<AuthRepository>().isDemoMode)();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      buildWhen: (a, b) => a.isAuthenticated != b.isAuthenticated,
      builder: (context, state) {
        if (!state.isAuthenticated || !_isDemo) return child;
        final compact = MediaQuery.sizeOf(context).width < 600;
        return Column(
          children: [
            Material(
              color: AppColors.primary,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 16, vertical: 2),
                  child: Row(
                    children: [
                      const Icon(Icons.visibility_rounded, size: 16, color: Colors.white),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          compact
                              ? 'Demonstração: dados de exemplo'
                              : 'Você está na demonstração: casa de exemplo, nada do que você mexer fica salvo.',
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: () => showDemoTour(context),
                        style: _buttonStyle,
                        child: const Text('O que testar'),
                      ),
                      TextButton(
                        onPressed: () => _leave(context),
                        style: _buttonStyle,
                        child: Text(compact ? 'Sair' : 'Sair da demonstração'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
            ),
          ],
        );
      },
    );
  }

  static final _buttonStyle = TextButton.styleFrom(
    foregroundColor: Colors.white,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(0, 36),
    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, decoration: TextDecoration.underline),
  );

  Future<void> _leave(BuildContext context) async {
    await context.read<AuthCubit>().signOut();
    // Na web volta para a vitrine; no celular o redirecionamento leva ao login
    AppRouter.router.go('/landing');
  }
}

/// Roteiro curto da demonstração. Tocar num passo abre a tela dele.
Future<void> showDemoTour(BuildContext context) {
  final navigatorContext = AppRouter.rootNavigatorKey.currentContext ?? context;
  return showDialog<void>(
    context: navigatorContext,
    builder: (ctx) => AlertDialog(
      title: const Text('O que testar na demonstração'),
      content: SizedBox(
        width: 460,
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Você entrou como Carlos, que divide a casa com a Marina. Os valores são inventados.'),
            ),
            for (final step in kDemoTour)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(step.icon, color: AppColors.primary),
                title: Text(step.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(step.detail),
                onTap: () {
                  Navigator.pop(ctx);
                  AppRouter.router.go(step.route);
                },
              ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar'))],
    ),
  );
}
