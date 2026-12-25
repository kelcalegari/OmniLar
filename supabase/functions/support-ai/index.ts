// Função support-ai: a IA do canal "Ajuda e feedback" (migration 0129).
//
// Ações (corpo JSON com "action"):
// - suggest  { text }      → sugere tipo e título e aponta chamados abertos
//                            parecidos do próprio usuário.
// - answer   { ticketId }  → resposta automática a uma dúvida, gravada na
//                            conversa como autor 'ai' (só no primeiro contato).
// - ask      { question }  → Central de ajuda: responde na hora com base nos
//                            temas e cita os títulos usados. Não abre
//                            chamado nem guarda a pergunta.
// - analyze  { ticketId }  → só administração: resume a conversa, lê os
//                            registros técnicos e devolve causa provável,
//                            evidências, próximos passos e um rascunho de
//                            resposta. Nada é enviado sozinho.
//
// Usa só a chave do app (GEMINI_API_KEY, plano pago), nunca a chave pessoal
// do usuário. Textos e registros passam por maskSupportText antes de sair.
import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.8';
import { corsHeaders } from '../_shared/cors.ts';
import { DEFAULT_GEMINI_MODEL, GeminiProvider } from '../_shared/ai_provider.ts';
import { appModelFor, fallbackRecorder } from '../_shared/ai_settings.ts';
import { HttpError } from '../_shared/auth.ts';
import { AiDisabledError, aiDisabledBody, requireAiAllowed, supportLimit } from '../_shared/ai_gate.ts';
import { type AiTokenUsage, addUsage, costUsd, EMPTY_USAGE } from '../_shared/ai_pricing.ts';
import {
  AI_TIMEOUTS_MS,
  aiMessageBody,
  ANALYZE_FALLBACK_TIMEOUT_MS,
  ANALYZE_SYSTEM,
  ANSWER_SYSTEM,
  ASK_CACHE_TTL_MS,
  askCacheKey,
  ASK_SYSTEM,
  buildAnswerPrompt,
  buildAskPrompt,
  buildAnalyzePrompt,
  buildSuggestPrompt,
  DAILY_LIMITS,
  describeAiError,
  formatConversation,
  formatLogs,
  normalizeAnalyze,
  normalizeAnswer,
  normalizeAsk,
  normalizeSuggest,
  type SupportLogEntry,
  type SupportMessageRow,
} from './logic.ts';

type Action = keyof typeof DAILY_LIMITS;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

/** Colunas de tokens e custo estimado (migration 0134). */
function usageColumns(model: string, usage: AiTokenUsage) {
  return {
    tokens_in: usage.input,
    tokens_out: usage.output,
    tokens_cached: usage.cached,
    cost_usd: costUsd(model, usage),
  };
}

/** Registra a falha em support_ai_usage, com a causa, para olhar depois no banco. */
async function logUsageError(
  // deno-lint-ignore no-explicit-any
  service: any,
  row: { userId: string; action: Action; ticketId: string | null; model: string; durationMs: number; error: string },
) {
  await service
    .from('support_ai_usage')
    .insert({
      user_id: row.userId,
      action: row.action,
      ticket_id: row.ticketId,
      status: 'error',
      model: row.model || null,
      duration_ms: row.durationMs,
      error: row.error.slice(0, 1000),
    })
    .then(() => {}, () => {});
}

serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });

  const supabaseUrl = Deno.env.get('SUPABASE_URL') || '';
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') || '';
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
  const service = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  let userId: string | null = null;
  let action: Action | null = null;
  let ticketId: string | null = null;
  let model = '';
  let usage: AiTokenUsage = EMPTY_USAGE;
  const startedAt = Date.now();
  /** Guarda o uso e o modelo de cada resposta do Gemini (para o custo). */
  const track = <T extends { usage?: AiTokenUsage; model?: string }>(ai: T): T => {
    usage = addUsage(usage, ai.usage);
    if (ai.model) model = ai.model;
    return ai;
  };

  try {
    const token = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '').trim();
    if (!token) throw new HttpError(401, 'Faça login para falar com o suporte.');
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser(token);
    if (userError || !userData?.user) throw new HttpError(401, 'Sessão inválida ou expirada. Entre de novo.');
    userId = userData.user.id;

    const body = await req.json().catch(() => ({}));
    action = (['suggest', 'answer', 'analyze', 'ask'] as const).find((a) => a === body?.action) ?? null;
    if (!action) throw new HttpError(400, 'Ação inválida.');
    ticketId = typeof body.ticketId === 'string' ? body.ticketId : null;

    // Conta pendente ou suspensa fala com a equipe, mas não gasta IA
    if (action !== 'analyze') {
      const { data: active, error: activeError } = await userClient.rpc('is_account_active');
      if (activeError || active !== true) {
        throw new HttpError(403, 'A IA do suporte atende contas liberadas. A equipe responde normalmente.');
      }
    }

    // Interruptor e teto de gasto do painel (migration 0134); o suporte usa só a chave do app
    const aiStatus = await requireAiAllowed(`support_${action}`, false);

    // Central: a mesma pergunta já respondida com segurança volta do cache, sem chamar a IA
    let askKey: string | null = null;
    if (action === 'ask') {
      const question = String(body.question ?? '').trim();
      if (question.length < 5) throw new HttpError(400, 'Escreva a sua dúvida com um pouco mais de detalhe.');
      if (question.length > 1000) throw new HttpError(400, 'A pergunta passou de 1.000 caracteres.');
      askKey = await askCacheKey(question);
      const { data: cached } = await service
        .from('support_ai_answer_cache')
        .select('answer, hits')
        .eq('key', askKey)
        .gt('expires_at', new Date().toISOString())
        .maybeSingle();
      const hit = cached ? normalizeAsk(cached.answer) : null;
      if (hit) {
        await service.from('support_ai_answer_cache').update({ hits: (cached!.hits ?? 0) + 1 }).eq('key', askKey);
        await service.from('support_ai_usage').insert({
          user_id: userId, action, ticket_id: null, status: 'success', model: 'cache',
          duration_ms: Date.now() - startedAt, cost_usd: 0,
        });
        return json({ success: true, result: { ...hit, cached: true } });
      }
    }

    // Limite diário por pessoa (o do painel, se o admin mudou); resposta do cache não conta
    const since = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
    const { count } = await service
      .from('support_ai_usage')
      .select('id', { count: 'exact', head: true })
      .eq('user_id', userId)
      .eq('action', action)
      .or('model.is.null,model.neq.cache')
      .gte('created_at', since);
    if ((count ?? 0) >= supportLimit(aiStatus, action, DAILY_LIMITS[action])) {
      throw new HttpError(429, 'A IA do suporte atingiu o limite de hoje. A equipe responde normalmente.');
    }

    // Modelo escolhido no painel /admin (o segredo AI_MODEL_SUPPORT ficou só como reserva)
    // Raciocínio baixo e prazo por ação: modelos que "pensam" muito com o prompt
    // grande da análise passavam de um minuto e o app perdia a conexão ("Falha 0").
    const provider = new GeminiProvider(
      undefined,
      await appModelFor('support', Deno.env.get('AI_MODEL_SUPPORT')),
      { onModelFallback: fallbackRecorder('support'), timeoutMs: AI_TIMEOUTS_MS[action], thinkingLevel: 'low' },
    );
    model = provider.effectiveModel;
    let result: unknown;

    if (action === 'ask') {
      const question = String(body.question ?? '').trim();
      const ai = track(await provider.generateChatJson({
        systemInstruction: ASK_SYSTEM,
        contents: [{ role: 'user', text: buildAskPrompt(question) }],
        temperature: 0.2,
      }));
      const asked = normalizeAsk(ai.data);
      result = asked ?? {
        answer: 'Não achei isso nos temas da Central. Você pode perguntar à equipe.',
        confident: false,
        topics: [],
      };
      // Só resposta segura vai para o cache; aproveita para apagar as vencidas
      if (asked?.confident && askKey) {
        const now = Date.now();
        await service.from('support_ai_answer_cache').delete().lt('expires_at', new Date(now).toISOString())
          .then(() => {}, () => {});
        await service.from('support_ai_answer_cache')
          .upsert({ key: askKey, answer: asked, hits: 0, created_at: new Date(now).toISOString(), expires_at: new Date(now + ASK_CACHE_TTL_MS).toISOString() })
          .then(() => {}, () => {});
      }
    } else if (action === 'suggest') {
      const text = String(body.text ?? '').trim();
      if (text.length < 10) throw new HttpError(400, 'Escreva um pouco mais para a sugestão.');
      const { data: own } = await userClient
        .from('support_tickets')
        .select('id, title, kind')
        .eq('user_id', userId)
        .neq('status', 'closed')
        .order('last_message_at', { ascending: false })
        .limit(20);
      const tickets = (own ?? []) as { id: string; title: string; kind: string }[];
      const ai = track(await provider.generateStructuredJson(buildSuggestPrompt(text, tickets)));
      const suggestion = normalizeSuggest(ai.data, tickets.map((t) => t.id));
      result = {
        ...suggestion,
        similar: tickets.filter((t) => suggestion.similarTicketIds.includes(t.id)),
      };
    } else {
      if (!ticketId) throw new HttpError(400, 'Chamado não informado.');
      // Lido com o JWT do usuário: o RLS garante que é dele (ou que é admin)
      const { data: ticket } = await userClient
        .from('support_tickets')
        .select('id, user_id, kind, title, platform, device, app_build')
        .eq('id', ticketId)
        .maybeSingle();
      if (!ticket) throw new HttpError(404, 'Chamado não encontrado.');
      const { data: msgs } = await userClient
        .from('support_messages')
        .select('author_kind, body, created_at, attachment_path')
        .eq('ticket_id', ticketId)
        .order('created_at', { ascending: true });
      const messages = (msgs ?? []) as SupportMessageRow[];

      if (action === 'answer') {
        if (ticket.user_id !== userId) throw new HttpError(403, 'Só quem abriu o chamado pede a resposta automática.');
        if (ticket.kind !== 'duvida') throw new HttpError(400, 'A resposta automática é só para dúvidas.');
        if (messages.some((m) => m.author_kind !== 'user')) {
          // Já houve resposta (da IA ou da equipe): não responde de novo
          return json({ success: true, skipped: true });
        }
        const conversation = formatConversation(messages, 6000);
        const ai = track(await provider.generateChatJson({
          systemInstruction: ANSWER_SYSTEM,
          contents: [{ role: 'user', text: buildAnswerPrompt(ticket.title, conversation) }],
          temperature: 0.2,
        }));
        const answer = normalizeAnswer(ai.data);
        if (!answer) {
          // A IA achou que não sabia responder: o chamado espera a equipe, mas a chamada custou
          await service.from('support_ai_usage').insert({
            user_id: userId, action, ticket_id: ticketId, status: 'success',
            model: model || null, duration_ms: Date.now() - startedAt, ...usageColumns(model, usage),
          });
          return json({ success: true, skipped: true });
        }
        const { error: insertError } = await service.from('support_messages').insert({
          ticket_id: ticketId,
          author_id: null,
          author_kind: 'ai',
          body: aiMessageBody(answer),
        });
        if (insertError) throw new Error(insertError.message);
        result = answer;
      } else {
        const { data: isAdmin } = await userClient.rpc('is_platform_admin');
        if (isAdmin !== true) throw new HttpError(403, 'Acesso restrito à administração do Omni Lar.');
        const { data: logRow } = await userClient
          .from('support_ticket_logs')
          .select('entries')
          .eq('ticket_id', ticketId)
          .maybeSingle();
        const entries = (Array.isArray(logRow?.entries) ? logRow!.entries : []) as SupportLogEntry[];
        const request = {
          systemInstruction: ANALYZE_SYSTEM,
          contents: [{
            role: 'user' as const,
            text: buildAnalyzePrompt({
              kind: ticket.kind,
              title: ticket.title,
              platform: ticket.platform,
              device: ticket.device,
              appBuild: ticket.app_build,
              conversation: formatConversation(messages),
              logs: formatLogs(entries),
            }),
          }],
          temperature: 0.2,
        };
        let notice: string | undefined;
        let ai;
        try {
          ai = track(await provider.generateChatJson(request));
        } catch (e: any) {
          // O modelo escolhido demorou demais: tenta uma vez com o modelo rápido padrão
          if (e?.name !== 'GeminiTimeoutError' || provider.effectiveModel === DEFAULT_GEMINI_MODEL) throw e;
          console.warn(`support-ai analyze: ${e.message} Tentando ${DEFAULT_GEMINI_MODEL}.`);
          const slowModel = provider.effectiveModel;
          const fast = new GeminiProvider(undefined, DEFAULT_GEMINI_MODEL, {
            timeoutMs: ANALYZE_FALLBACK_TIMEOUT_MS,
            thinkingLevel: 'low',
          });
          model = fast.effectiveModel;
          ai = track(await fast.generateChatJson(request));
          notice = `O modelo ${slowModel} passou de ${AI_TIMEOUTS_MS.analyze / 1000} s; esta análise foi feita pelo ${model}. ` +
            'Se acontecer sempre, escolha um modelo mais rápido em Configurações › Modelo da IA.';
        }
        model = model || provider.effectiveModel;
        result = { ...normalizeAnalyze(ai.data), model, ...(notice ? { notice } : {}) };
      }
    }

    await service.from('support_ai_usage').insert({
      user_id: userId,
      action,
      ticket_id: ticketId,
      status: 'success',
      model: model || null,
      duration_ms: Date.now() - startedAt,
      ...usageColumns(model, usage),
    });
    return json({ success: true, result });
  } catch (error: any) {
    const durationMs = Date.now() - startedAt;
    // IA desligada ou teto atingido: não chamou o Gemini nem conta no limite do dia
    if (error instanceof AiDisabledError) return json(aiDisabledBody(error), error.status);
    if (error instanceof HttpError) {
      if (userId && action) await logUsageError(service, { userId, action, ticketId, model, durationMs, error: error.message });
      return json({ success: false, error: error.message }, error.status);
    }
    // A análise é só da administração: lá a mensagem mostra a causa real
    const described = describeAiError(error, { model: model || 'padrão', technical: action === 'analyze' });
    const detail = describeAiError(error, { model: model || 'padrão', technical: true }).message;
    console.error(`support-ai ${action ?? '?'} [${described.code}] modelo=${model || '?'} ${durationMs} ms:`, error?.message ?? error);
    if (userId && action) {
      await logUsageError(service, { userId, action, ticketId, model, durationMs, error: `[${described.code}] ${detail}` });
    }
    return json({ success: false, error: described.message, code: described.code }, described.status);
  }
});
