# Registro das operações de tratamento (LGPD, art. 37)

Versão de 19/12/2026, montada a partir do código e das migrations até a 0135. Modelo simplificado, como permite a Resolução CD/ANPD 2/2022 para agente de pequeno porte. Revisar sempre que entrar um dado, um fornecedor ou uma finalidade nova, e no mínimo a cada seis meses.

> Isto é um registro interno de produto, não aconselhamento jurídico. Deve ser revisado por um advogado junto com os Termos e a Política.

## Identificação

| Campo | Valor |
| --- | --- |
| Controlador | Kelvynn Bordin Calegari (pessoa física; trocar ao abrir CNPJ, junto com `kLegalControllerName` em `lib/features/legal/legal_texts.dart`) |
| Canal do titular | omnilarapp@gmail.com (prazo de resposta prometido na Política: 15 dias) |
| Encarregado (DPO) | Dispensado como agente de pequeno porte (Res. 2/2022, art. 11), mantido o canal acima |
| Operadores | Supabase (banco, autenticação, storage, funções; dados em São Paulo), Google (Gemini, Firebase Cloud Messaging, Firebase Hosting, login com Google), Sentry (relatórios de erro, EUA) |

## Operações

| # | Dados | Titulares | Finalidade | Base legal (art. 7) | Onde fica | Compartilhado com | Retenção |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Nome, e-mail, senha (cifrada no Auth), telefone, foto, chave Pix e dados da chave (opcionais) | Usuários | Conta, login, identificação na casa, Super Pix | Execução de contrato (V) | `profiles`, `auth.users` | Moradores da casa (nome, foto, chave Pix); Supabase | Enquanto a conta existir; na exclusão vira "Ex-morador" ou é apagado (migration 0081) |
| 2 | Nome, e-mail e foto da conta Google | Usuários que entram com Google | Login | Execução de contrato (V) | `auth.users`, `profiles` | Google | Igual ao item 1 |
| 3 | Aceite dos Termos e versão, consentimento da IA | Usuários | Prova do aceite e do consentimento | Cumprimento de obrigação (II) e consentimento (I) | `profiles` | Supabase | Enquanto a conta existir |
| 4 | Despesas, itens, divisões, aportes, entradas, renda informada, empréstimos, pagamentos, caixinhas, fechamentos, faturas e extratos importados | Usuários e moradores | Calcular e registrar as contas da casa | Execução de contrato (V) | `house_expenses`, `house_expense_items`, `split_rules`, `contributions`, `house_inflows`, `member_incomes`, `p2p_*`, `payments`, `savings_*`, `settlements`, `import_*` e afins | Moradores da casa; Supabase | Enquanto a casa existir; histórico fica sem nome após exclusão da conta |
| 5 | Nome, valor e chave Pix de pessoas de fora da casa | Terceiros não usuários | Registrar repasses e acordos da casa | Legítimo interesse (IX) do morador e da casa | `third_party_receipts`, `project_participants` | Moradores da casa; Supabase | Enquanto a casa existir ou até pedido de exclusão |
| 6 | Fotos e PDFs de notas, boletos, faturas e extratos enviados para leitura | Usuários (e terceiros que apareçam no documento) | Ler o documento e preencher o lançamento | Consentimento (I) | Trânsito na função; não é guardado | Google (Gemini) | Descartado após a leitura (ver "Pendências") |
| 7 | Comprovantes anexados a despesas | Usuários | Conferência entre moradores | Execução de contrato (V) | Bucket `receipts`, tabela `attachments` | Moradores da casa; Supabase | Ciclo ativo + 30 dias após fechamento e quitação (rotina semanal) |
| 8 | Endereço da consulta da NFC-e (QR) | Usuários | Ler a nota fiscal | Execução de contrato (V) | Trânsito na função `nfce-read` | Sefaz do estado | Não é guardado |
| 9 | Compras, tarefas, rotinas, agenda e participantes, projetos | Usuários | Rotina da casa | Execução de contrato (V) | `shopping_*`, `tasks`, `task_routines`, `events`, `event_participants`, `shared_projects` | Moradores da casa; Supabase | Enquanto a casa existir |
| 10 | Avisos, preferências de notificação, tokens de aparelho | Usuários | Enviar avisos e push | Execução de contrato (V) | `notifications`, `notification_*`, `device_tokens` | Google (FCM); Supabase | Token até sair da conta ou ficar inválido |
| 11 | Conversas com o assistente | Usuários | Assistente de lançamento por IA | Consentimento (I) | `assistant_*` | Google (Gemini); Supabase | Enquanto a conta existir |
| 12 | Chamados: tipo, título, mensagens, prints, registros técnicos limpos, aparelho e versão | Usuários | Suporte e correção de erros | Execução de contrato (V) e legítimo interesse (IX) | `support_*`, bucket `support-attachments` | Administração; Google (Gemini, sem prints, texto mascarado); Supabase | Conversa enquanto a conta existir; prints e registros 90 dias após fechar (função `support-purge`) |
| 13 | Relatório de erro: tipo, ponto do código, aparelho, id interno da conta e da casa | Usuários | Corrigir falhas | Legítimo interesse (IX) | Sentry | Sentry (EUA) | Até 90 dias |
| 14 | Auditoria das alterações financeiras e das ações do admin, contagem de uso da IA, situação e plano da conta | Usuários | Segurança, prevenção de abuso, controle de custo | Legítimo interesse (IX) | `audit_log`, `admin_audit_log`, `ai_usage`, `support_ai_usage`, `account_status` | Supabase | Enquanto a conta ou a casa existir |
| 15 | Cópia offline cifrada, fila de envio, registros técnicos dos últimos 30 minutos, sessão e preferências | Usuários | Funcionar sem internet, manter login | Execução de contrato (V) | Aparelho / armazenamento do navegador | Ninguém | Até sair da conta |

## Transferência internacional (art. 33)

- **Google** (Gemini, FCM, Hosting, login): EUA e outros países. Garantia: cláusulas contratuais de proteção de dados do Google Cloud / Firebase.
- **Sentry**: EUA. Garantia: DPA do Sentry.
- Confirmar com o advogado a redação conforme a Resolução CD/ANPD 19/2024 (cláusulas-padrão).

## Dados sensíveis e de menores

O app não pede dados sensíveis (art. 5, II) nem é para menores de 18 anos. Uma foto de nota pode trazer, por acaso, algo sensível (por exemplo, compra em farmácia); por isso a leitura por IA exige consentimento e o arquivo não é guardado.

## Pendências deste registro

1. **Plano do Gemini.** Enquanto a chave do app estiver no plano gratuito, o Google pode usar o conteúdo enviado (item 6, 11 e 12). Ao ligar o faturamento, atualizar a seção 6 da Política e o diálogo do consentimento da IA, e trocar `kLegalVersion`.
2. **Cobrança do Premium.** Quando começar, acrescentar a operação "dados de pagamento" (quem processa, o que o app recebe) e o fornecedor novo.
3. **Cópias de segurança do Supabase:** confirmar no painel o prazo de retenção do plano contratado e escrever aqui.
