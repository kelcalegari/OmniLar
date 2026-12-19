# Arquitetura (para analisar chamados)

- **App**: Flutter (Android em APK e web em omnilar.web.app, instalável no iPhone como PWA). Estado com Bloc/Cubit, rotas com go_router, injeção com get_it. Código por feature em `lib/features/*` (admin, assistant, auth, calendar, capture, finance, home, notifications, p2p, projects, reconciliation, reports, routine, settings, settlement, shopping, support).
- **Backend**: um projeto Supabase só (Postgres com RLS, Auth, Realtime, Storage e Edge Functions). Edge Functions: `assistant`, `capture-read` (foto/PDF por IA), `nfce-read` (consulta Sefaz), `import-read` (PDF/foto de fatura e sugestão de categoria), `delete-account`, `notify` (push FCM), `support-ai` e `support-purge`.
- **Lido no app, sem servidor**: boleto (linha digitável e código de barras), OFX e CSV.
- **IA**: Gemini, com a chave do app (cota por casa e por dia conforme o plano) ou a chave própria do usuário (BYOK, sem cota). Erros típicos: 429 (cota do dia), 503 (Gemini ocupado), modelo desativado pelo Google (404).
- **Fechamento**: o cálculo roda no app (`global_clearing_engine.dart`) e o banco confere e grava tudo numa transação (`confirm_cycle_settlement`). Se os dados mudaram desde o cálculo (`settlement_data_version`), o banco recusa e pede revisão. Ciclo fechado recusa despesa paga, aporte e alteração de valor, data, situação, pagador ou forma de pagamento.
- **Notificações**: o banco grava (`enqueue_notification`, gatilhos e `pg_cron`); a função `notify` só envia o push. Push ainda não foi confirmado chegando num aparelho real.
- **Realtime**: tarefas, compras, despesas, moradores, aportes, empréstimos e parcelas, caixinhas, eventos, notificações e status da conta.
- **Sem internet**: cópia local cifrada para abrir o app e fila offline (`lib/core/network/`) para lançamentos simples, marcar e excluir itens e tarefas. Edição, fechamento e importação precisam de rede.
- **Modo demo**: cada fonte de dados tem versão Supabase e versão de demonstração (`Dynamic*DataSource`). Na demo nada é salvo, a Sefaz não é consultada e o push não sai.
- **Acesso**: contas novas ficam pendentes até um administrador do app aprovar (`/conta/em-analise`). Papéis na casa: dono (`houses.created_by`), administrador e morador; permissões configuráveis em `houses.permissions`. Acima disso, administradores do app (`platform_admins`).
- **Versão**: o build vem de `BUILD_SHA` (commit da CI). O APK não se atualiza sozinho, então chamados de Android podem vir de builds antigos: compare o build do chamado com o da `main`.
