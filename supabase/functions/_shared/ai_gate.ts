/**
 * Interruptores e teto de gasto da IA (painel /admin › Configurações › IA,
 * migration 0134). Toda Edge Function que chama o Gemini passa por aqui antes:
 * com o recurso desligado ou o teto atingido, responde 503 sem gastar nada.
 *
 * Quem usa a própria chave do Google não gera custo para o app: segue usando,
 * a menos que o admin tenha desmarcado "quem tem chave própria continua".
 * O suporte sempre usa a chave do app.
 */
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.8';
import { HttpError } from './auth.ts';

/** Recursos que o admin liga e desliga um a um. */
export const AI_GATE_FEATURES = [
  'capture',
  'import',
  'nfce',
  'assistant',
  'support_ask',
  'support_answer',
  'support_suggest',
  'support_analyze',
] as const;
export type AiGateFeature = typeof AI_GATE_FEATURES[number];

export interface AiRuntimeStatus {
  ai_enabled: boolean;
  disabled_features: string[];
  own_key_when_off: boolean;
  /** 'day' ou 'month' quando o teto foi atingido. */
  budget_blocked: 'day' | 'month' | null;
  support_limits: Record<string, number>;
}

/** Sem conseguir ler o banco, a IA segue como estava (ligada). */
export const OPEN_STATUS: AiRuntimeStatus = {
  ai_enabled: true,
  disabled_features: [],
  own_key_when_off: true,
  budget_blocked: null,
  support_limits: {},
};

export type AiGateReason = 'off' | 'feature_off' | 'budget_day' | 'budget_month';

export type AiGateDecision = { allowed: true } | { allowed: false; reason: AiGateReason; message: string };

const OWN_KEY_HINT = ' Se você tem uma chave própria do Google AI Studio, pode cadastrá-la em Ajustes › Assistente IA.';

/** Mensagem para quem tentou usar, por recurso: o que fazer sem a IA. */
export function disabledMessage(feature: AiGateFeature, reason: AiGateReason, ownKeyAllowed: boolean): string {
  const why = reason === 'budget_day' || reason === 'budget_month'
    ? 'A IA do Omni Lar atingiu o limite de uso por agora'
    : 'A IA do Omni Lar está pausada no momento';
  const hint = ownKeyAllowed && ['capture', 'import', 'nfce', 'assistant'].includes(feature) ? OWN_KEY_HINT : '';
  switch (feature) {
    case 'capture':
    case 'nfce':
      return `${why}. Você pode preencher o lançamento à mão.${hint}`;
    case 'import':
      return `${why}. Use um arquivo OFX ou CSV, ou lance à mão.${hint}`;
    case 'assistant':
      return `${why}. O assistente segue só com os comandos básicos.${hint}`;
    case 'support_ask':
      return `${why}. A busca e os temas da Central continuam, e a equipe responde as suas dúvidas.`;
    case 'support_analyze':
      return reason === 'budget_day' || reason === 'budget_month'
        ? `Teto de gasto da IA atingido (${reason === 'budget_day' ? 'dia' : 'mês'}). Ajuste em Configurações › IA.`
        : 'A análise por IA está desligada em Configurações › IA.';
    default:
      return `${why}. A equipe responde normalmente.`;
  }
}

/**
 * Decide se o pedido pode chamar o Gemini. [usingOwnKey] = o pedido usa a
 * chave do próprio usuário (sem custo para o app).
 */
export function evaluateAiGate(
  status: AiRuntimeStatus,
  feature: AiGateFeature,
  usingOwnKey: boolean,
): AiGateDecision {
  const ownKeyPasses = usingOwnKey && status.own_key_when_off;
  let reason: AiGateReason | null = null;
  if (!status.ai_enabled) reason = 'off';
  else if (status.disabled_features.includes(feature)) reason = 'feature_off';
  else if (status.budget_blocked && !usingOwnKey) reason = status.budget_blocked === 'day' ? 'budget_day' : 'budget_month';
  if (!reason || ownKeyPasses) return { allowed: true };
  return { allowed: false, reason, message: disabledMessage(feature, reason, status.own_key_when_off) };
}

/** Limite diário do suporte: o do painel, se houver, senão o do código. */
export function supportLimit(status: AiRuntimeStatus, action: string, codeDefault: number): number {
  const value = status.support_limits?.[action];
  return typeof value === 'number' && Number.isFinite(value) && value >= 0 ? Math.floor(value) : codeDefault;
}

/** Recusa por IA desligada ou teto: 503, com o motivo para o app. */
export class AiDisabledError extends HttpError {
  public readonly reason: AiGateReason;
  public readonly code = 'ai_disabled';

  constructor(reason: AiGateReason, message: string) {
    super(503, message);
    this.name = 'AiDisabledError';
    this.reason = reason;
  }
}

export function normalizeStatus(raw: unknown): AiRuntimeStatus {
  const r = (raw ?? {}) as Record<string, unknown>;
  const blocked = r.budget_blocked === 'day' || r.budget_blocked === 'month' ? r.budget_blocked : null;
  const limits: Record<string, number> = {};
  if (r.support_limits && typeof r.support_limits === 'object') {
    for (const [k, v] of Object.entries(r.support_limits as Record<string, unknown>)) {
      if (typeof v === 'number') limits[k] = v;
    }
  }
  return {
    ai_enabled: r.ai_enabled !== false,
    disabled_features: Array.isArray(r.disabled_features) ? r.disabled_features.map(String) : [],
    own_key_when_off: r.own_key_when_off !== false,
    budget_blocked: blocked,
    support_limits: limits,
  };
}

// O estado muda pouco; 30 s em memória evitam uma leitura no banco a cada pedido
// e deixam o teto passar no máximo alguns centavos.
let cache: { at: number; status: AiRuntimeStatus } | null = null;
const CACHE_MS = 30 * 1000;

export async function readAiStatus(): Promise<AiRuntimeStatus> {
  if (cache && Date.now() - cache.at < CACHE_MS) return cache.status;
  try {
    const service = createClient(Deno.env.get('SUPABASE_URL') || '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '', {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data, error } = await service.rpc('ai_runtime_status');
    if (error) throw error;
    cache = { at: Date.now(), status: normalizeStatus(data) };
  } catch (e) {
    console.warn('Não foi possível ler o estado da IA (ai_runtime_status):', (e as Error)?.message ?? e);
    cache = { at: Date.now(), status: cache?.status ?? OPEN_STATUS };
  }
  return cache.status;
}

/** Lê o estado e lança AiDisabledError se o pedido não pode usar a IA. Devolve o estado lido. */
export async function requireAiAllowed(feature: AiGateFeature, usingOwnKey: boolean): Promise<AiRuntimeStatus> {
  const status = await readAiStatus();
  const decision = evaluateAiGate(status, feature, usingOwnKey);
  if (!decision.allowed) throw new AiDisabledError(decision.reason, decision.message);
  return status;
}

/** Corpo da resposta 503 (o capture-read e o app leem scope 'off': esperar não adianta). */
export function aiDisabledBody(error: AiDisabledError): Record<string, unknown> {
  return { success: false, error: error.message, code: error.code, reason: error.reason, scope: 'off', disabled: true };
}
