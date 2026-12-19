/**
 * Provedor agnóstico de IA com implementação para o Google AI Studio (Gemini Flash).
 * A chave GEMINI_API_KEY reside nos segredos de ambiente da Edge Function,
 * com suporte nativo ao modelo BYOK (Bring Your Own Key) configurado pelo usuário.
 *
 * Se o modelo pedido foi desativado pelo Google (404), troca sozinho por um
 * modelo válido da lista atual (ai_models.ts) e avisa quem criou o provedor.
 */

import {
  cachedGeminiModels,
  isModelUnavailableError,
  knownReplacement,
  pickFallbackModel,
  rememberReplacement,
  versionOf,
} from './ai_models.ts';
import { type AiTokenUsage, usageFromMetadata } from './ai_pricing.ts';

/**
 * Modelo usado quando nem o app nem os segredos (AI_MODEL_*) escolhem um.
 * Igual ao padrão do app (lib/core/services/ai_config_service.dart). O antigo
 * 'gemini-1.5-flash' foi desativado pelo Google e passou a responder 404, o
 * que derrubava a IA do suporte (ela não recebe modelo do app).
 */
export const DEFAULT_GEMINI_MODEL = 'gemini-3.1-flash-lite';

export interface StructuredAiResponse<T> {
  data: T;
  rawText: string;
  tokensUsed?: number;
  /** Tokens de entrada, saída e cache (para o custo; ver ai_pricing.ts). */
  usage?: AiTokenUsage;
  /** Modelo que respondeu de fato (o substituto, se houve troca). */
  model?: string;
}

export interface ChatMessagePart {
  role: 'user' | 'model';
  text: string;
}

/**
 * 'minute' = limite por minuto (passa esperando); 'day' = cota diária (esperar não adianta);
 * 'server' = Gemini sobrecarregado ou fora do ar; 'invalid' = pedido ou resposta inválida.
 */
export type AiErrorScope = 'minute' | 'day' | 'server' | 'invalid';

export class GeminiQuotaExhaustedError extends Error {
  public readonly isCustomKey: boolean;
  public readonly status: number;
  public readonly scope: AiErrorScope;
  public readonly retryAfterS?: number;

  constructor(
    message: string,
    isCustomKey: boolean,
    status = 429,
    scope: AiErrorScope = 'minute',
    retryAfterS?: number,
  ) {
    super(message);
    this.name = 'GeminiQuotaExhaustedError';
    this.isCustomKey = isCustomKey;
    this.status = status;
    this.scope = scope;
    this.retryAfterS = retryAfterS;
  }
}

/** Gemini sobrecarregado (500/503/504) ou sem rede, mesmo depois das tentativas automáticas. */
export class GeminiBusyError extends Error {
  public readonly status: number;
  public readonly scope: AiErrorScope = 'server';
  public readonly retryAfterS: number;

  constructor(message: string, status = 503, retryAfterS = 20) {
    super(message);
    this.name = 'GeminiBusyError';
    this.status = status;
    this.retryAfterS = retryAfterS;
  }
}

/**
 * O modelo não respondeu dentro do tempo dado à chamada. Modelos grandes, que
 * "pensam" antes de responder, podem levar mais de um minuto com um prompt
 * longo; o app perde a conexão bem antes do limite de 150 s da Edge Function.
 */
export class GeminiTimeoutError extends Error {
  public readonly model: string;
  public readonly timeoutS: number;
  public readonly scope: AiErrorScope = 'server';

  constructor(model: string, timeoutS: number) {
    super(`O modelo ${model} não respondeu em ${timeoutS} s.`);
    this.name = 'GeminiTimeoutError';
    this.model = model;
    this.timeoutS = timeoutS;
  }
}

/** Nível de raciocínio ("thinking") pedido ao Gemini 3 em diante. */
export type GeminiThinkingLevel = 'low' | 'medium' | 'high';

/**
 * thinkingConfig para o modelo, ou nada quando não dá para saber se ele aceita.
 * Gemini 3 e 4 usam thinkingLevel ('low' vale em todos os de texto; 'minimal'
 * dá erro em alguns). Aliases como gemini-flash-latest e a série 2.5 ficam
 * com o padrão do Google.
 */
export function thinkingConfigFor(model: string, level?: GeminiThinkingLevel): Record<string, unknown> | undefined {
  if (!level) return undefined;
  return versionOf(model) >= 3 ? { thinkingLevel: level } : undefined;
}

/** Erro 400 do Google por causa do thinkingConfig (modelo que não aceita o nível pedido). */
export function isThinkingConfigError(status: number, errorBody: string): boolean {
  return status === 400 && /thinking/i.test(errorBody);
}

/** Espera máxima absorvida dentro da própria função antes de devolver o erro ao app. */
const MAX_INLINE_WAIT_S = 10;
const MAX_ATTEMPTS = 3;
const TRANSIENT_STATUS = new Set([500, 502, 503, 504]);

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** Atraso de 1s, 2s... com variação aleatória, para não repetir no mesmo instante. */
function backoffMs(attempt: number): number {
  return 1000 * 2 ** attempt + Math.floor(Math.random() * 500);
}

/** Lê o escopo e a espera sugerida de um 429 do Gemini (QuotaFailure e RetryInfo). */
export function classifyQuotaError(
  status: number,
  errorBody: string,
  retryAfterHeader?: string | null,
): { scope: AiErrorScope; retryAfterS?: number } {
  let retryAfterS: number | undefined;
  const header = Number(retryAfterHeader);
  if (retryAfterHeader && Number.isFinite(header) && header >= 0) retryAfterS = Math.ceil(header);

  let quotaIds = '';
  try {
    const details = JSON.parse(errorBody)?.error?.details;
    if (Array.isArray(details)) {
      for (const d of details) {
        const type = String(d?.['@type'] ?? '');
        if (type.endsWith('RetryInfo') && typeof d.retryDelay === 'string') {
          const seconds = parseFloat(d.retryDelay);
          if (Number.isFinite(seconds)) retryAfterS = Math.ceil(seconds);
        }
        if (type.endsWith('QuotaFailure') && Array.isArray(d.violations)) {
          quotaIds += d.violations.map((v: any) => `${v?.quotaId ?? ''} ${v?.quotaMetric ?? ''}`).join(' ');
        }
      }
    }
  } catch (_) {
    // Corpo que não é JSON: segue só com o texto
  }

  const text = `${quotaIds} ${errorBody}`.toLowerCase();
  if (text.includes('perday') || text.includes('per day') || text.includes('daily')) {
    return { scope: 'day' };
  }
  // Sem sinal de cota diária: tratamos como limite por minuto, com espera padrão se o Google não disse
  return { scope: 'minute', retryAfterS: retryAfterS ?? 30 };
}

export interface AiProvider {
  generateStructuredJson<T>(
    prompt: string,
    imageBase64?: string,
    mimeType?: string,
  ): Promise<StructuredAiResponse<T>>;

  generateChatJson<T>(params: {
    systemInstruction?: string;
    contents: ChatMessagePart[];
    temperature?: number;
  }): Promise<StructuredAiResponse<T>>;
}

/** Troca automática de modelo: o pedido era [from] e foi atendido por [to]. */
export type ModelFallbackListener = (from: string, to: string) => void | Promise<void>;

export interface GeminiProviderOptions {
  onModelFallback?: ModelFallbackListener;
  /**
   * Tempo total de cada chamada (tentativas incluídas), em ms. Passado esse
   * tempo, a chamada é cancelada com GeminiTimeoutError. Sem valor, espera o
   * quanto a Edge Function deixar.
   */
  timeoutMs?: number;
  /** Raciocínio pedido aos modelos que aceitam (ver thinkingConfigFor). */
  thinkingLevel?: GeminiThinkingLevel;
}

export class GeminiProvider implements AiProvider {
  private readonly apiKey: string;
  private model: string;
  private readonly onModelFallback?: ModelFallbackListener;
  private readonly timeoutMs?: number;
  private readonly thinkingLevel?: GeminiThinkingLevel;
  /** Modelo pedido originalmente (antes de qualquer troca automática). */
  readonly requestedModel: string;

  constructor(userApiKey?: string, userModel?: string, options: GeminiProviderOptions = {}) {
    // 1. Prioridade: Chave e modelo customizados pelo usuário (BYOK - Bring Your Own Key)
    // 2. Fallback: Chave e modelo padrão do sistema configurados nos segredos do Supabase
    this.apiKey = userApiKey?.trim() || Deno.env.get('GEMINI_API_KEY') || '';
    this.model = userModel?.trim() || Deno.env.get('AI_MODEL_CHAT') || Deno.env.get('AI_MODEL_VISION') || DEFAULT_GEMINI_MODEL;
    this.requestedModel = this.model;
    this.onModelFallback = options.onModelFallback;
    this.timeoutMs = options.timeoutMs;
    this.thinkingLevel = options.thinkingLevel;
    // Já se sabe nesta instância que o modelo saiu do ar: vai direto no substituto
    const replacement = knownReplacement(this.model);
    if (replacement) this.model = replacement;

    if (!this.apiKey) {
      throw new Error(
        'Nenhuma chave de IA configurada. ' +
        'Adicione sua chave gratuita do Google AI Studio em Ajustes > Assistente IA no app ou assine o plano Pro.',
      );
    }
  }

  get usingCustomKey(): boolean {
    return Boolean(this.apiKey && this.apiKey !== Deno.env.get('GEMINI_API_KEY'));
  }

  get effectiveModel(): string {
    return this.model;
  }

  async generateStructuredJson<T>(
    prompt: string,
    imageBase64?: string,
    mimeType = 'image/jpeg',
  ): Promise<StructuredAiResponse<T>> {
    const parts: any[] = [{ text: prompt }];

    if (imageBase64) {
      parts.push({
        inlineData: {
          mimeType,
          data: imageBase64,
        },
      });
    }

    const payload = {
      contents: [
        {
          role: 'user',
          parts,
        },
      ],
      generationConfig: {
        responseMimeType: 'application/json',
        temperature: 0.1, // Alta determinística para extração financeira
      },
    };

    return this._executePost<T>(payload);
  }

  async generateChatJson<T>(params: {
    systemInstruction?: string;
    contents: ChatMessagePart[];
    temperature?: number;
  }): Promise<StructuredAiResponse<T>> {
    const payload: any = {
      contents: params.contents.map((c) => ({
        role: c.role,
        parts: [{ text: c.text }],
      })),
      generationConfig: {
        responseMimeType: 'application/json',
        temperature: params.temperature ?? 0.2,
      },
    };

    if (params.systemInstruction) {
      payload.systemInstruction = {
        parts: [{ text: params.systemInstruction }],
      };
    }

    return this._executePost<T>(payload);
  }

  private get _url(): string {
    return `https://generativelanguage.googleapis.com/v1beta/models/${this.model}:generateContent?key=${this.apiKey}`;
  }

  /**
   * Procura um substituto para o modelo atual na lista do Google. Devolve
   * falso quando não há (a lista falhou ou não tem outro modelo usável).
   */
  private async _switchToFallback(): Promise<boolean> {
    const failed = this.model;
    let next: string | null = null;
    try {
      next = pickFallbackModel(await cachedGeminiModels(this.apiKey), failed, [this.requestedModel]);
    } catch (e) {
      console.error('Falha ao listar modelos para o substituto:', (e as Error)?.message ?? e);
    }
    if (!next) return false;
    console.warn(`Modelo ${failed} indisponível no Gemini; usando ${next}.`);
    rememberReplacement(this.requestedModel, next);
    this.model = next;
    try {
      await this.onModelFallback?.(this.requestedModel, next);
    } catch (_) {
      // Avisar é melhor esforço: a resposta ao usuário vem primeiro
    }
    return true;
  }

  private async _executePost<T>(payload: any): Promise<StructuredAiResponse<T>> {
    let response: Response | undefined;
    let switchedModel = false;
    let useThinking = Boolean(this.thinkingLevel);
    const deadline = this.timeoutMs ? Date.now() + this.timeoutMs : undefined;
    const timeoutS = this.timeoutMs ? Math.round(this.timeoutMs / 1000) : 0;
    const remaining = () => (deadline === undefined ? undefined : deadline - Date.now());
    /** Espera antes de tentar de novo, se ainda couber no tempo; senão, desiste por tempo. */
    const waitOrTimeout = async (ms: number) => {
      const left = remaining();
      if (left !== undefined && left - ms < 1000) throw new GeminiTimeoutError(this.model, timeoutS);
      await sleep(ms);
    };

    for (let attempt = 0; attempt < MAX_ATTEMPTS; attempt++) {
      const isLast = attempt === MAX_ATTEMPTS - 1;
      const url = this._url;
      const thinkingConfig = useThinking ? thinkingConfigFor(this.model, this.thinkingLevel) : undefined;
      const body = JSON.stringify(
        thinkingConfig
          ? { ...payload, generationConfig: { ...payload.generationConfig, thinkingConfig } }
          : payload,
      );
      const left = remaining();
      if (left !== undefined && left < 1000) throw new GeminiTimeoutError(this.model, timeoutS);
      let okJson: unknown;
      try {
        response = await fetch(url, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
          },
          body,
          signal: left !== undefined ? AbortSignal.timeout(left) : undefined,
        });
        // O corpo é lido aqui, ainda sob o mesmo prazo
        if (response.ok) okJson = await response.json();
      } catch (e) {
        const name = (e as Error)?.name;
        if (name === 'TimeoutError' || name === 'AbortError') throw new GeminiTimeoutError(this.model, timeoutS);
        if (e instanceof SyntaxError) throw new Error('O Gemini devolveu uma resposta que não é JSON.');
        // Falha de rede: tenta de novo e, esgotadas as tentativas, avisa que o serviço está ocupado
        if (isLast) throw new GeminiBusyError('A leitura por IA não respondeu agora.', 503);
        await waitOrTimeout(backoffMs(attempt));
        continue;
      }

      if (response.ok) return this._parse<T>(okJson);

      const errorBody = await response.text();
      // Detecção de cota/tokens esgotados no Google AI Studio (RESOURCE_EXHAUSTED / 429)
      if (
        response.status === 429 ||
        errorBody.includes('RESOURCE_EXHAUSTED') ||
        errorBody.toLowerCase().includes('quota')
      ) {
        const { scope, retryAfterS } = classifyQuotaError(
          response.status,
          errorBody,
          response.headers.get('retry-after'),
        );
        // Espera curta de limite por minuto é absorvida aqui, sem o app perceber
        if (scope === 'minute' && !isLast && retryAfterS !== undefined && retryAfterS <= MAX_INLINE_WAIT_S) {
          await waitOrTimeout(retryAfterS * 1000 + Math.floor(Math.random() * 500));
          continue;
        }
        const msg = scope === 'day'
          ? (this.usingCustomKey
            ? 'A cota diária da sua chave pessoal do Google AI Studio foi esgotada. Confira sua cota no AI Studio.'
            : 'A cota diária gratuita do app foi esgotada temporariamente. Você pode cadastrar sua chave gratuita do Google AI Studio em Ajustes.')
          : (this.usingCustomKey
            ? 'O limite de requisições por minuto da sua chave pessoal do Google AI Studio foi atingido. Aguarde um instante.'
            : 'A leitura por IA está com muitos pedidos neste minuto. Aguarde um instante.');
        throw new GeminiQuotaExhaustedError(msg, this.usingCustomKey, response.status, scope, retryAfterS);
      }

      // Modelo que não aceita o nível de raciocínio pedido: repete sem ele
      if (thinkingConfig && isThinkingConfigError(response.status, errorBody)) {
        console.warn(`Modelo ${this.model} recusou thinkingConfig; repetindo sem ele.`);
        useThinking = false;
        attempt--;
        continue;
      }

      // Modelo desativado ou inexistente: troca uma vez por um válido e tenta de novo
      if (!switchedModel && isModelUnavailableError(response.status, errorBody)) {
        switchedModel = true;
        if (await this._switchToFallback()) {
          attempt--;
          continue;
        }
      }

      if (TRANSIENT_STATUS.has(response.status)) {
        if (isLast) throw new GeminiBusyError('A leitura por IA está sobrecarregada agora.', response.status);
        await waitOrTimeout(backoffMs(attempt));
        continue;
      }

      throw new Error(`Erro na API do Gemini (${response.status}): ${errorBody}`);
    }

    throw new GeminiBusyError('A leitura por IA não respondeu agora.', 503);
  }

  /** Lê a resposta do generateContent. */
  private _parse<T>(json: any): StructuredAiResponse<T> {
    const candidate = json?.candidates?.[0];
    // Modelos que pensam devolvem partes de raciocínio (thought: true) antes do texto
    const parts: any[] = Array.isArray(candidate?.content?.parts) ? candidate.content.parts : [];
    const textContent = parts.find((p) => typeof p?.text === 'string' && p.text.trim() && !p.thought)?.text;

    if (!textContent) {
      const reason = candidate?.finishReason ?? json?.promptFeedback?.blockReason;
      throw new Error(`Nenhuma resposta gerada pelo modelo${reason ? ` (motivo: ${reason})` : ''}.`);
    }

    try {
      const parsedData = JSON.parse(textContent) as T;
      return {
        data: parsedData,
        rawText: textContent,
        tokensUsed: json.usageMetadata?.totalTokenCount,
        usage: usageFromMetadata(json.usageMetadata),
        model: this.model,
      };
    } catch (e) {
      throw new Error(`Falha ao deserializar JSON gerado pelo modelo: ${textContent}`);
    }
  }
}
