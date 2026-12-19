import 'package:equatable/equatable.dart';

/// Um ponto do app com ajuda contextual: aponta para um tema da Central de
/// ajuda (`Documentacao/ajuda/usuario/<articleId>.md`) e, se quiser, para uma
/// seção `## ` dele.
///
/// O texto não fica aqui: o ícone mostra o resumo da seção (ver
/// `HelpArticle.excerpt`) e leva ao tema completo. Mudou o `.md`, muda a ajuda
/// da tela. `test/features/support/help_tip_test.dart` falha se um tema ou uma
/// seção daqui deixar de existir.
class HelpTopic extends Equatable {
  /// Nome do arquivo sem `.md`, igual à rota `/ajuda/:id`.
  final String articleId;

  /// Título exato da seção `## ` (sem o `## `). Null usa o começo do tema.
  final String? section;

  const HelpTopic(this.articleId, [this.section]);

  @override
  List<Object?> get props => [articleId, section];
}

/// Os pontos do app que têm o ícone de ajuda. Um por tela ou bloco.
abstract final class HelpTopics {
  // A Casa
  static const folego = HelpTopic('05_folego');
  static const settlement = HelpTopic('06_fechamento_super_pix');
  static const importStatement = HelpTopic('09_cartoes_faturas_importacao', 'Importar fatura ou extrato');
  static const invoicePayment = HelpTopic('09_cartoes_faturas_importacao', 'Compras no cartão e fatura');
  static const savingsVaults = HelpTopic('08_caixinhas');
  static const projects = HelpTopic('11_projetos');
  static const transactions = HelpTopic('03_caixa_e_despesas', 'Busca e extrato');
  static const addExpense = HelpTopic('03_caixa_e_despesas', 'Lançar despesa');
  static const contribution = HelpTopic('03_caixa_e_despesas', 'Caixa da Casa e aportes');
  static const routine = HelpTopic('12_rotina');
  static const calendar = HelpTopic('12_rotina', 'Agenda');
  static const scanner = HelpTopic('10_captura_e_ia', 'Escanear');
  static const assistant = HelpTopic('10_captura_e_ia', 'Assistente IA');
  static const notifications = HelpTopic('14_notificacoes');

  // Pessoal
  static const loans = HelpTopic('07_emprestimos');
  static const createLoan = HelpTopic('07_emprestimos', 'Criar');

  // Relatórios
  static const reports = HelpTopic('13_relatorios');

  // Ajustes
  static const members = HelpTopic('02_casa_e_moradores', 'Papéis');
  static const cycle = HelpTopic('02_casa_e_moradores', 'Ciclo da casa');
  static const pixKey = HelpTopic('02_casa_e_moradores', 'Chave Pix');
  static const initialBalance = HelpTopic('02_casa_e_moradores', 'Saldo inicial');
  static const splitModels = HelpTopic('04_rateio', 'Os três modelos');
  static const categories = HelpTopic('04_rateio', 'Categorias');
  static const folegoParams = HelpTopic('05_folego');
  static const paymentMethods = HelpTopic('09_cartoes_faturas_importacao', 'Cartões e formas de pagamento');
  static const recurring = HelpTopic('03_caixa_e_despesas', 'Contas recorrentes e a pagar');
  static const plans = HelpTopic('15_conta_planos_privacidade', 'Planos Free e Premium');

  /// Todos, para o teste que confere se cada tema e seção existe.
  static const all = <String, HelpTopic>{
    'Fôlego': folego,
    'Fechamento do ciclo': settlement,
    'Importar fatura ou extrato': importStatement,
    'Pagamento da fatura do cartão': invoicePayment,
    'Caixinhas': savingsVaults,
    'Projetos e viagens': projects,
    'Extrato e transações': transactions,
    'Lançar despesa': addExpense,
    'Novo aporte': contribution,
    'Compras e tarefas': routine,
    'Agenda': calendar,
    'Escâner': scanner,
    'Assistente IA': assistant,
    'Notificações': notifications,
    'Empréstimos': loans,
    'Novo empréstimo': createLoan,
    'Relatórios': reports,
    'Membros e convites': members,
    'Dia de início do ciclo': cycle,
    'Chave Pix da casa': pixKey,
    'Saldo inicial': initialBalance,
    'Modelos de rateio': splitModels,
    'Categorias de gastos': categories,
    'Limites do Fôlego': folegoParams,
    'Cartões e formas de pagamento': paymentMethods,
    'Assinaturas e contas fixas': recurring,
    'Seu plano (Free e Premium)': plans,
  };
}
