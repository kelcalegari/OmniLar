import { assertEquals, assert } from 'https://deno.land/std@0.168.0/testing/asserts.ts';
import {
  aiMessageBody,
  ANALYZE_SYSTEM,
  ANSWER_SYSTEM,
  ASK_SYSTEM,
  buildAskPrompt,
  formatConversation,
  formatLogs,
  maskSupportText,
  normalizeAnalyze,
  normalizeAnswer,
  normalizeAsk,
  normalizeSuggest,
  SUPPORT_TOPICS,
} from './logic.ts';

Deno.test('maskSupportText tira e-mail, JWT, token e telefone', () => {
  const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcdefghijklmnop';
  const out = maskSupportText(`ana@exemplo.com ${jwt} Bearer abcdefghijklmnopqrstuv (11) 98765-4321`);
  assert(!out.includes('ana@exemplo.com'));
  assert(!out.includes(jwt));
  assert(!out.includes('abcdefghijklmnopqrstuv'));
  assert(!out.includes('98765-4321'));
});

Deno.test('maskSupportText mantém ids e horários', () => {
  const text = '2026-12-18T10:00:00Z id 9fd636ad-7751-4298-9594-793cef536974 1734567890123';
  assertEquals(maskSupportText(text), text);
});

Deno.test('formatLogs corta os mais antigos quando passa do limite', () => {
  const entries = Array.from({ length: 50 }, (_, i) => ({ t: `t${i}`, l: 'info', c: 'nav', m: 'x'.repeat(40) }));
  const out = formatLogs(entries, 600);
  assert(out.startsWith('...'));
  assert(out.endsWith('x'.repeat(40)));
  assert(out.includes('t49'));
});

Deno.test('normalizeSuggest aceita só tipos e ids conhecidos', () => {
  const r = normalizeSuggest({ kind: 'outro', title: '  Erro   ao fechar ', similarTicketIds: ['a', 'z'] }, ['a']);
  assertEquals(r, { kind: 'duvida', title: 'Erro ao fechar', similarTicketIds: ['a'] });
});

Deno.test('normalizeAnswer ignora resposta vazia e marca a mensagem como automática', () => {
  assertEquals(normalizeAnswer({ answer: '  ' }), null);
  const r = normalizeAnswer({ answer: 'Vá em Ajustes › Casa.', confident: true })!;
  assert(aiMessageBody(r).includes('Se isso não resolver'));
  assert(aiMessageBody({ ...r, confident: false }).includes('equipe do Omni Lar vai olhar'));
});

Deno.test('normalizeAnalyze preenche listas vazias', () => {
  const r = normalizeAnalyze({ summary: 's' });
  assertEquals(r.evidence, []);
  assertEquals(r.nextSteps, []);
  assertEquals(r.draftReply, '');
});

Deno.test('formatConversation avisa do print de tela', () => {
  const out = formatConversation([{ author_kind: 'user', body: 'olha', attachment_path: 't/a.png' }]);
  assert(out.includes('[anexou um print de tela]'));
});

Deno.test('as instruções levam a base de ajuda gerada', () => {
  assert(ANSWER_SYSTEM.includes('# Fechamento do ciclo (Super Pix)'));
  assert(!ANSWER_SYSTEM.includes('# Registros técnicos e erros comuns'));
  assert(ANALYZE_SYSTEM.includes('# Fechamento do ciclo (Super Pix)'));
  assert(ANALYZE_SYSTEM.includes('# Registros técnicos e erros comuns'));
});

Deno.test('SUPPORT_TOPICS lista os títulos dos temas da base de usuário', () => {
  assert(SUPPORT_TOPICS.length >= 10);
  assert(SUPPORT_TOPICS.includes('Perguntas frequentes'));
  assert(SUPPORT_TOPICS.every((t) => t.length > 0 && !t.startsWith('#')));
});

Deno.test('normalizeAsk só aceita temas que existem e corta em 3', () => {
  const known = ['Fôlego', 'Empréstimos entre moradores', 'Perguntas frequentes', 'Caixinhas'];
  const out = normalizeAsk(
    {
      answer: ' Estorne pelo histórico. ',
      confident: true,
      topics: ['# Empréstimos entre moradores', 'fôlego', 'Tema inventado', 'Fôlego', 'Caixinhas', 'Perguntas frequentes'],
    },
    known,
  );
  assertEquals(out, {
    answer: 'Estorne pelo histórico.',
    confident: true,
    topics: ['Empréstimos entre moradores', 'Fôlego', 'Caixinhas'],
  });
});

Deno.test('normalizeAsk sem resposta devolve null e sem confident é inseguro', () => {
  assertEquals(normalizeAsk({ answer: '  ' }), null);
  assertEquals(normalizeAsk({ answer: 'x', topics: 'nada' })?.confident, false);
  assertEquals(normalizeAsk({ answer: 'x', topics: 'nada' })?.topics, []);
});

Deno.test('pergunta da Central sai limpa e o prompt traz a base', () => {
  assert(!buildAskPrompt('meu e-mail é ana@exemplo.com').includes('ana@exemplo.com'));
  assert(ASK_SYSTEM.includes('Fechamento do Ciclo'));
  assert(ASK_SYSTEM.includes('"topics"'));
});
