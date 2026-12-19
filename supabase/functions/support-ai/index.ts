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
import { GeminiProvider } from '../_shared/ai_provider.ts';
import { appModelFor, fallbackRecorder } from '../_shared/ai_settings.ts';
import { HttpError } from '../_shared/auth.ts';
import {
  aiMessageBody,
  ANALYZE_SYSTEM,
  ANSWER_SYSTEM,
  ASK_SYSTEM,
  buildAskPrompt,
  buildAnalyzePrompt,
  buildSuggestPrompt,
  DAILY_LIMITS,
  formatConversation,
  formatLogs,
  maskSupportText,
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

serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });

  const supabaseUrl = Deno.env.get('SUPABASE_URL') || '';
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') || '';
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
  const service = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  let userId: string | null = null;
  let action: Action | null = null;
  let ticketId: string | null = null;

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

    // Limite diário por pessoa
    const since = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
    const { count } = await service
      .from('support_ai_usage')
      .select('id', { count: 'exact', head: true })
      .eq('user_id', userId)
      .eq('action', action)
      .gte('created_at', since);
    if ((count ?? 0) >= DAILY_LIMITS[action]) {
      throw new HttpError(429, 'A IA do suporte atingiu o limite de hoje. A equipe responde normalmente.');
    }

    // Modelo escolhido no painel /admin (o segredo AI_MODEL_SUPPORT ficou só como reserva)
    const provider = new GeminiProvider(
      undefined,
      await appModelFor('support', Deno.env.get('AI_MODEL_SUPPORT')),
      { onModelFallback: fallbackRecorder('support') },
    );
    let result: unknown;

    if (action === 'ask') {
      const question = String(body.question ?? '').trim();
      if (question.length < 5) throw new HttpError(400, 'Escreva a sua dúvida com um pouco mais de detalhe.');
      if (question.length > 1000) throw new HttpError(400, 'A pergunta passou de 1.000 caracteres.');
      const ai = await provider.generateChatJson({
        systemInstruction: ASK_SYSTEM,
        contents: [{ role: 'user', text: buildAskPrompt(question) }],
        temperature: 0.2,
      });
      result = normalizeAsk(ai.data) ?? {
        answer: 'Não achei isso nos temas da Central. Você pode perguntar à equipe.',
        confident: false,
        topics: [],
      };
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
      const ai = await provider.generateStructuredJson(buildSuggestPrompt(text, tickets));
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
        const ai = await provider.generateChatJson({
          systemInstruction: ANSWER_SYSTEM,
          contents: [{ role: 'user', text: `Título: ${maskSupportText(ticket.title)}\n\n${conversation}` }],
          temperature: 0.2,
        });
        const answer = normalizeAnswer(ai.data);
        if (!answer) return json({ success: true, skipped: true });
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
        const ai = await provider.generateChatJson({
          systemInstruction: ANALYZE_SYSTEM,
          contents: [{
            role: 'user',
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
        });
        result = normalizeAnalyze(ai.data);
      }
    }

    await service.from('support_ai_usage').insert({ user_id: userId, action, ticket_id: ticketId, status: 'success' });
    return json({ success: true, result });
  } catch (error: any) {
    if (userId && action) {
      await service
        .from('support_ai_usage')
        .insert({ user_id: userId, action, ticket_id: ticketId, status: 'error' })
        .then(() => {}, () => {});
    }
    if (error instanceof HttpError) return json({ success: false, error: error.message }, error.status);
    if (error?.name === 'GeminiQuotaExhaustedError' || error?.name === 'GeminiBusyError') {
      return json({ success: false, error: 'A IA está ocupada agora. Tente de novo em instantes.' }, 503);
    }
    console.error('support-ai:', error?.message ?? error);
    return json({ success: false, error: 'Não foi possível usar a IA do suporte agora.' }, 500);
  }
});
