import { assert, assertEquals } from 'https://deno.land/std@0.168.0/testing/asserts.ts';
import {
  familyOf,
  isModelUnavailableError,
  parseModelsList,
  pickFallbackModel,
  versionOf,
  type GeminiModelInfo,
} from './ai_models.ts';
import { GeminiProvider } from './ai_provider.ts';
import { modelForFeature } from './ai_models.ts';

const raw = (name: string, methods = ['generateContent', 'countTokens']) => ({
  name: `models/${name}`,
  displayName: name,
  supportedGenerationMethods: methods,
});

const info = (id: string): GeminiModelInfo => ({ id, displayName: id, preview: /preview|exp/.test(id) });

Deno.test('lista só modelos de texto com generateContent, estáveis e mais novos primeiro', () => {
  const models = parseModelsList({
    models: [
      raw('gemini-2.5-flash'),
      raw('gemini-3.5-flash-preview-05-20'),
      raw('gemini-3.1-flash-lite'),
      raw('text-embedding-004', ['embedContent']),
      raw('gemini-embedding-001', ['embedContent', 'generateContent']),
      raw('gemini-2.5-flash-image'),
      raw('gemini-2.5-flash-preview-tts'),
      raw('gemma-3-27b-it'),
      raw('gemini-3.1-flash-lite'),
      raw('gemini-flash-latest'),
    ],
  });
  assertEquals(models.map((m) => m.id), [
    'gemini-3.1-flash-lite',
    'gemini-2.5-flash',
    'gemini-flash-latest',
    'gemini-3.5-flash-preview-05-20',
  ]);
  assertEquals(models[3].preview, true);
});

Deno.test('família e versão', () => {
  assertEquals(familyOf('gemini-3.1-flash-lite'), 'flash-lite');
  assertEquals(familyOf('gemini-2.5-flash'), 'flash');
  assertEquals(familyOf('gemini-2.5-pro'), 'pro');
  assertEquals(versionOf('gemini-3.1-flash-lite'), 3.1);
  assertEquals(versionOf('gemini-flash-latest'), 0);
});

Deno.test('404 e 400 de modelo inexistente contam como modelo fora do ar; cota não', () => {
  assert(isModelUnavailableError(404, '{"error":{"status":"NOT_FOUND"}}'));
  assert(isModelUnavailableError(400, 'models/gemini-1.0-pro is not supported for generateContent'));
  assert(!isModelUnavailableError(400, 'Invalid JSON payload'));
  assert(!isModelUnavailableError(429, 'model quota exceeded'));
  assert(!isModelUnavailableError(503, 'model overloaded'));
});

Deno.test('substituto prefere o apelido -latest da mesma família', () => {
  const models = ['gemini-3.1-flash-lite', 'gemini-flash-lite-latest', 'gemini-2.5-flash', 'gemini-flash-latest'].map(info);
  assertEquals(pickFallbackModel(models, 'gemini-1.5-flash'), 'gemini-flash-latest');
  assertEquals(pickFallbackModel(models, 'gemini-2.0-flash-lite'), 'gemini-flash-lite-latest');
});

Deno.test('sem apelido, vai no estável mais novo da família e depois nas outras', () => {
  const models = ['gemini-2.5-flash', 'gemini-3.5-flash', 'gemini-3.6-flash-preview', 'gemini-2.5-pro'].map(info);
  assertEquals(pickFallbackModel(models, 'gemini-1.5-flash'), 'gemini-3.5-flash');
  assertEquals(pickFallbackModel(models, 'gemini-1.5-flash-lite'), 'gemini-3.5-flash');
  assertEquals(pickFallbackModel([info('gemini-2.5-pro')], 'gemini-1.5-flash'), 'gemini-2.5-pro');
});

Deno.test('prévia só quando não sobra estável; nada quando a lista está vazia', () => {
  assertEquals(pickFallbackModel([info('gemini-4-flash-preview')], 'gemini-1.5-flash'), 'gemini-4-flash-preview');
  assertEquals(pickFallbackModel([info('gemini-1.5-flash')], 'gemini-1.5-flash'), null);
  assertEquals(pickFallbackModel([], 'gemini-1.5-flash'), null);
});

Deno.test('modelo do uso, depois o padrão do admin, depois nada', () => {
  const row = { default_model: 'gemini-3.1-flash-lite', feature_models: { support: 'gemini-3.5-flash' } };
  assertEquals(modelForFeature(row, 'support'), 'gemini-3.5-flash');
  assertEquals(modelForFeature(row, 'capture'), 'gemini-3.1-flash-lite');
  assertEquals(modelForFeature({ default_model: ' ', feature_models: {} }, 'capture'), null);
  assertEquals(modelForFeature(null, 'capture'), null);
});

Deno.test('modelo desativado (404) troca sozinho por um válido e avisa', async () => {
  const originalFetch = globalThis.fetch;
  const calls: string[] = [];
  const fallbacks: string[] = [];
  globalThis.fetch = ((input: string | URL | Request) => {
    const url = String(input instanceof Request ? input.url : input);
    calls.push(url.replace(/\?.*$/, ''));
    if (url.includes('/models?')) {
      return Promise.resolve(new Response(JSON.stringify({ models: [raw('gemini-old-flash'), raw('gemini-flash-latest')] })));
    }
    if (url.includes('gemini-old-flash:generateContent')) {
      return Promise.resolve(new Response('{"error":{"code":404,"status":"NOT_FOUND"}}', { status: 404 }));
    }
    return Promise.resolve(new Response(JSON.stringify({
      candidates: [{ content: { parts: [{ text: '{"ok":true}' }] } }],
    })));
  }) as typeof fetch;
  try {
    const provider = new GeminiProvider('chave-de-teste', 'gemini-old-flash', {
      onModelFallback: (from, to) => {
        fallbacks.push(`${from}->${to}`);
      },
    });
    const result = await provider.generateStructuredJson<{ ok: boolean }>('oi');
    assertEquals(result.data, { ok: true });
    assertEquals(provider.effectiveModel, 'gemini-flash-latest');
    assertEquals(fallbacks, ['gemini-old-flash->gemini-flash-latest']);

    // Na mesma instância, o próximo provedor já nasce no substituto
    const next = new GeminiProvider('chave-de-teste', 'gemini-old-flash');
    assertEquals(next.effectiveModel, 'gemini-flash-latest');
    assertEquals(calls.filter((c) => c.endsWith('/models')).length, 1);
  } finally {
    globalThis.fetch = originalFetch;
  }
});
