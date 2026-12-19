# Omni Lar — onde estamos e o que falta

Reescrito em 17/10/2026 e atualizado em 18/12/2026. É o painel de cima do projeto: o que já funciona, o que falta e onde está o detalhe de cada coisa. A visão do produto está em [README_documento_mestre.md](README_documento_mestre.md); o estado técnico do dia a dia, as decisões do dono e os testes manuais pendentes estão em [pendencias_proxima_sessao.md](pendencias_proxima_sessao.md), que é o ponto de partida de cada sessão.

## 1. Situação geral (12/12/2026)

| Item | Situação |
|---|---|
| Código | `main` no GitHub (`kelcalegari/OmniLar`); cada mudança entra por PR |
| Qualidade | `flutter analyze` sem erros nem warnings; mais de 190 arquivos de teste, todos contra o modo demo (nenhum contra o Supabase) |
| Publicação | Automática: a cada push na `main`, `.github/workflows/ci.yml` publica a web (Firebase Hosting), o APK (Supabase Storage) e as migrations, depois de passar análise e testes |
| Banco | Supabase `rygxmpwzofgieodvhpcy`, 129 migrations em `supabase/migrations`; Edge Functions `assistant`, `capture-read`, `delete-account`, `import-read`, `nfce-read`, `notify`, `support-ai` e `support-purge` |
| Site | https://omnilar.web.app (projeto `omnilar-ef002`): vitrine com demonstração sem cadastro, Termos e Política públicos |
| Android | APK de release assinado com a chave própria (segredos do GitHub), link fixo em https://omnilar.web.app/apk. O app não se atualiza sozinho: é preciso instalar o APK novo por cima |
| iPhone | Sem App Store: o app é usado como site instalado na Tela de Início (PWA) |
| Uso | Uma casa ("Nossa Casa"), duas contas; o dono testa com sessão real |

### Novidades desde 17/10/2026

- **Importação de fatura:** a prévia (fatura aberta) e a fatura fechada do mesmo cartão contam uma vez só, na importação e na "Fatura inteira" (PR #58).
- **Empréstimos:** baixar as parcelas do ciclo de uma vez, pelo Caixa ou pelo aporte acima da meta, e estornar um pagamento lançado errado (0127 e 0128, PR #59). Empréstimos com o Caixa contam como quitados pelo dia do pagamento (0088 e 0089).
- **Fôlego e Fechamento:** boleto da casa pago da conta de um morador não sai do Caixa e vale como aporte dele, inclusive na baixa dos empréstimos do ciclo (PR #60 e #61).
- **Privacidade:** Termos de uso e Política de Privacidade com novo aceite a cada versão (`kLegalVersion`, tela `/termos/aceite`), aviso de armazenamento na web e Sentry sem o conteúdo das telas (PR #61 e #62). Os textos ainda não passaram por advogado.
- **Ajuda e feedback:** chamados de suporte dentro do app (problema, melhoria, funcionalidade e dúvida) com conversa de várias linhas, prints de tela, registros técnicos dos últimos 30 minutos limpos de dados pessoais, aba Suporte no painel admin e IA para sugerir, responder dúvidas e analisar problemas (0129, [modulo_suporte.md](modulo_suporte.md)).
- **Central de ajuda:** rota `/ajuda` (Ajustes, Ajuda e feedback e landing, aberta sem login) com os temas de `Documentacao/ajuda/usuario/` lidos como assets, busca, perguntas frequentes e "Pergunte à IA" (ação `ask` da `support-ai`, cita os temas usados, 30 por dia). IA insegura oferece um chamado de dúvida já escrito (0132, [modulo_suporte.md](modulo_suporte.md)).
- **Vitrine e demonstração:** landing reescrita com o que o app faz hoje, links de Termos, Política e APK, prévia do link para redes sociais; faixa fixa "você está na demonstração" com roteiro do que testar; estorno funcionando também no modo demo.

## 2. O que já funciona

**Dinheiro da casa**
- Caixa da Casa por ciclo, com dia de início configurável (inclusive 29 a 31 e troca a partir do próximo ciclo), três modelos de rateio (porcentagem, aportes fixos e por categoria) e categoria com dono.
- Despesas compostas (sub-itens com responsável), contas recorrentes geradas no banco, contas a pagar com boleto (código guardado e copiado), compra no cartão dentro da fatura, pagamento da fatura pelo titular ou pelo Caixa.
- Fechamento do ciclo atômico (Super Pix, memória de cálculo, retrato do fechamento, reabrir), sobra do Caixa, pagamento parcial e acordos com o Lar.
- Fôlego do Caixa (quanto a casa ainda tem para o ciclo), com boleto pago do bolso de um morador contado como aporte dele.
- Empréstimos entre moradores (parcelas, pagamento parcial, perdão, renegociação, exclusão controlada, aceite, baixa das parcelas do ciclo e estorno de pagamento) e caixinhas (meta com prazo, histórico, transferência, depósito e resgate ligados ao ciclo).
- Importação de fatura e extrato (OFX, CSV, PDF e foto por IA), com conciliação, regras aprendidas, estorno, divisão de linha e desfazer; prévia e fatura fechada contam uma vez.
- Relatórios com prévia do fechamento, calendário de pagamentos, próximos ciclos, saldo do Caixa por dia e exportação em CSV e PDF.
- Projetos compartilhados (viagens, reformas) com rateio próprio entre participantes.

**Rotina**
- Agenda (eventos, participantes necessários, respostas, séries com "repetir até"), tarefas e lista de compras compartilhadas, tudo em tempo real.
- Sem internet: cópia local para abrir o app e fila offline para os lançamentos simples, marcar e excluir itens e tarefas.

**Captura e IA**
- Escâner de nota (QR da NFC-e consultado na Sefaz; SC vai direto para a foto), boleto (código de barras e linha digitável conferidos) e foto lida por IA (Gemini), sempre com revisão antes de gravar.
- Assistente com propostas que só gravam depois de confirmadas.

**Contas e administração**
- Cadastro com confirmação por código, "Esqueci minha senha", troca de e-mail e senha; login com Google pronto e escondido até a publicação.
- Aprovação de contas novas, planos Free e Premium e painel administrativo (`/admin`).
- Notificações: sino com tempo real, gatilhos na hora, lembretes agendados (`pg_cron`) e push pelo FCM (Android, navegador e iPhone instalado). O envio do push ainda não foi visto chegar num aparelho.

## 3. O que falta

Feito em 17/10/2026 e registrado em [plano_proximas_frentes.md](plano_proximas_frentes.md): primeiro ciclo da casa, alertas do Supabase (0076 a 0078), preferências de notificação, resumo semanal, avisos informativos, alertas de gasto, aceite de empréstimo, exclusão de conta (`delete-account`), marca "Pix enviado", arrastar arquivo, `Ctrl + F`, busca e tabela nos lançamentos, troca de ciclo mais rápida e cópia local para abrir sem internet.

### 3.1. Agora (depende do dono)
- Testes manuais com sessão real dos itens de 15, 16 e 17/10 (lista em `pendencias_proxima_sessao.md`).
- Confirmar que um push chega no celular.

### 3.2. Antes de abrir para outras casas
- **Levar o cálculo do fechamento para o banco:** adiado por decisão do dono; plano em [fechamento_no_banco.md](fechamento_no_banco.md).
- **Proteção contra senha vazada:** ligar no painel do Supabase (Auth); os outros alertas foram tratados nas migrations 0076 a 0078.
- **IA no plano pago:** no plano gratuito o Google pode usar o conteúdo enviado (seção 17 de [arquitetura_tecnica.md](arquitetura_tecnica.md)).
- **SMTP próprio** para os e-mails de confirmação e senha (o padrão do Supabase tem limite baixo) — ver [plano_autenticacao.md](plano_autenticacao.md).

### 3.3. Publicação
- Pacote `.aab` para a Google Play (o APK já sai assinado com a chave própria).
- Login com Google (configuração no Google Cloud e no Supabase, Fase 4 de `plano_autenticacao.md`).
- Revisão dos Termos e da Política por advogado e pendências da LGPD (IA no plano pago, plano de incidentes, registro de operações, regras de cobrança do Premium); domínio próprio (trocar o endereço obriga a reinstalar o site no iPhone e reativar as notificações).

### 3.4. Evolução (sem data)
- Leitura de boleto de condomínio com os itens (água, gás, fundo de reserva) já separados (precisa de um boleto real para testar).
- Notificações informativas que ficaram de fora (projetos e mudanças da casa).
- "Criar senha" para quem entrou só pelo Google.

## 4. Documentos

| Documento | Para quê |
|---|---|
| [pendencias_proxima_sessao.md](pendencias_proxima_sessao.md) | Estado técnico atual, como trabalhar no projeto, decisões do dono, testes manuais pendentes e lista das migrations |
| [README_documento_mestre.md](README_documento_mestre.md) | Visão do produto, glossário, módulos e regras transversais |
| [arquitetura_tecnica.md](arquitetura_tecnica.md) | Arquitetura (proposta original e, na seção 0, como ficou) e regras da IA |
| [plano_notificacoes.md](plano_notificacoes.md) | Notificações: andamento, catálogo e decisões |
| [plano_painel_admin.md](plano_painel_admin.md) | Aprovação de contas, planos e painel |
| [modulo_suporte.md](modulo_suporte.md) | Ajuda e feedback e Central de ajuda: chamados, registros técnicos, prints, painel, perguntas à IA e IA do suporte |
| [plano_autenticacao.md](plano_autenticacao.md) | Cadastro, senha, e-mail e Google |
| [plano_importacao_conciliacao.md](plano_importacao_conciliacao.md) | Importação de fatura e extrato |
| [plano_relatorios_previa_ciclo.md](plano_relatorios_previa_ciclo.md) | Relatórios, prévia e exportação |
| [plano_anexos_comprovantes.md](plano_anexos_comprovantes.md) | Anexos de comprovantes e política de retenção por ciclo (Modelo A) |
| [plano_multi_casas_premium.md](plano_multi_casas_premium.md) | Múltiplas casas, seletor de contexto e notificações inteligentes no Premium |
| [fechamento_no_banco.md](fechamento_no_banco.md) | Trabalho adiado: cálculo do fechamento no banco |
| `modulo_*.md` e [integracao_modulo_financeiro.md](integracao_modulo_financeiro.md) | Especificação original de cada módulo (06/10/2026); pode divergir do que foi feito, e em caso de dúvida vale o código |
