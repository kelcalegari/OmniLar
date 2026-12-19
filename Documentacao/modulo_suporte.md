# Ajuda e feedback (suporte dentro do app)

Pedido de 18/12/2026. Canal para o usuário falar com a administração do Omni Lar sem sair do app.

## O que o usuário vê

- **Ajustes › Ajuda e feedback** (rota `/suporte`, também na busca dos Ajustes). Atalhos por tipo: relatar problema (`bug`), sugerir melhoria (`melhoria`), pedir funcionalidade (`funcionalidade`) e tirar dúvida (`duvida`).
- **Novo chamado** (`/suporte/novo?tipo=...`): mensagem com várias linhas, título opcional (sem título, vale a sugestão da IA ou a primeira linha), até 3 prints de tela e, em problema, a chave "Enviar registros técnicos" com a prévia do que sai.
- **Conversa** (`/suporte/:id`): mensagens com quebras de linha preservadas e texto selecionável. No celular, Enter pula linha e a mensagem sai pelo botão. No computador e na web, Enter envia e Shift+Enter pula linha. Dá para anexar print, mandar os registros recentes depois (menu) e fechar ou reabrir. Mensagem nova reabre um chamado fechado.
- Aviso no sino e push quando a administração responde (`notify_account`, categoria `conta`).

## Central de ajuda

Pedido de 19/12/2026. Os mesmos temas que alimentam a IA, abertos para o usuário ler e perguntar.

- **Rota `/ajuda`** (Ajustes › Central de ajuda, card no topo de `/suporte` e busca dos Ajustes). Pública: abre com ou sem login, inclusive na web. Tema inteiro em `/ajuda/:id`, onde `id` é o nome do arquivo sem `.md` (ex.: `/ajuda/05_folego`). `/ajuda?busca=...` já abre com a busca.
- **Fonte única**: o pubspec declara `Documentacao/ajuda/usuario/` como asset e o app lê os `.md` direto (`HelpArticlesRepository`). Não há cópia nem geração do lado do app: mudou o `.md`, mudam a Central e, depois do script, a IA. O teste `test/features/support/help_center_test.dart` confere que todo `.md` vira tema.
- Lista de temas, **perguntas frequentes** (linhas `**Pergunta?**` seguidas da resposta, hoje do tema 18) e **busca local** sem acento (título pesa mais que seções, que pesam mais que o texto).
- **Pergunte à IA** (`support-ai`, ação `ask`): responde só com a base de usuário e devolve `topics`, os títulos `# ` dos temas usados. O servidor descarta título que não existe (`normalizeAsk`) e o app liga cada título ao artigo. Sem citação, o app mostra os temas da busca local pela própria pergunta. Pede login e consentimento de IA.
- **IA insegura** (`confident=false`) ou erro: botão **Perguntar à equipe** abre `/suporte/novo?tipo=duvida&texto=...&ia=0`, com a pergunta escrita. `ia=0` evita uma segunda resposta automática no chamado. Com resposta segura, fica um "Não resolveu? Perguntar à equipe" discreto.
- A pergunta não abre chamado e não é gravada; só o uso entra em `support_ai_usage` (ação `ask`, migration 0133, 30 por dia por pessoa). Na demonstração, `MockSupportDataSource.ask` não chama a IA.

## O que a administração vê

- Aba **Suporte** no `/admin`, com filtro por situação (aberto, respondido, fechado) e tipo, nome e e-mail de quem abriu e marca de não lido.
- Conversa em `/admin/suporte/:id`: aparelho, build (commit), registros técnicos (filtro "só problemas" e copiar tudo) e **Analisar com IA**, que devolve resumo, causa provável, evidências nos registros, próximos passos e um rascunho de resposta. O rascunho só vai para o campo de texto com "Usar rascunho". Nada sai sozinho.
- Aviso no sino e push a cada chamado novo e a cada mensagem do usuário.

## Registros técnicos (`lib/core/logging/`)

- `AppLog` guarda os últimos 30 minutos, até 500 registros, cifrados no aparelho (`flutter_secure_storage`). Sobrevive a um fechamento do app e é apagado quando a pessoa sai da conta.
- Fontes (`AppLogHooks` e `OmniBlocObserver`): erros do Flutter e da plataforma, `debugPrint`, telas abertas (só o caminho), ciclo de vida do app, troca de tipo de estado dos cubits e mensagens de erro novas (`errorMessage`).
- `LogSanitizer` limpa cada registro antes de guardar: JWT, tokens, chaves e senhas, parâmetros de URL, e-mail, CPF, CNPJ, cartão, telefone, boleto, valores em R$ e campos de valor (`*_cents`, `amount`, `total`...). Ids e horários ficam.
- O build vem de `--dart-define=BUILD_SHA` (a CI passa o commit), porque o pubspec fica sempre em 1.0.0+1.

## Banco (migration 0129)

- `support_tickets`, `support_messages` e `support_ticket_logs`. O app só lê por RLS (quem abriu ou `is_platform_admin()`), e toda gravação passa por funções: `support_create_ticket`, `support_send_message`, `support_set_status`, `support_mark_read`, `support_attach_logs` e `admin_support_tickets`.
- Prints no bucket privado `support-attachments` (5 MB, jpeg, png e webp), caminho `{ticket_id}/{arquivo}`. `support_send_message` confere se o arquivo está na pasta do chamado e já subiu.
- Limites: 10 chamados por dia e 60 mensagens por hora por pessoa. Registros com até 1000 itens e cerca de 600 KB.
- Retenção: o job `omnilar-support-purge-daily` (pg_cron, 06:30 UTC) apaga os registros 90 dias depois de o chamado fechar e chama a função `support-purge`, que apaga do Storage os prints vencidos e os de chamados que não existem mais (conta excluída).
- "Baixar meus dados" (`export_my_data`) passa a levar os chamados, as mensagens e os registros.

## IA (Edge Function `support-ai`)

- `suggest`: tipo, título e chamados abertos parecidos do próprio usuário. Só roda se o consentimento de IA já foi dado, sem perguntar no meio da digitação.
- `answer`: resposta automática a dúvida, só no primeiro contato, gravada como autor `ai` e sempre identificada. A base vem de [`ajuda/usuario/`](ajuda/README.md), gerada em `supabase/functions/support-ai/knowledge.ts` por `dart run scripts/gerar_base_ajuda.dart` (o teste `test/support_ai/support_knowledge_test.dart` confere a sincronia). Se a resposta depender dos dados da casa, a IA passa para a equipe.
- `ask`: pergunta da Central de ajuda, sem chamado. Resposta, `confident` e `topics` (títulos dos temas usados, conferidos contra `SUPPORT_TOPICS`).
- `analyze`: só administração. Recebe a base de usuário e também a técnica ([`ajuda/tecnico/`](ajuda/README.md)): arquitetura, regras financeiras por dentro e como ler os registros.
- Usa só a chave do app (`GEMINI_API_KEY`), nunca a chave pessoal do usuário. O modelo é o do painel /admin › Configurações › Modelo da IA (tabela `ai_settings`, migration 0131); `AI_MODEL_SUPPORT` ficou só como reserva quando o admin não escolheu nada. Texto mascarado antes de sair (`maskSupportText`), prints não vão para a IA. Limite diário por pessoa em `support_ai_usage` (40 sugestões, 15 respostas, 10 perguntas da Central, 200 análises; na Central a busca nos temas vem antes e não conta).
- Tempo: cada chamada ao Gemini tem prazo (sugestão 15 s, resposta 25 s, análise 35 s) e pede `thinkingLevel: low` aos modelos Gemini 3 em diante (sem ele, modelos grandes levavam mais de um minuto e o app perdia a conexão, o "Falha 0"). Se a análise estoura o prazo, é refeita uma vez com o modelo rápido padrão (`DEFAULT_GEMINI_MODEL`, 20 s) e a análise mostra o aviso e o modelo usado. O app espera no máximo 75 s.
- Erros: na análise (só admin) a mensagem mostra a causa real (tempo, cota, Gemini ocupado, erro da API com status, resposta inválida), com o modelo. Para quem abriu o chamado a mensagem continua simples. Cada uso grava em `support_ai_usage` o modelo, `duration_ms` e, se falhou, `error` com o código (`timeout`, `quota`, `busy`, `model`, `empty`, `unexpected`), migration 0132.
- Testes: `deno test supabase/functions/support-ai/logic_test.ts`.

## Pendências

- Colar print direto da área de transferência (Ctrl+V) no Windows precisa de um pacote a mais. Hoje é pelo seletor de arquivos.
- A análise por IA não olha os prints, só o texto e os registros.

## Uso e custo da IA (migration 0134)

Pedido de 19/12/2026, depois da análise de custos (`/mnt/project-files/analises/ia_interruptores_e_custos.md` no projeto).

- **Painel**: /admin › Configurações › **Uso e custo da IA**. Interruptor geral, um por recurso (digitalizar, fatura, NFC-e, assistente, Pergunte à IA, resposta automática, sugestão, análise), "quem tem chave própria continua usando", teto de gasto por dia e por mês em US$ e os limites diários do suporte (vazio = padrão do código). Mostra o gasto do dia e do mês e a tabela por recurso.
- **Servidor**: `_shared/ai_gate.ts` lê `ai_runtime_status()` (cache de 30 s) antes de chamar o Gemini e responde 503 `{code: 'ai_disabled', reason, scope: 'off'}` quando não pode. No teto, só a chave do app para; chave própria segue sempre.
- **Custo**: `_shared/ai_pricing.ts` tem a tabela de preço por modelo (conferida em 19/12/2026) e calcula o custo pelo `usageMetadata`. `ai_usage` passou a ser gravada só com a chave de serviço (antes o usuário podia inserir), com `tokens_in`, `tokens_out`, `tokens_cached`, `cost_usd` e `key_source`.
- **App**: `AiAvailabilityService` lê `public_ai_status()` (sem valores) com cache de 2 min. A Central troca o "Pergunte à IA" por "Fale com a equipe"; o escâner mostra "Leitura por IA pausada" com "Preencher à mão"; o assistente responde com o entendimento local e avisa; a importação mostra a mensagem do servidor (OFX/CSV seguem).
- **Prompt menor e cache**: `ask` e `answer` mandam só os temas da base que têm a ver com a pergunta (`selectKnowledge` em `support-ai/logic.ts`): o pedido do `ask` caiu de ~40 mil para ~12 mil caracteres em média (de ~11 mil para ~3,3 mil tokens). Respostas seguras do `ask` ficam 7 dias em `support_ai_answer_cache`, pela chave `sha256(versão da base | pergunta normalizada)`; a pergunta não é guardada. Acerto no cache é gravado com `model = 'cache'` e não conta no limite de 30 por dia.
