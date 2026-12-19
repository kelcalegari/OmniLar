import { assertAlmostEquals, assertEquals } from 'https://deno.land/std@0.168.0/testing/asserts.ts';
import { addUsage, costUsd, priceFor, UNKNOWN_MODEL_PRICE, usageFromMetadata } from './ai_pricing.ts';

Deno.test('preço pelo id do modelo', () => {
  assertEquals(priceFor('gemini-3.1-flash-lite').input, 0.25);
  assertEquals(priceFor('gemini-3.1-flash-lite-preview').output, 1.5);
  assertEquals(priceFor('gemini-3-flash-preview').input, 0.5);
  assertEquals(priceFor('gemini-3.6-flash').input, 0.75);
  assertEquals(priceFor('gemini-2.5-flash-lite').input, 0.1);
  assertEquals(priceFor('gemini-3.1-pro-preview').output, 12);
  assertEquals(priceFor('gemini-4-hydrogen').input, 1.5);
  assertEquals(priceFor('gemini-flash-latest'), UNKNOWN_MODEL_PRICE);
  assertEquals(priceFor(undefined), UNKNOWN_MODEL_PRICE);
});

Deno.test('usageMetadata vira entrada, saída (com raciocínio) e cache', () => {
  const u = usageFromMetadata({
    promptTokenCount: 10_700,
    candidatesTokenCount: 400,
    thoughtsTokenCount: 100,
    cachedContentTokenCount: 10_000,
    totalTokenCount: 11_200,
  });
  assertEquals(u, { input: 10_700, output: 500, cached: 10_000 });
  // Só o total: conta como saída (pior caso)
  assertEquals(usageFromMetadata({ totalTokenCount: 2000 }), { input: 0, output: 2000, cached: 0 });
  assertEquals(usageFromMetadata(undefined), { input: 0, output: 0, cached: 0 });
});

Deno.test('custo de uma pergunta da Central no Flash-Lite', () => {
  // 10.700 de entrada a 0,25 + 500 de saída a 1,50 por milhão
  assertAlmostEquals(costUsd('gemini-3.1-flash-lite', { input: 10_700, output: 500, cached: 0 }), 0.003425, 1e-9);
  // Com 10 mil em cache: 700 × 0,25 + 10.000 × 0,025 + 500 × 1,50
  assertAlmostEquals(costUsd('gemini-3.1-flash-lite', { input: 10_700, output: 500, cached: 10_000 }), 0.001175, 1e-9);
});

Deno.test('soma de duas chamadas', () => {
  assertEquals(addUsage({ input: 1, output: 2, cached: 0 }, { input: 3, output: 4, cached: 1 }), { input: 4, output: 6, cached: 1 });
  assertEquals(addUsage({ input: 1, output: 2, cached: 0 }, undefined), { input: 1, output: 2, cached: 0 });
});
