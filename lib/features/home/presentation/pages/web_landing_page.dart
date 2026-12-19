import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/app_download.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/omni_logo.dart';
import '../../../../core/widgets/theme_toggle_button.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../finance/presentation/cubit/finance_cubit.dart';
import '../../../p2p/presentation/cubit/p2p_cubit.dart';

class WebLandingPage extends StatelessWidget {
  const WebLandingPage({super.key});

  Future<void> _startDemo(BuildContext context) async {
    await context.read<AuthCubit>().signInDemo(memberId: 'member_carlos');
    if (context.mounted) {
      context.read<FinanceCubit>().loadCycleData();
      context.read<P2PCubit>().loadLoans();
      context.go('/casa');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Celular: cabeçalho enxuto, para o botão da demo não sair da tela
    final compact = context.isMobile;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(72),
        child: Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A).withValues(alpha: 0.95) : Colors.white.withValues(alpha: 0.95),
            border: Border(bottom: BorderSide(color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0))),
          ),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1240),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Logo e Nome
                      Flexible(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const OmniLogo.icon(width: 34, height: 34),
                            SizedBox(width: compact ? 8 : 12),
                            Flexible(
                              child: Text(
                                'Omni Lar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: compact ? 18 : 22,
                                  letterSpacing: -0.6,
                                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Ações Topo
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const ThemeToggleButton(),
                          SizedBox(width: compact ? 0 : 12),
                          TextButton(
                            onPressed: () => context.push('/login'),
                            style: TextButton.styleFrom(
                              foregroundColor: isDark ? Colors.white : const Color(0xFF1E293B),
                              padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 16, vertical: 12),
                            ),
                            child: const Text('Entrar', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                          ),
                          SizedBox(width: compact ? 4 : 8),
                          FilledButton.icon(
                            onPressed: () => _startDemo(context),
                            icon: const Icon(Icons.flash_on_rounded, size: 16),
                            label: Text(
                              compact ? 'Demo' : 'Ver a demonstração',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 20, vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              elevation: 0,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1240),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 56),

                  // 1. HERO SECTION CENTRALIZADA
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.group_rounded, size: 16, color: AppColors.primary),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Para casais, repúblicas e famílias que dividem as contas',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 860),
                    child: Text(
                      'As contas da casa divididas de um jeito justo e acertadas com um Pix só',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 48,
                        letterSpacing: -1.2,
                        height: 1.15,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Text(
                      'O Omni Lar junta as despesas da casa, o que cada um passou no próprio cartão e o que um emprestou para o outro. No fim do ciclo, o Fechamento mostra quem paga quanto para quem, e cada um faz no máximo um Pix.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.6,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                    ),
                  ),
                  const SizedBox(height: 36),

                  // Botões de Ação Hero
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _startDemo(context),
                        icon: const Icon(Icons.flash_on_rounded, size: 20),
                        label: const Text(
                          'Ver a demonstração',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          elevation: 4,
                          shadowColor: AppColors.primary.withValues(alpha: 0.4),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => context.push('/login'),
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: const Text(
                          'Entrar na minha casa',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                          side: BorderSide(
                            color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                            width: 1.5,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'A demonstração abre uma casa de exemplo, sem cadastro. Nada do que você mexer fica salvo.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 56),

                  // 2. MOCKUP INTERATIVO DO PRODUTO (PREVIEW DO DASHBOARD)
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxWidth: 1040),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                          blurRadius: 36,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                    padding: EdgeInsets.all(compact ? 18 : 28),
                    child: Column(
                      children: [
                        // Barra Superior do Mockup
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFEF4444)),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFF59E0B)),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF10B981)),
                                ),
                                const SizedBox(width: 16),
                                Flexible(
                                  child: Text(
                                    'Omni Lar • Casa de exemplo',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.green.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.circle, size: 8, color: Colors.green),
                                  SizedBox(width: 6),
                                  Text(
                                    'Ciclo aberto',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.green),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 36),

                        // Linha de KPIs Simulados do Lar
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final isWide = constraints.maxWidth > 700;
                            return Flex(
                              direction: isWide ? Axis.horizontal : Axis.vertical,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _buildMockupKPI(
                                  title: 'FÔLEGO DO CAIXA',
                                  value: 'R\$ 4.820,00',
                                  subtitle: 'O que a casa ainda tem para o ciclo',
                                  color: AppColors.creditGreen,
                                  icon: Icons.savings_outlined,
                                  isDark: isDark,
                                  expand: isWide,
                                ),
                                if (isWide) const SizedBox(width: 16) else const SizedBox(height: 12),
                                _buildMockupKPI(
                                  title: 'ACERTO DO CICLO (SUPER PIX)',
                                  value: 'R\$ 425,50',
                                  subtitle: 'Marina faz um Pix para Carlos',
                                  color: AppColors.primary,
                                  icon: Icons.flash_on_rounded,
                                  isDark: isDark,
                                  expand: isWide,
                                ),
                                if (isWide) const SizedBox(width: 16) else const SizedBox(height: 12),
                                _buildMockupKPI(
                                  title: 'EMPRÉSTIMOS ENTRE VOCÊS',
                                  value: 'R\$ 400,00',
                                  subtitle: 'Passagem no cartão do Carlos',
                                  color: AppColors.accent,
                                  icon: Icons.handshake_outlined,
                                  isDark: isDark,
                                  expand: isWide,
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 80),

                  // 2.5 COMO FUNCIONA
                  _buildSectionTitle(isDark: isDark, title: 'Como funciona', subtitle: 'Três passos, todo ciclo.'),
                  const SizedBox(height: 32),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isDesktop = constraints.maxWidth > 850;
                      final width = isDesktop ? (constraints.maxWidth - 48) / 3 : double.infinity;
                      return Wrap(
                        spacing: 24,
                        runSpacing: 24,
                        alignment: WrapAlignment.center,
                        children: [
                          SizedBox(
                            width: width,
                            child: _buildStep(
                              isDark: isDark,
                              number: '1',
                              title: 'Lance os gastos',
                              desc:
                                  'Digite, fotografe a nota, leia o boleto ou importe a fatura do cartão. O app sugere o que é da casa e o que é de cada um.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildStep(
                              isDark: isDark,
                              number: '2',
                              title: 'O app divide',
                              desc:
                                  'Pelas regras que vocês escolheram: porcentagem, valor fixo de cada um ou por categoria. Item pessoal numa compra da casa vai para quem é dono dele.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildStep(
                              isDark: isDark,
                              number: '3',
                              title: 'Fechem o ciclo',
                              desc:
                                  'O Fechamento cruza o Caixa da Casa, as despesas e os empréstimos entre vocês e mostra a conta de cada um, com a memória do cálculo.',
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 80),

                  // 3. FUNCIONALIDADES
                  _buildSectionTitle(
                    isDark: isDark,
                    title: 'O que tem no app',
                    subtitle:
                        'Feito para quem mora junto e quer dividir as contas sem planilha e sem conversa desconfortável.',
                  ),
                  const SizedBox(height: 48),

                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isDesktop = constraints.maxWidth > 850;
                      final width = isDesktop ? (constraints.maxWidth - 48) / 3 : double.infinity;
                      return Wrap(
                        spacing: 24,
                        runSpacing: 24,
                        alignment: WrapAlignment.center,
                        children: [
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.flash_on_rounded,
                              iconColor: AppColors.primary,
                              title: 'Fechamento com um Pix só',
                              desc:
                                  'No fim do ciclo, o app compensa as despesas da casa, as compras no cartão de cada um e os empréstimos entre vocês. Cada morador faz no máximo uma transferência, o Super Pix.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.balance_rounded,
                              iconColor: AppColors.accent,
                              title: 'Rateio do jeito de vocês',
                              desc:
                                  'Divisão por porcentagem, por valor fixo de cada um ou por categoria. Categorias podem ter dono, e uma compra pode ter itens da casa e itens pessoais.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.savings_outlined,
                              iconColor: AppColors.creditGreen,
                              title: 'Caixa da Casa e Fôlego',
                              desc:
                                  'Veja quanto a casa tem para o resto do ciclo. Boleto da casa pago da conta de um morador conta como aporte dele, sem sair do Caixa duas vezes.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.file_upload_outlined,
                              iconColor: Colors.teal,
                              title: 'Importação de fatura e extrato',
                              desc:
                                  'Arquivo OFX, CSV, PDF ou foto. A prévia e a fatura fechada contam uma vez só, o app aprende suas regras e nada é gravado antes de você revisar.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.handshake_rounded,
                              iconColor: AppColors.debtRed,
                              title: 'Empréstimos entre moradores',
                              desc:
                                  'Parcelas, pagamento parcial, perdão e renegociação, com aceite de quem deve. As parcelas do ciclo podem ser baixadas no fechamento, e um pagamento lançado errado pode ser estornado.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.qr_code_scanner_rounded,
                              iconColor: Colors.deepPurple,
                              title: 'Nota, boleto e foto',
                              desc:
                                  'Leia o QR Code da nota fiscal, o código do boleto ou uma foto do recibo. A leitura vira uma sugestão, e você confere antes de salvar.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.flag_rounded,
                              iconColor: Colors.orange,
                              title: 'Caixinhas e projetos',
                              desc:
                                  'Metas com prazo para guardar dinheiro juntos, e projetos como viagens e reformas com rateio próprio entre quem participa.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.checklist_rounded,
                              iconColor: Colors.blueGrey,
                              title: 'Rotina da casa',
                              desc:
                                  'Agenda com confirmação de presença, tarefas e lista de compras, atualizadas na hora para todos.',
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.wifi_off_rounded,
                              iconColor: Colors.brown,
                              title: 'Internet instável não trava',
                              desc:
                                  'Sem rede, o app mostra a última cópia salva no aparelho, e os lançamentos simples entram numa fila e são enviados quando a conexão volta.',
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  // Central de ajuda: os mesmos temas que a IA do suporte usa, abertos sem login
                  TextButton.icon(
                    onPressed: () => context.push('/ajuda'),
                    icon: const Icon(Icons.menu_book_rounded),
                    label: const Text('Ficou com dúvida? Veja a Central de ajuda, com perguntas respondidas na hora'),
                  ),
                  const SizedBox(height: 80),

                  // 3.5 NO CELULAR
                  _buildSectionTitle(
                    isDark: isDark,
                    title: 'Use no celular',
                    subtitle: 'O mesmo app no Android e no iPhone, com os dados sincronizados.',
                  ),
                  const SizedBox(height: 32),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isDesktop = constraints.maxWidth > 700;
                      final width = isDesktop ? (constraints.maxWidth - 24) / 2 : double.infinity;
                      return Wrap(
                        spacing: 24,
                        runSpacing: 24,
                        alignment: WrapAlignment.center,
                        children: [
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.android_rounded,
                              iconColor: AppColors.creditGreen,
                              title: 'Android',
                              desc:
                                  'Baixe o instalador (APK) e abra no celular. Talvez o Android peça para permitir a instalação deste arquivo.',
                              action: OutlinedButton.icon(
                                onPressed: AppDownloadConfig.downloadApk,
                                icon: const Icon(Icons.download_rounded, size: 18),
                                label: const Text('Baixar para Android'),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: _buildFeatureCard(
                              theme,
                              isDark: isDark,
                              icon: Icons.phone_iphone_rounded,
                              iconColor: AppColors.accent,
                              title: 'iPhone',
                              desc:
                                  'Abra este site no Safari, toque em Compartilhar e depois em "Adicionar à Tela de Início". O Omni Lar passa a abrir como um app.',
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 80),

                  // 4. BANNER CTA FINAL
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxWidth: 1040),
                    padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 48),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [AppColors.primary, AppColors.primary.withValues(alpha: 0.8)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.3),
                          blurRadius: 30,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Veja como fica numa casa de verdade',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: -0.6,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: const Text(
                            'A demonstração abre a casa do Carlos e da Marina, com um ciclo inteiro de exemplo. Não precisa de cadastro.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 16, color: Colors.white70, height: 1.5),
                          ),
                        ),
                        const SizedBox(height: 28),
                        FilledButton(
                          onPressed: () => _startDemo(context),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppColors.primary,
                            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 18),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            elevation: 0,
                          ),
                          child: const Text(
                            'Abrir a demonstração',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 80),

                  // 5. RODAPÉ INSTITUCIONAL
                  Divider(color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
                  const SizedBox(height: 28),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 40),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 24,
                      runSpacing: 12,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const OmniLogo.icon(width: 22, height: 22),
                            const SizedBox(width: 8),
                            Text(
                              '© 2026 Omni Lar',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: isDark ? Colors.white70 : Colors.black87,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 4,
                          children: [
                            _footerLink(isDark, 'Central de ajuda', () => context.push('/ajuda')),
                            _footerLink(isDark, 'Termos de uso', () => context.push('/termos')),
                            _footerLink(isDark, 'Política de privacidade', () => context.push('/privacidade')),
                            _footerLink(isDark, 'Baixar para Android', AppDownloadConfig.downloadApk),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMockupKPI({
    required String title,
    required String value,
    required String subtitle,
    required Color color,
    required IconData icon,
    required bool isDark,
    bool expand = true,
  }) {
    final card = Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: Colors.grey,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return expand ? Expanded(child: card) : card;
  }

  Widget _buildSectionTitle({required bool isDark, required String title, required String subtitle}) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.8,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  Widget _buildStep({required bool isDark, required String number, required String title, required String desc}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: AppColors.primary,
          child: Text(
            number,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 19,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          desc,
          style: TextStyle(
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            fontSize: 14,
            height: 1.55,
          ),
        ),
      ],
    );
  }

  Widget _footerLink(bool isDark, String label, VoidCallback onTap) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: isDark ? Colors.grey[400] : Colors.grey[700],
        textStyle: const TextStyle(fontSize: 13),
      ),
      child: Text(label),
    );
  }

  Widget _buildFeatureCard(
    ThemeData theme, {
    required bool isDark,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String desc,
    Widget? action,
  }) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 26),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 19,
              letterSpacing: -0.4,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            desc,
            style: TextStyle(
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              fontSize: 14,
              height: 1.55,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    );
  }
}
