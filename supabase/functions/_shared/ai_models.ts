/**
 * Modelos do Gemini disponíveis de verdade, lidos da API de modelos do Google
 * (models.list), e a escolha de um substituto quando o modelo configurado foi
 * desativado (o Google responde 404 e a IA para, como aconteceu com o
 * gemini-1.5-flash em 12/2026).
 *
 * Tudo aqui é lógica pura ou chamada ao Google com a chave recebida: quem
 * guarda a escolha do admin é o ai_settings.ts.
 */

/* Escolha do admin (tabela ai_settings): a leitura no banco fica no ai_settings.ts */
/** Usos de IA do app que o admin pode ajustar um a um. */
export const AI_FEATURES = ['support', 'assistant', 'capture', 'import', 'nfce'] as const;
export type AiFeature = typeof AI_FEATURES[number];

export interface AiSettingsRow {
  default_model: string | null;
  feature_models: Partial<Record<AiFeature, string>> | null;
}

/** Modelo do uso, depois o padrão do admin; nulo quando o admin não escolheu. */
export function modelForFeature(row: AiSettingsRow | null | undefined, feature: AiFeature): string | null {
  const own = row?.feature_models?.[feature];
  if (typeof own === 'string' && own.trim()) return own.trim();
  const fallback = row?.default_model;
  return typeof fallback === 'string' && fallback.trim() ? fallback.trim() : null;
}

export interface GeminiModelInfo {
  /** Id usado na URL, sem o prefixo "models/" (ex.: gemini-3.1-flash-lite). */
  id: string;
  displayName: string;
  description?: string;
  inputTokenLimit?: number;
  outputTokenLimit?: number;
  /** Prévia ou experimental: pode mudar ou sumir sem aviso. */
  preview: boolean;
}

/** Família do modelo, usada para trocar por outro parecido (custo e velocidade). */
export type GeminiFamily = 'flash-lite' | 'flash' | 'pro' | 'other';

const MODELS_URL = 'https://generativelanguage.googleapis.com/v1beta/models';

/**
 * Modelos que respondem generateContent mas não servem para o app (texto e
 * JSON): embeddings, imagem, vídeo, áudio, ao vivo, robótica, uso de
 * computador e modelos abertos pequenos.
 */
const NOT_FOR_TEXT = /(embedding|aqa|imagen|veo|tts|image|live|audio|robotics|computer-use|learnlm|gemma)/i;

export function familyOf(id: string): GeminiFamily {
  const lower = id.toLowerCase();
  if (lower.includes('flash-lite')) return 'flash-lite';
  if (lower.includes('flash')) return 'flash';
  if (lower.includes('pro')) return 'pro';
  return 'other';
}

/** Versão numérica do modelo (gemini-3.1-flash → 3.1); 0 quando não tem. */
export function versionOf(id: string): number {
  const match = /gemini-(\d+(?:\.\d+)?)/i.exec(id);
  return match ? parseFloat(match[1]) : 0;
}

function isPreview(id: string): boolean {
  return /(preview|exp|experimental)/i.test(id);
}

/**
 * Converte a resposta do models.list do Google: só os modelos que aceitam
 * generateContent e servem para texto, sem repetição, do mais novo para o
 * mais antigo (estáveis antes das prévias).
 */
export function parseModelsList(raw: unknown): GeminiModelInfo[] {
  const list = Array.isArray((raw as any)?.models) ? (raw as any).models : [];
  const seen = new Set<string>();
  const models: GeminiModelInfo[] = [];
  for (const m of list) {
    const methods: unknown = m?.supportedGenerationMethods;
    if (!Array.isArray(methods) || !methods.includes('generateContent')) continue;
    const id = String(m?.name ?? '').replace(/^models\//, '').trim();
    if (!id || !id.startsWith('gemini') || NOT_FOR_TEXT.test(id) || seen.has(id)) continue;
    seen.add(id);
    models.push({
      id,
      displayName: String(m?.displayName ?? id),
      description: typeof m?.description === 'string' ? m.description : undefined,
      inputTokenLimit: typeof m?.inputTokenLimit === 'number' ? m.inputTokenLimit : undefined,
      outputTokenLimit: typeof m?.outputTokenLimit === 'number' ? m.outputTokenLimit : undefined,
      preview: isPreview(id),
    });
  }
  return sortModels(models);
}

export function sortModels(models: GeminiModelInfo[]): GeminiModelInfo[] {
  return [...models].sort((a, b) => {
    if (a.preview !== b.preview) return a.preview ? 1 : -1;
    const version = versionOf(b.id) - versionOf(a.id);
    if (version !== 0) return version;
    return a.id.localeCompare(b.id);
  });
}

/** Busca no Google a lista atual de modelos que a chave pode usar. */
export async function fetchGeminiModels(apiKey: string): Promise<GeminiModelInfo[]> {
  const all: unknown[] = [];
  let pageToken = '';
  // O Google pagina a lista; 5 páginas de 1000 sobram
  for (let page = 0; page < 5; page++) {
    const url = `${MODELS_URL}?pageSize=1000&key=${encodeURIComponent(apiKey)}` +
      (pageToken ? `&pageToken=${encodeURIComponent(pageToken)}` : '');
    const response = await fetch(url);
    if (!response.ok) {
      const body = await response.text();
      throw new Error(`Erro ao listar os modelos do Gemini (${response.status}): ${body.slice(0, 300)}`);
    }
    const json = await response.json();
    if (Array.isArray(json?.models)) all.push(...json.models);
    pageToken = typeof json?.nextPageToken === 'string' ? json.nextPageToken : '';
    if (!pageToken) break;
  }
  return parseModelsList({ models: all });
}

/**
 * O erro diz que o modelo não existe mais ou não aceita generateContent
 * (desativado, renomeado ou digitado errado)? Cota e sobrecarga não contam.
 */
export function isModelUnavailableError(status: number, body: string): boolean {
  if (status === 404) return true;
  if (status !== 400) return false;
  const text = body.toLowerCase();
  return text.includes('model') &&
    (text.includes('not found') || text.includes('not supported') || text.includes('deprecated') ||
      text.includes('discontinued') || text.includes('no longer available') || text.includes('is not available'));
}

/** Apelidos que o Google mantém apontando para o modelo atual de cada família. */
const LATEST_ALIAS: Record<GeminiFamily, string | undefined> = {
  'flash-lite': 'gemini-flash-lite-latest',
  flash: 'gemini-flash-latest',
  pro: 'gemini-pro-latest',
  other: undefined,
};

/**
 * Escolhe o substituto para um modelo que deixou de responder: primeiro o
 * apelido "-latest" da mesma família, depois o estável mais novo da mesma
 * família, depois as famílias mais baratas (flash, flash-lite, pro). Prévias
 * só se não sobrar nenhum estável. Nulo quando a lista não tem nada usável.
 */
export function pickFallbackModel(
  models: GeminiModelInfo[],
  failed: string,
  exclude: Iterable<string> = [],
): string | null {
  const skip = new Set<string>([failed, ...exclude]);
  const usable = models.filter((m) => !skip.has(m.id));
  if (usable.length === 0) return null;

  const family = familyOf(failed);
  const order: GeminiFamily[] = [family, ...(['flash', 'flash-lite', 'pro', 'other'] as GeminiFamily[]).filter((f) => f !== family)];
  const ids = new Set(usable.map((m) => m.id));

  for (const preview of [false, true]) {
    for (const f of order) {
      const alias = LATEST_ALIAS[f];
      if (!preview && alias && ids.has(alias)) return alias;
      const best = sortModels(usable.filter((m) => m.preview === preview && familyOf(m.id) === f))[0];
      if (best) return best.id;
    }
  }
  return usable[0].id;
}

// Cache em memória da lista por chave (a função vive alguns minutos entre chamadas)
const listCache = new Map<string, { at: number; models: GeminiModelInfo[] }>();
const LIST_TTL_MS = 60 * 60 * 1000;

/** Lista com cache de 1 hora por chave, para o substituto não custar uma busca a cada pedido. */
export async function cachedGeminiModels(apiKey: string): Promise<GeminiModelInfo[]> {
  const hit = listCache.get(apiKey);
  if (hit && Date.now() - hit.at < LIST_TTL_MS) return hit.models;
  const models = await fetchGeminiModels(apiKey);
  listCache.set(apiKey, { at: Date.now(), models });
  return models;
}

// Modelo que já deu 404 nesta instância → substituto, para não errar de novo a cada pedido
const unavailable = new Map<string, { at: number; replacement: string }>();
const UNAVAILABLE_TTL_MS = 60 * 60 * 1000;

export function knownReplacement(model: string): string | undefined {
  const hit = unavailable.get(model);
  if (!hit) return undefined;
  if (Date.now() - hit.at > UNAVAILABLE_TTL_MS) {
    unavailable.delete(model);
    return undefined;
  }
  return hit.replacement;
}

export function rememberReplacement(model: string, replacement: string): void {
  unavailable.set(model, { at: Date.now(), replacement });
}
