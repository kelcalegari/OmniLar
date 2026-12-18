/**
 * O que a IA do suporte sabe sobre o app para responder dúvidas.
 * Mantenha junto com a landing, o README e o plano diretor: quando uma
 * função nova entrar no app, descreva aqui também, em linguagem de usuário.
 */
export const SUPPORT_KNOWLEDGE = `
# Omni Lar: o que o app faz (para responder dúvidas de usuários)

O Omni Lar organiza o dinheiro e a rotina de quem mora junto (repúblicas, famílias e casais).
A barra de navegação tem: A Casa, Compras, Agenda, Pessoal, Relatórios e Ajustes.

## Casa e moradores
- Cada pessoa pode participar de mais de uma casa e trocar de casa em Ajustes (botão de alternar casa no cartão do perfil).
- Convites: Ajustes › Casa › Moradores. Só o dono ou um administrador da casa gera convites.
- O ciclo da casa tem um dia de início configurável (Ajustes › Casa). Mudar o dia vale a partir do próximo ciclo.

## Caixa da Casa, despesas e rateio
- O Caixa da Casa é o dinheiro comum do ciclo. Os moradores fazem aportes e as despesas da casa saem dele.
- Três modelos de rateio: porcentagem, aportes fixos e por categoria (Ajustes › Divisão das despesas). Só dono ou administrador muda.
- Despesa composta: uma compra com vários itens, cada um com responsável. Um item pode ser "pessoal": é cobrado de quem ficou com ele no fechamento.
- Contas recorrentes (aluguel, internet) são geradas sozinhas a cada ciclo. Contas a pagar podem guardar o código do boleto para copiar.
- Compra no cartão de crédito entra na fatura do cartão. A fatura pode ser paga pelo titular ou pelo Caixa.
- Boleto da casa pago da conta pessoal de um morador conta como aporte dele e não sai do Caixa duas vezes.
- Fôlego: mostra quanto a casa ainda tem para o resto do ciclo.

## Fechamento do ciclo (Super Pix)
- No fim do ciclo, o app cruza o Caixa da Casa com as dívidas entre moradores e mostra um único Pix por pessoa, com a memória de cálculo.
- O fechamento fica em A Casa › Fechamento. Dá para reabrir um fechamento, registrar pagamento parcial e fazer acordo com o Lar.

## Empréstimos entre moradores e caixinhas
- Em Pessoal: empréstimos com parcelas, pagamento parcial, perdão, renegociação e estorno de pagamento lançado errado. Quem deve precisa aceitar o empréstimo.
- Caixinhas: guardar dinheiro com meta e prazo, com depósito, resgate, transferência e histórico (A Casa › Caixinhas).

## Importação e captura
- Importar fatura e extrato em OFX, CSV, PDF ou foto (A Casa › Importar). O app concilia com o que já foi lançado e aprende regras. A prévia da fatura e a fatura fechada contam uma vez só.
- Captura: ler o QR Code da nota fiscal (NFC-e), o código de barras do boleto ou uma foto lida por IA. Sempre há uma revisão antes de gravar.
- A leitura por IA precisa da permissão do usuário, que pode ser retirada em Ajustes › Aplicativo › Assistente IA.

## Rotina
- Agenda com eventos, participantes, respostas (vou/não vou) e repetição. Tarefas e lista de compras compartilhadas, em tempo real (abas Agenda e Compras).

## Relatórios
- Prévia do fechamento, calendário de pagamentos, próximos ciclos, saldo do Caixa por dia e exportação em CSV e PDF.

## Notificações
- Sino com os avisos no topo. Preferências por grupo, push e horário silencioso ficam em Ajustes › Aplicativo › Notificações. Push no Android, no navegador e no iPhone com o app instalado na tela inicial.

## Sem internet
- O app abre com a última cópia salva. Lançamentos simples entram numa fila e são enviados quando a conexão volta. Editar, fechar o ciclo e importar precisam de internet.

## Conta, planos e privacidade
- Contas novas passam por aprovação antes de usar o app.
- Planos Free e Premium. O plano aparece no fim da tela de Ajustes.
- Ajustes › Conta e segurança: trocar e-mail e senha, baixar os seus dados e excluir a conta.
- Termos de uso e Política de privacidade ficam em Ajustes › Conta e segurança e na tela de login.

## Instalação
- Android: baixe o APK pelo botão de download do site (omnilar.web.app). O app não se atualiza sozinho: para atualizar, baixe e instale o APK novo por cima.
- iPhone: abra o site no Safari e use "Adicionar à Tela de Início".
`;
