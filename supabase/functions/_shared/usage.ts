import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.8';
import { type AiTokenUsage, costUsd, EMPTY_USAGE } from './ai_pricing.ts';

export interface AiUsageRecord {
  houseId: string;
  memberId: string;
  feature: 'capture' | 'import' | 'assistant' | 'nfce';
  model: string;
  /** Tokens lidos do Gemini (ausente em falha antes da resposta). */
  usage?: AiTokenUsage;
  /** O pedido usou a chave do próprio usuário: não entra no gasto do app. */
  ownKey: boolean;
  status: 'success' | 'rate_limited' | 'error';
  /** Linha reservada por reserveAiQuota: é atualizada em vez de criar outra. */
  reservationId?: string;
}

function serviceClient() {
  return createClient(Deno.env.get('SUPABASE_URL') || '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '', {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/**
 * Reserva uma leitura na cota diária da casa (migration 0136): o banco conta e
 * grava numa operação só, então pedidos ao mesmo tempo não passam do limite do
 * plano. O dia vira à meia-noite de Brasília. O resultado vai depois por
 * recordAiUsage com o mesmo [reservationId]; leitura que falha devolve a vaga.
 *
 * Quem usa a própria chave de API (BYOK) não consome a cota.
 */
export async function reserveAiQuota(
  houseId: string,
  memberId: string,
  feature: AiUsageRecord['feature'],
  hasCustomKey: boolean,
): Promise<{ allowed: boolean; reservationId?: string }> {
  if (hasCustomKey) return { allowed: true };
  const { data, error } = await serviceClient().rpc('reserve_ai_usage', {
    p_house_id: houseId,
    p_member_id: memberId,
    p_feature: feature,
    p_model: 'reservado',
  });
  if (error) {
    // Sem conseguir contar o uso, não libera a chave do sistema
    console.warn('Erro ao reservar a cota de IA:', error.message);
    return { allowed: false };
  }
  return typeof data === 'string' ? { allowed: true, reservationId: data } : { allowed: false };
}

/**
 * Registra o consumo de IA em public.ai_usage (limite da casa, painel e teto
 * de gasto). Gravado com a chave de serviço: desde a 0134 o usuário não grava
 * nessa tabela, para ninguém inserir custo falso.
 */
export async function recordAiUsage(record: AiUsageRecord): Promise<void> {
  try {
    const usage = record.usage ?? EMPTY_USAGE;
    const service = serviceClient();
    const row = {
      house_id: record.houseId,
      member_id: record.memberId,
      feature: record.feature,
      model: record.model,
      tokens_in: usage.input,
      tokens_out: usage.output,
      tokens_cached: usage.cached,
      cost_usd: record.ownKey ? 0 : costUsd(record.model, usage),
      key_source: record.ownKey ? 'own' : 'app',
      status: record.status,
    };
    const { error } = record.reservationId
      ? await service.from('ai_usage').update(row).eq('id', record.reservationId)
      : await service.from('ai_usage').insert(row);
    if (error) console.warn('Falha ao registrar ai_usage:', error.message);
  } catch (err) {
    console.warn('Falha silenciosa ao registrar ai_usage:', err);
  }
}
