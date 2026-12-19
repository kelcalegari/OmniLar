import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.8';
import type { UserClient } from './auth.ts';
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
}

/**
 * Limite diário usado só se o banco não responder o limite do plano da casa.
 */
export const DEFAULT_DAILY_QUOTA_PER_HOUSE = 10;

/**
 * Limite diário de leituras de IA do plano da casa (migration 0069). Nulo = sem limite.
 */
export async function houseAiDailyLimit(
  supabaseClient: UserClient,
  houseId: string,
): Promise<number | null> {
  const { data, error } = await supabaseClient.rpc('house_ai_daily_limit', { p_house_id: houseId });
  if (error) {
    console.warn('Erro ao ler o limite do plano:', error.message);
    return DEFAULT_DAILY_QUOTA_PER_HOUSE;
  }
  return typeof data === 'number' ? data : null;
}

/**
 * Verifica se a casa atingiu a cota diária de leituras de IA do plano dela.
 * Se o usuário informou sua própria chave de API (BYOK), a cota é ilimitada.
 */
export async function checkAiDailyQuota(
  supabaseClient: UserClient,
  houseId: string,
  memberId: string,
  hasCustomKey: boolean,
  quotaLimit?: number | null,
): Promise<{ allowed: boolean; currentCount: number; limit: number }> {
  // Usuário com chave própria não consome cota do app
  if (hasCustomKey) {
    return { allowed: true, currentCount: 0, limit: Infinity };
  }

  // Sem limite informado, vale o do plano da casa (Free ou Premium)
  const limit = quotaLimit === undefined ? await houseAiDailyLimit(supabaseClient, houseId) : quotaLimit;
  if (limit === null) {
    return { allowed: true, currentCount: 0, limit: Infinity };
  }

  const startOfDay = new Date();
  startOfDay.setHours(0, 0, 0, 0);

  const { count, error } = await supabaseClient
    .from('ai_usage')
    .select('id', { count: 'exact', head: true })
    .eq('house_id', houseId)
    .gte('created_at', startOfDay.toISOString());

  if (error) {
    console.warn('Erro ao verificar ai_usage:', error.message);
    // Sem conseguir contar o uso, não libera a chave do sistema
    return { allowed: false, currentCount: 0, limit };
  }

  const currentCount = count || 0;
  return {
    allowed: currentCount < limit,
    currentCount,
    limit,
  };
}

/**
 * Registra o consumo de IA em public.ai_usage (limite da casa, painel e teto
 * de gasto). Gravado com a chave de serviço: desde a 0134 o usuário não grava
 * nessa tabela, para ninguém inserir custo falso.
 */
export async function recordAiUsage(record: AiUsageRecord): Promise<void> {
  try {
    const usage = record.usage ?? EMPTY_USAGE;
    const service = createClient(Deno.env.get('SUPABASE_URL') || '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '', {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { error } = await service.from('ai_usage').insert({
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
    });
    if (error) console.warn('Falha ao registrar ai_usage:', error.message);
  } catch (err) {
    console.warn('Falha silenciosa ao registrar ai_usage:', err);
  }
}
