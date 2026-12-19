/**
 * Modelo da IA escolhido no painel /admin (tabela ai_settings, migration 0131).
 * Vale para os pedidos que usam a chave do app; quem cadastrou a própria
 * chave continua usando o modelo que escolheu em Ajustes.
 */
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.8';
import type { ModelFallbackListener } from './ai_provider.ts';
import { type AiFeature, type AiSettingsRow, modelForFeature } from './ai_models.ts';

export { AI_FEATURES, modelForFeature } from './ai_models.ts';
export type { AiFeature, AiSettingsRow } from './ai_models.ts';

function serviceClient() {
  return createClient(Deno.env.get('SUPABASE_URL') || '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '', {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

// A escolha muda raramente: 60 s em memória evitam uma leitura no banco a cada pedido
let cache: { at: number; row: AiSettingsRow | null } | null = null;
const CACHE_MS = 60 * 1000;

async function readSettings(): Promise<AiSettingsRow | null> {
  if (cache && Date.now() - cache.at < CACHE_MS) return cache.row;
  try {
    const { data, error } = await serviceClient()
      .from('ai_settings')
      .select('default_model, feature_models')
      .eq('id', true)
      .maybeSingle();
    if (error) throw error;
    cache = { at: Date.now(), row: (data as AiSettingsRow | null) ?? null };
  } catch (e) {
    // Sem banco, segue com o padrão do código (e os segredos AI_MODEL_*, se houver)
    console.warn('Não foi possível ler ai_settings:', (e as Error)?.message ?? e);
    cache = { at: Date.now(), row: cache?.row ?? null };
  }
  return cache.row;
}

/**
 * Modelo para um pedido com a chave do app. Ordem: escolha do admin para o
 * uso, padrão do admin, segredo antigo [envFallback] e, por fim, nulo (o
 * GeminiProvider usa o DEFAULT_GEMINI_MODEL).
 */
export async function appModelFor(feature: AiFeature, envFallback?: string): Promise<string | undefined> {
  const chosen = modelForFeature(await readSettings(), feature);
  return chosen ?? (envFallback?.trim() || undefined);
}

/**
 * Registra no ai_settings que o modelo escolhido saiu do ar e qual entrou no
 * lugar, para o painel avisar o admin. Só para pedidos com a chave do app.
 */
export function fallbackRecorder(feature: AiFeature): ModelFallbackListener {
  return async (from, to) => {
    const { error } = await serviceClient()
      .from('ai_settings')
      .update({ last_fallback: { from, to, feature, at: new Date().toISOString() } })
      .eq('id', true);
    if (error) console.warn('Não foi possível registrar a troca de modelo:', error.message);
  };
}
