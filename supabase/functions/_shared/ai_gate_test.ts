import { assert, assertEquals } from 'https://deno.land/std@0.168.0/testing/asserts.ts';
import { evaluateAiGate, normalizeStatus, OPEN_STATUS, supportLimit, type AiRuntimeStatus } from './ai_gate.ts';

const status = (over: Partial<AiRuntimeStatus> = {}): AiRuntimeStatus => ({ ...OPEN_STATUS, ...over });

Deno.test('tudo ligado e sem teto: libera', () => {
  assertEquals(evaluateAiGate(status(), 'capture', false), { allowed: true });
});

Deno.test('interruptor geral desliga a chave do app; chave própria passa se o admin deixou', () => {
  const off = status({ ai_enabled: false });
  const d = evaluateAiGate(off, 'import', false);
  assert(!d.allowed && d.reason === 'off');
  assert(!d.allowed && d.message.includes('OFX'));
  assertEquals(evaluateAiGate(off, 'import', true), { allowed: true });
  const strict = status({ ai_enabled: false, own_key_when_off: false });
  assert(!evaluateAiGate(strict, 'import', true).allowed);
});

Deno.test('recurso desligado só afeta ele', () => {
  const s = status({ disabled_features: ['support_ask'] });
  const d = evaluateAiGate(s, 'support_ask', false);
  assert(!d.allowed && d.reason === 'feature_off');
  assertEquals(evaluateAiGate(s, 'support_answer', false), { allowed: true });
});

Deno.test('teto atingido para a chave do app; chave própria sempre passa', () => {
  const s = status({ budget_blocked: 'month', own_key_when_off: false });
  const d = evaluateAiGate(s, 'capture', false);
  assert(!d.allowed && d.reason === 'budget_month');
  assertEquals(evaluateAiGate(s, 'capture', true), { allowed: true });
  const day = evaluateAiGate(status({ budget_blocked: 'day' }), 'support_analyze', false);
  assert(!day.allowed && day.message.includes('dia'));
});

Deno.test('limite do suporte: painel sobrepõe o código', () => {
  assertEquals(supportLimit(status(), 'ask', 30), 30);
  assertEquals(supportLimit(status({ support_limits: { ask: 10 } }), 'ask', 30), 10);
  assertEquals(supportLimit(status({ support_limits: { ask: 0 } }), 'ask', 30), 0);
});

Deno.test('normalizeStatus aceita o JSON do banco e cai no aberto quando falta', () => {
  assertEquals(normalizeStatus(null), OPEN_STATUS);
  const s = normalizeStatus({
    ai_enabled: false,
    disabled_features: ['nfce'],
    own_key_when_off: false,
    budget_blocked: 'day',
    support_limits: { ask: 5, x: 'a' },
    spent_day_usd: 1.2,
  });
  assertEquals(s, {
    ai_enabled: false,
    disabled_features: ['nfce'],
    own_key_when_off: false,
    budget_blocked: 'day',
    support_limits: { ask: 5 },
  });
});
