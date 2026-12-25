import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { corsHeaders } from '../_shared/cors.ts';
import { GeminiProvider, GeminiQuotaExhaustedError } from '../_shared/ai_provider.ts';
import { appModelFor, fallbackRecorder } from '../_shared/ai_settings.ts';
import { maskSensitiveData } from '../_shared/mask.ts';
import { recordAiUsage, reserveAiQuota } from '../_shared/usage.ts';
import { AiDisabledError, requireAiAllowed } from '../_shared/ai_gate.ts';
import { HttpError, requireHouseMember } from '../_shared/auth.ts';
import {
  type NfceAnalysis,
  allowedUrl,
  asksForCaptcha,
  decodeBody,
  frameUrl,
  pageText,
  parseStandardLayout,
  sefazError,
} from './page.ts';

/**
 * Consulta a NFC-e pelo link do QR Code: baixa a página pública da Sefaz do
 * estado e devolve loja, data, total e itens no mesmo formato do capture-read.
 * O layout padrão da Sefaz é lido sem IA; outro layout vai para a IA como texto.
 *
 * Falha devolve `reason` (unavailable, captcha, not_found, invalid_qr, quota,
 * needs_ai) com uma mensagem simples; o detalhe técnico fica só no log da função.
 *
 * `allowAi: false` (quem ainda não deu a permissão da IA): lê o layout padrão
 * e, se precisar da IA, devolve `needs_ai` sem enviar nada; o app pergunta e
 * chama de novo. Sem o campo, vale como antes (pode usar a IA).
 */

const FETCH_TIMEOUT_MS = 15_000;
const MAX_PAGE_BYTES = 3_000_000;
const MAX_REDIRECTS = 5;
const MAX_AI_TEXT_CHARS = 60_000;

type FailureReason = 'unavailable' | 'captcha' | 'not_found' | 'invalid_qr' | 'quota' | 'needs_ai';

const MESSAGES: Record<FailureReason, string> = {
  unavailable: 'A Sefaz não respondeu agora.',
  captcha: 'A Sefaz deste estado não libera a consulta automática.',
  not_found: 'A nota ainda não aparece na Sefaz; pode levar alguns minutos depois da compra.',
  invalid_qr: 'Esse QR não parece ser de uma nota fiscal.',
  quota: 'A cota diária gratuita de leitura de documentos desta casa foi atingida. ' +
    'Adicione sua chave gratuita do Google AI Studio em Ajustes > Assistente IA para continuar.',
  needs_ai: 'Esta Sefaz usa um formato que só a leitura por IA entende.',
};

const STATUS: Record<FailureReason, number> = {
  unavailable: 502,
  captcha: 422,
  not_found: 404,
  invalid_qr: 400,
  quota: 429,
  needs_ai: 409,
};

/** Consulta que não deu certo: o motivo vai para o app, o detalhe para o log. */
class LookupFailure extends Error {
  constructor(public readonly reason: FailureReason, public readonly detail: string) {
    super(MESSAGES[reason]);
  }
}

const AI_PROMPT = `
Você lê a página pública de consulta de uma NFC-e (cupom fiscal eletrônico) da Sefaz e extrai os dados dela.
Todos os valores em CENTAVOS inteiros (R$ 17,50 vira 1750). Datas no formato YYYY-MM-DD.
- total_cents é o "Valor a pagar" (já com descontos).
- Cada item: descrição, quantidade, valor unitário e valor total do item.
- Se a página disser que a nota não foi encontrada, ainda não foi processada ou houve erro, devolva found=false.

Retorne EXCLUSIVAMENTE um objeto JSON:
{
  "found": boolean,
  "total_cents": number,
  "discount_cents": number,
  "issue_date": string | null,
  "merchant_name": string | null,
  "merchant_cnpj": string | null,
  "items": [{ "title": string, "quantity": number, "unit_cents": number, "amount_cents": number }]
}

TEXTO DA PÁGINA:
`;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

/** Lê a resposta aos poucos e para assim que passa do tamanho máximo. */
async function readLimited(res: Response): Promise<Uint8Array> {
  const chunks: Uint8Array[] = [];
  let size = 0;
  if (res.body) {
    for await (const chunk of res.body) {
      size += chunk.length;
      // Sair do laço cancela o resto do download
      if (size > MAX_PAGE_BYTES) throw new LookupFailure('unavailable', `página com mais de ${MAX_PAGE_BYTES} bytes`);
      chunks.push(chunk);
    }
  }
  const buffer = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    buffer.set(chunk, offset);
    offset += chunk.length;
  }
  return buffer;
}

/** Baixa a página seguindo redirecionamentos, todos dentro de .gov.br. */
async function fetchPage(start: URL): Promise<{ html: string; url: URL }> {
  let url = start;
  for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), FETCH_TIMEOUT_MS);
    let res: Response;
    try {
      res = await fetch(url, {
        redirect: 'manual',
        signal: controller.signal,
        headers: {
          'User-Agent':
            'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
          'Accept': 'text/html,application/xhtml+xml',
          'Accept-Language': 'pt-BR,pt;q=0.9',
        },
      });
    } catch (e) {
      clearTimeout(timer);
      throw new LookupFailure('unavailable', controller.signal.aborted
        ? `timeout em ${url.host}`
        : `falha de rede em ${url.host}: ${(e as Error).message}`);
    }

    // O mesmo prazo vale para o corpo: servidor que manda aos pingos também é cortado
    let buffer: Uint8Array;
    try {
      if (res.status >= 300 && res.status < 400) {
        const location = res.headers.get('location') || '';
        const next = allowedUrl(location, url);
        await res.body?.cancel();
        if (!next) throw new LookupFailure('unavailable', `redirecionou para fora do governo: ${location}`);
        url = next;
        continue;
      }
      if (!res.ok) {
        await res.body?.cancel();
        throw new LookupFailure('unavailable', `HTTP ${res.status} em ${url.host}`);
      }

      buffer = await readLimited(res);
    } catch (e) {
      if (e instanceof LookupFailure) throw e;
      throw new LookupFailure('unavailable', controller.signal.aborted
        ? `timeout em ${url.host}`
        : `falha de rede em ${url.host}: ${(e as Error).message}`);
    } finally {
      clearTimeout(timer);
    }
    return { html: decodeBody(buffer, res.headers.get('content-type')), url };
  }
  throw new LookupFailure('unavailable', 'redirecionamentos demais');
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  // Preenchido quando o pedido vai para a IA, para registrar a falha
  let failedUsage: Parameters<typeof recordAiUsage>[0] | undefined;

  try {
    const body = await req.json();
    const { url: rawUrl, userApiKey, userModel, houseId: requestedHouseId, allowAi } = body;

    const { userId, houseId } = await requireHouseMember(req, requestedHouseId);

    const start = typeof rawUrl === 'string' ? allowedUrl(rawUrl.trim()) : null;
    if (!start) {
      throw new LookupFailure('invalid_qr', `endereço fora da Sefaz: ${String(rawUrl).slice(0, 120)}`);
    }

    let page = await fetchPage(start);
    let parsed = parseStandardLayout(page.html);
    if (!parsed && pageText(page.html).length < 400) {
      const frame = frameUrl(page.html, page.url);
      if (frame) {
        page = await fetchPage(frame);
        parsed = parseStandardLayout(page.html);
      }
    }

    if (parsed) {
      return json({ success: true, source: 'sefaz', analysis: parsed });
    }

    if (asksForCaptcha(page.html) || /SecurityVerify/i.test(page.url.pathname)) {
      throw new LookupFailure('captcha', `verificação de pessoa em ${page.url.host}`);
    }

    const refusal = sefazError(page.html);
    if (refusal) {
      const notFound = /n[aã]o (?:foi )?(?:encontrad|localizad)/i.test(refusal);
      throw new LookupFailure(notFound ? 'not_found' : 'invalid_qr', `${page.url.host}: ${refusal}`);
    }

    // Layout desconhecido: a IA lê o texto da página, se a pessoa permitiu
    if (allowAi === false) {
      throw new LookupFailure('needs_ai', `layout desconhecido em ${page.url.host}, sem permissão da IA`);
    }
    const text = maskSensitiveData(pageText(page.html)).slice(0, MAX_AI_TEXT_CHARS);
    if (text.length < 80) {
      throw new LookupFailure('unavailable', `página vazia em ${page.url.host}`);
    }

    const headerKey = req.headers.get('x-user-gemini-key') || undefined;
    const headerModel = req.headers.get('x-user-gemini-model') || undefined;
    const effectiveApiKey = userApiKey || headerKey;
    const effectiveModel = userModel || headerModel;
    const hasCustomKey = Boolean(effectiveApiKey && effectiveApiKey.trim().length > 0);

    // Interruptor e teto de gasto do painel (migration 0134): só quando precisa da IA
    await requireAiAllowed('nfce', hasCustomKey);

    const quotaCheck = await reserveAiQuota(houseId, userId, 'nfce', hasCustomKey);
    if (!quotaCheck.allowed) {
      await recordAiUsage({
        houseId,
        memberId: userId,
        feature: 'nfce',
        model: effectiveModel || 'system-quota',
        ownKey: hasCustomKey,
        status: 'rate_limited',
      });
      throw new LookupFailure('quota', `cota da casa ${houseId}`);
    }

    // Chave própria usa o modelo escolhido em Ajustes; a chave do app usa o do painel /admin
    const provider = hasCustomKey
      ? new GeminiProvider(effectiveApiKey, effectiveModel)
      : new GeminiProvider(undefined, await appModelFor('nfce'), { onModelFallback: fallbackRecorder('nfce') });
    failedUsage = {
      houseId,
      memberId: userId,
      feature: 'nfce',
      model: provider.effectiveModel,
      ownKey: hasCustomKey,
      status: 'error',
      reservationId: quotaCheck.reservationId,
    };
    const response = await provider.generateStructuredJson<NfceAnalysis>(AI_PROMPT + text);
    failedUsage = undefined;
    await recordAiUsage({
      houseId,
      memberId: userId,
      feature: 'nfce',
      model: response.model ?? provider.effectiveModel,
      usage: response.usage,
      ownKey: hasCustomKey,
      status: 'success',
      reservationId: quotaCheck.reservationId,
    });

    const ai = response.data;
    if (!ai || ai.found === false) {
      throw new LookupFailure('not_found', `IA não achou a nota na página de ${page.url.host}`);
    }
    const items = (ai.items || [])
      .filter((it) => it && it.title && it.amount_cents > 0)
      .map((it) => ({ ...it, quantity: it.quantity > 0 ? it.quantity : 1, is_common_expense: true }));
    return json({
      success: true,
      source: 'ai',
      analysis: {
        ...ai,
        found: true,
        title: ai.merchant_name || 'Nota Fiscal (NFC-e)',
        is_itemized: items.length > 0,
        items,
      },
    });
  } catch (error: any) {
    if (error instanceof LookupFailure) {
      console.warn(`nfce-read ${error.reason}: ${error.detail}`);
      return json({ success: false, reason: error.reason, error: error.message }, STATUS[error.reason]);
    }
    if (error instanceof GeminiQuotaExhaustedError) {
      return json({ success: false, reason: 'quota', error: error.message }, 429);
    }
    if (error instanceof AiDisabledError) {
      return json({ success: false, reason: 'ai_off', code: error.code, error: error.message }, error.status);
    }
    if (error instanceof HttpError) {
      return json({ success: false, error: error.message }, error.status);
    }
    console.error('nfce-read erro inesperado:', error);
    return json({ success: false, reason: 'unavailable', error: MESSAGES.unavailable }, 500);
  } finally {
    // Não houve leitura: fica registrado e a vaga na cota volta
    if (failedUsage) await recordAiUsage(failedUsage);
  }
});
