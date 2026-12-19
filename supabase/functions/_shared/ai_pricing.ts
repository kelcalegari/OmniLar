/**
 * Custo estimado de cada chamada ao Gemini, para o teto de gasto do painel
 * (migration 0134). Preços do plano pago em US$ por milhão de tokens,
 * conferidos em 19/12/2026 em https://aistudio.google.com/docs/pricing.
 * Imagem e PDF entram como tokens de entrada, com o mesmo preço do texto.
 *
 * É estimativa: a conta real é a do Google. Quando o Google mudar o preço,
 * atualize a tabela (e o teste em ai_pricing_test.ts).
 */

export interface ModelPrice {
  /** US$ por milhão de tokens de entrada. */
  input: number;
  /** US$ por milhão de tokens de saída (o raciocínio conta como saída). */
  output: number;
  /** US$ por milhão de tokens de entrada lidos do cache implícito. */
  cached: number;
}

/** Ordem importa: o primeiro padrão que casar com o id do modelo vale. */
const PRICES: Array<[RegExp, ModelPrice]> = [
  [/gemini-4[.\-]?.*carbon/i, { input: 4.0, output: 20.0, cached: 0.2 }],
  [/gemini-4[.\-]?.*neon/i, { input: 3.0, output: 15.0, cached: 0.15 }],
  [/gemini-4[.\-]?.*hydrogen/i, { input: 1.5, output: 7.5, cached: 0.075 }],
  [/gemini-3(\.\d+)?-pro/i, { input: 2.0, output: 12.0, cached: 0.2 }],
  [/gemini-3\.[6-9]-flash(?!-lite)/i, { input: 0.75, output: 3.75, cached: 0.075 }],
  [/gemini-3(\.\d+)?-flash-lite/i, { input: 0.25, output: 1.5, cached: 0.025 }],
  [/gemini-3(\.\d+)?-flash/i, { input: 0.5, output: 3.0, cached: 0.05 }],
  [/gemini-2\.5-flash-lite/i, { input: 0.1, output: 0.4, cached: 0.01 }],
  [/gemini-2\.5-flash/i, { input: 0.3, output: 2.5, cached: 0.03 }],
  [/gemini-2\.5-pro/i, { input: 1.25, output: 10.0, cached: 0.125 }],
  [/flash-lite/i, { input: 0.25, output: 1.5, cached: 0.025 }],
];

/**
 * Modelo fora da tabela (novo ou apelido como gemini-flash-latest): usa um
 * preço alto de Flash, para o teto nunca ficar folgado demais.
 */
export const UNKNOWN_MODEL_PRICE: ModelPrice = { input: 0.75, output: 3.75, cached: 0.075 };

export function priceFor(model: string | null | undefined): ModelPrice {
  const id = (model ?? '').trim();
  for (const [pattern, price] of PRICES) {
    if (pattern.test(id)) return price;
  }
  return UNKNOWN_MODEL_PRICE;
}

/** Tokens de uma chamada, lidos do usageMetadata do Gemini. */
export interface AiTokenUsage {
  /** Entrada total (inclui a parte em cache). */
  input: number;
  /** Saída, com o raciocínio (thoughts) somado. */
  output: number;
  /** Parte da entrada cobrada como cache. */
  cached: number;
}

export const EMPTY_USAGE: AiTokenUsage = { input: 0, output: 0, cached: 0 };

export function usageFromMetadata(meta: unknown): AiTokenUsage {
  const m = (meta ?? {}) as Record<string, unknown>;
  const n = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) && v > 0 ? Math.round(v) : 0);
  const input = n(m.promptTokenCount);
  const output = n(m.candidatesTokenCount) + n(m.thoughtsTokenCount);
  const cached = Math.min(n(m.cachedContentTokenCount), input);
  // Resposta sem o detalhe: usa o total como saída (pior caso)
  if (!input && !output && n(m.totalTokenCount)) return { input: 0, output: n(m.totalTokenCount), cached: 0 };
  return { input, output, cached };
}

/** Soma o uso de mais de uma chamada (ex.: a fatura lida e depois classificada). */
export function addUsage(a: AiTokenUsage, b: AiTokenUsage | undefined): AiTokenUsage {
  if (!b) return a;
  return { input: a.input + b.input, output: a.output + b.output, cached: a.cached + b.cached };
}

/** Custo estimado em US$, com 6 casas. */
export function costUsd(model: string | null | undefined, usage: AiTokenUsage): number {
  const price = priceFor(model);
  const cached = Math.min(usage.cached, usage.input);
  const fresh = usage.input - cached;
  const cost = (fresh * price.input + cached * price.cached + usage.output * price.output) / 1_000_000;
  return Math.round(cost * 1_000_000) / 1_000_000;
}
