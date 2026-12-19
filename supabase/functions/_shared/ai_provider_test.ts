import { assert, assertEquals, assertRejects } from 'https://deno.land/std@0.168.0/testing/asserts.ts';
import { classifyQuotaError, GeminiProvider, GeminiTimeoutError, thinkingConfigFor } from './ai_provider.ts';

const body = (quotaId: string, retryDelay?: string) =>
  JSON.stringify({
    error: {
      code: 429,
      status: 'RESOURCE_EXHAUSTED',
      details: [
        { '@type': 'type.googleapis.com/google.rpc.QuotaFailure', violations: [{ quotaId }] },
        ...(retryDelay ? [{ '@type': 'type.googleapis.com/google.rpc.RetryInfo', retryDelay }] : []),
      ],
    },
  });

Deno.test('429 por minuto usa o retryDelay do Google', () => {
  const r = classifyQuotaError(429, body('GenerateRequestsPerMinutePerProjectPerModel-FreeTier', '34.2s'));
  assertEquals(r, { scope: 'minute', retryAfterS: 35 });
});

Deno.test('429 por dia não devolve espera', () => {
  const r = classifyQuotaError(429, body('GenerateRequestsPerDayPerProjectPerModel-FreeTier', '34s'));
  assertEquals(r, { scope: 'day' });
});

Deno.test('429 sem detalhes vira minuto com espera padrão', () => {
  assertEquals(classifyQuotaError(429, 'Too Many Requests'), { scope: 'minute', retryAfterS: 30 });
});

Deno.test('cabeçalho Retry-After vale quando não há RetryInfo', () => {
  assertEquals(classifyQuotaError(429, '{}', '12'), { scope: 'minute', retryAfterS: 12 });
});

// ---------------------------------------------------------------- prazo e raciocínio

const okBody = (parts: unknown[]) =>
  new Response(JSON.stringify({ candidates: [{ content: { parts } }] }), {
    status: 200,
    headers: { 'Content-Type': 'application/json' },
  });

async function withFetch(fake: typeof fetch, run: () => Promise<void>) {
  const original = globalThis.fetch;
  globalThis.fetch = fake;
  try {
    await run();
  } finally {
    globalThis.fetch = original;
  }
}

Deno.test('thinkingConfigFor só pede nível ao Gemini 3 em diante', () => {
  assertEquals(thinkingConfigFor('gemini-4-hydrogen', 'low'), { thinkingLevel: 'low' });
  assertEquals(thinkingConfigFor('gemini-3.1-flash-lite', 'low'), { thinkingLevel: 'low' });
  assertEquals(thinkingConfigFor('gemini-2.5-flash', 'low'), undefined);
  assertEquals(thinkingConfigFor('gemini-flash-latest', 'low'), undefined);
  assertEquals(thinkingConfigFor('gemini-4-hydrogen'), undefined);
});

Deno.test('modelo que não responde no prazo vira GeminiTimeoutError', async () => {
  await withFetch(((_url: string, init?: RequestInit) =>
    new Promise((_resolve, reject) => {
      init?.signal?.addEventListener('abort', () => reject(init.signal!.reason));
    })) as typeof fetch, async () => {
    const provider = new GeminiProvider('chave', 'gemini-4-hydrogen', { timeoutMs: 1200 });
    const error = await assertRejects(
      () => provider.generateChatJson({ contents: [{ role: 'user', text: 'oi' }] }),
      GeminiTimeoutError,
    );
    assertEquals((error as GeminiTimeoutError).model, 'gemini-4-hydrogen');
  });
});

Deno.test('manda thinkingLevel e repete sem ele se o modelo recusar', async () => {
  const bodies: any[] = [];
  await withFetch((async (_url: string, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body));
    bodies.push(body);
    if (body.generationConfig.thinkingConfig) {
      return new Response('{"error":{"message":"thinking level not supported"}}', { status: 400 });
    }
    return okBody([{ text: '{"ok":true}' }]);
  }) as typeof fetch, async () => {
    const provider = new GeminiProvider('chave', 'gemini-4-argon', { thinkingLevel: 'low' });
    const r = await provider.generateChatJson<{ ok: boolean }>({ contents: [{ role: 'user', text: 'oi' }] });
    assertEquals(r.data, { ok: true });
  });
  assertEquals(bodies.length, 2);
  assertEquals(bodies[0].generationConfig.thinkingConfig, { thinkingLevel: 'low' });
  assertEquals(bodies[1].generationConfig.thinkingConfig, undefined);
});

Deno.test('ignora as partes de raciocínio e lê o texto da resposta', async () => {
  await withFetch((() => Promise.resolve(okBody([{ text: 'pensando...', thought: true }, { text: '{"a":1}' }]))) as typeof fetch, async () => {
    const provider = new GeminiProvider('chave', 'gemini-4-hydrogen');
    const r = await provider.generateChatJson<{ a: number }>({ contents: [{ role: 'user', text: 'oi' }] });
    assertEquals(r.data, { a: 1 });
  });
});

Deno.test('resposta vazia diz o motivo', async () => {
  await withFetch((() =>
    Promise.resolve(new Response(JSON.stringify({ candidates: [{ finishReason: 'MAX_TOKENS' }] }), {
      status: 200,
      headers: { 'Content-Type': 'application/json' },
    }))) as typeof fetch, async () => {
    const provider = new GeminiProvider('chave', 'gemini-4-hydrogen');
    const error = await assertRejects(() => provider.generateChatJson({ contents: [{ role: 'user', text: 'oi' }] }));
    assert((error as Error).message.includes('MAX_TOKENS'));
  });
});
