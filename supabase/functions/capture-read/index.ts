import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { corsHeaders } from '../_shared/cors.ts';
import { GeminiBusyError, GeminiProvider, GeminiQuotaExhaustedError } from '../_shared/ai_provider.ts';
import { appModelFor, fallbackRecorder } from '../_shared/ai_settings.ts';
import { maskSensitiveData } from '../_shared/mask.ts';
import { recordAiUsage, reserveAiQuota } from '../_shared/usage.ts';
import { AiDisabledError, aiDisabledBody, requireAiAllowed } from '../_shared/ai_gate.ts';
import { HttpError, requireHouseMember } from '../_shared/auth.ts';

// ~7,5 MB de arquivo em base64
const MAX_IMAGE_BASE64_CHARS = 10_000_000;
// Texto extraído no aparelho: acima disso é cortado
const MAX_OCR_TEXT_CHARS = 60_000;

export interface DocumentItemProposal {
  title: string;
  amount_cents: number;
  category_hint?: string;
  is_common_expense: boolean; // true para despesas ordinárias do lar; false para obras/reserva (proprietário)
}

export interface DocumentAnalysisResult {
  title: string;
  total_cents: number;
  due_date?: string;
  issue_date?: string;
  barcode?: string;
  category_suggestion: string;
  confidence: number;
  is_itemized: boolean;
  items: DocumentItemProposal[];
  merchant_name?: string;
  merchant_cnpj?: string;
  raw_notes?: string;
}

const OCR_PROMPT = `
Você é o assistente contábil e auditor inteligente do Omni Lar, um aplicativo de gestão financeira para lares compartilhados e repúblicas.
Sua missão é extrair com precisão cirúrgica todas as informações da imagem enviada (recibo, cupom fiscal NFC-e, boleto bancário ou demonstrativo de condomínio).

REGRAS DE CONVERSÃO FINANCEIRA:
1. Todos os valores monetários DEVEM ser retornados em CENTAVOS (inteiros, ex: R$ 150,50 vira 15050; R$ 800,00 vira 80000).
2. Se o documento for um BOLETO DE CONDOMÍNIO com demonstrativo detalhado de cobrança:
   - Marque 'is_itemized' como true.
   - Desmembre cada linha do rateio no array 'items':
     * Taxa de Condomínio / Cota Ordinária -> 'is_common_expense': true
     * Consumo de Água / Esgoto -> 'is_common_expense': true
     * Consumo de Gás -> 'is_common_expense': true
     * Fundo de Reserva / Obras Estruturais / Manutenção Predial -> 'is_common_expense': false (deverá ser rateado com o proprietário do imóvel)
   - A soma de todos os 'amount_cents' dos sub-itens deve bater com o 'total_cents' do boleto.
3. Se for cupom de supermercado/farmácia com itens avulsos:
   - Marque 'is_itemized' como true apenas se os itens individuais estiverem legíveis.
4. Identifique o código de barras ou linha digitável numérica do boleto se presente.
5. Datas devem estar no formato ISO YYYY-MM-DD.
6. Descontos, abatimentos e créditos devem vir como item com 'amount_cents' NEGATIVO; o sistema abate esse valor dos demais itens.

Retorne EXCLUSIVAMENTE um objeto JSON válido seguindo a estrutura:
{
  "title": string,
  "total_cents": number,
  "due_date": string | null,
  "issue_date": string | null,
  "barcode": string | null,
  "category_suggestion": string,
  "confidence": number,
  "is_itemized": boolean,
  "items": [
    {
      "title": string,
      "amount_cents": number,
      "category_hint": string,
      "is_common_expense": boolean
    }
  ],
  "merchant_name": string | null,
  "merchant_cnpj": string | null,
  "raw_notes": string | null
}
`;

function formatBrl(cents: number): string {
  return `R$ ${(cents / 100).toFixed(2).replace('.', ',')}`;
}

/**
 * O banco só aceita itens com amount_cents > 0. Descontos (itens negativos) são
 * abatidos proporcionalmente dos itens positivos, mantendo a soma igual ao total.
 * Itens zerados são descartados. Se o desconto consumir tudo, o documento deixa
 * de ser itemizado.
 */
function normalizeItems(result: DocumentAnalysisResult): void {
  if (!Array.isArray(result.items) || result.items.length === 0) return;

  const items = result.items
    .map((it) => ({ ...it, amount_cents: Math.round(Number(it.amount_cents) || 0) }))
    .filter((it) => it.amount_cents !== 0);
  const positives = items.filter((it) => it.amount_cents > 0);
  const discount = items
    .filter((it) => it.amount_cents < 0)
    .reduce((sum, it) => sum - it.amount_cents, 0);
  const positiveSum = positives.reduce((sum, it) => sum + it.amount_cents, 0);

  if (discount === 0) {
    result.items = positives;
    return;
  }

  const note = (msg: string) => {
    result.raw_notes = (result.raw_notes ? result.raw_notes + '. ' : '') + msg;
  };

  if (positiveSum - discount < positives.length) {
    result.items = [];
    result.is_itemized = false;
    note(`Desconto de ${formatBrl(discount)} maior que os itens; documento lançado sem detalhamento`);
    return;
  }

  const shares = positives.map((it) => (it.amount_cents * discount) / positiveSum);
  const cuts = shares.map((s) => Math.floor(s));
  let remainder = discount - cuts.reduce((a, b) => a + b, 0);
  const order = shares
    .map((s, i) => [s - cuts[i], i] as [number, number])
    .sort((a, b) => b[0] - a[0]);
  for (let k = 0; remainder > 0; k = (k + 1) % order.length) {
    const i = order[k][1];
    if (positives[i].amount_cents - cuts[i] > 1) {
      cuts[i]++;
      remainder--;
    }
  }

  result.items = positives.map((it, i) => ({ ...it, amount_cents: it.amount_cents - cuts[i] }));
  note(`Desconto de ${formatBrl(discount)} abatido proporcionalmente dos itens`);
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  // Preenchido depois da autenticação, para registrar o uso quando a IA falha
  let usageContext:
    | { houseId: string; userId: string; model: string; ownKey: boolean; reservationId?: string }
    | undefined;

  try {
    const body = await req.json();
    const {
      imageBase64,
      mimeType = 'image/jpeg',
      ocrRawText,
      userApiKey,
      userModel,
      houseId: requestedHouseId,
    } = body;

    const { userId, houseId } = await requireHouseMember(req, requestedHouseId);

    if (!imageBase64 && !ocrRawText) {
      return new Response(
        JSON.stringify({ error: 'Nenhuma imagem ou texto de documento fornecido para processamento.' }),
        { status: 400, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    if (typeof imageBase64 === 'string' && imageBase64.length > MAX_IMAGE_BASE64_CHARS) {
      return new Response(
        JSON.stringify({ error: 'Arquivo grande demais para leitura. Envie uma imagem menor.' }),
        { status: 413, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    // Chave ou modelo podem vir no corpo JSON ou nos cabeçalhos HTTP
    const headerKey = req.headers.get('x-user-gemini-key') || undefined;
    const headerModel = req.headers.get('x-user-gemini-model') || undefined;
    const effectiveApiKey = userApiKey || headerKey;
    const effectiveModel = userModel || headerModel;

    const hasCustomKey = Boolean(effectiveApiKey && effectiveApiKey.trim().length > 0);

    // Interruptor e teto de gasto do painel (migration 0134)
    await requireAiAllowed('capture', hasCustomKey);

    // Cota diária da casa (só quando usa a chave do sistema)
    const quotaCheck = await reserveAiQuota(houseId, userId, 'capture', hasCustomKey);
    if (!quotaCheck.allowed) {
      await recordAiUsage({
        houseId,
        memberId: userId,
        feature: 'capture',
        model: effectiveModel || 'system-quota',
        ownKey: hasCustomKey,
        status: 'rate_limited',
      });

      return new Response(
        JSON.stringify({
          error:
            'A cota diária gratuita de leitura de documentos desta casa foi atingida. ' +
            'Adicione sua chave gratuita do Google AI Studio em Ajustes > Assistente IA para continuar.',
          rateLimited: true,
          scope: 'day',
        }),
        { status: 429, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    // Chave própria usa o modelo escolhido em Ajustes; a chave do app usa o do painel /admin
    const provider = hasCustomKey
      ? new GeminiProvider(effectiveApiKey, effectiveModel)
      : new GeminiProvider(undefined, await appModelFor('capture'), { onModelFallback: fallbackRecorder('capture') });
    usageContext = { houseId, userId, model: provider.effectiveModel, ownKey: hasCustomKey, reservationId: quotaCheck.reservationId };

    let fullPrompt = OCR_PROMPT;
    if (ocrRawText) {
      const sanitizedText = maskSensitiveData(String(ocrRawText).slice(0, MAX_OCR_TEXT_CHARS));
      fullPrompt += `\n\nTEXTO BRUTO PRÉ-EXTRAÍDO VIA OCR NATIVO DO DISPOSITIVO:\n${sanitizedText}`;
    }

    const response = await provider.generateStructuredJson<DocumentAnalysisResult>(
      fullPrompt,
      imageBase64,
      mimeType,
    );

    const result = response.data;
    usageContext = undefined;

    await recordAiUsage({
      houseId,
      memberId: userId,
      feature: 'capture',
      model: response.model ?? provider.effectiveModel,
      usage: response.usage,
      ownKey: hasCustomKey,
      status: 'success',
      reservationId: quotaCheck.reservationId,
    });

    // Descontos negativos viram abatimento nos itens (o banco exige amount_cents > 0)
    normalizeItems(result);

    // Validação de consistência de centavos: se itemized, verifica o balanço dos sub-itens
    if (result.is_itemized && result.items && result.items.length > 0) {
      const itemsSum = result.items.reduce((sum, it) => sum + (it.amount_cents || 0), 0);
      if (itemsSum !== result.total_cents) {
        result.raw_notes = (result.raw_notes ? result.raw_notes + '. ' : '') +
          `Aviso de conferência: soma dos sub-itens (${itemsSum}) difere do valor total (${result.total_cents}).`;
      }
    }

    return new Response(JSON.stringify({ success: true, analysis: result }), {
      status: 200,
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  } catch (error: any) {
    // IA desligada no painel ou teto atingido: esperar não adianta, a tela oferece preencher à mão
    if (error instanceof AiDisabledError) {
      return new Response(JSON.stringify(aiDisabledBody(error)), {
        status: error.status,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }
    // Limite do Gemini ou serviço sobrecarregado: o app decide entre esperar e tentar de novo ou preencher à mão
    if (error instanceof GeminiQuotaExhaustedError || error instanceof GeminiBusyError) {
      const isQuota = error instanceof GeminiQuotaExhaustedError;
      if (usageContext) {
        await recordAiUsage({
          houseId: usageContext.houseId,
          memberId: usageContext.userId,
          feature: 'capture',
          model: usageContext.model,
          ownKey: usageContext.ownKey,
          status: isQuota ? 'rate_limited' : 'error',
          reservationId: usageContext.reservationId,
        });
      }
      const waitHeader: Record<string, string> =
        error.scope !== 'day' && error.retryAfterS ? { 'Retry-After': String(error.retryAfterS) } : {};
      return new Response(
        JSON.stringify({
          success: false,
          error: error.message,
          rateLimited: isQuota,
          scope: error.scope,
          retry_after_s: error.scope === 'day' ? undefined : error.retryAfterS,
        }),
        {
          status: isQuota ? 429 : 503,
          headers: { ...corsHeaders, 'Content-Type': 'application/json', ...waitHeader },
        },
      );
    }

    if (error instanceof HttpError) {
      return new Response(
        JSON.stringify({ success: false, error: error.message }),
        { status: error.status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    // Outra falha da IA: fica registrada e a vaga na cota volta
    if (usageContext) {
      await recordAiUsage({
        houseId: usageContext.houseId,
        memberId: usageContext.userId,
        feature: 'capture',
        model: usageContext.model,
        ownKey: usageContext.ownKey,
        status: 'error',
        reservationId: usageContext.reservationId,
      });
    }

    return new Response(
      JSON.stringify({ success: false, error: error?.message || 'Erro inesperado no OCR/IA.' }),
      { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
    );
  }
});
