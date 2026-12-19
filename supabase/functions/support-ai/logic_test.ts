import { assertEquals, assert } from 'https://deno.land/std@0.168.0/testing/asserts.ts';
import {
  aiMessageBody,
  ANALYZE_SYSTEM,
  describeAiError,
  ANSWER_SYSTEM,
  askCacheKey,
  ASK_SYSTEM,
  buildAnswerPrompt,
  buildAskPrompt,
  keywords,
  selectKnowledge,
  splitTopics,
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
  // Resposta automática: a base vai na mensagem, só com os temas da dúvida
  const prompt = buildAnswerPrompt('Fechamento', 'Como faço o Super Pix do fechamento do ciclo?');
  assert(prompt.includes('# Fechamento do ciclo (Super Pix)'));
  assert(!prompt.includes('# Registros técnicos e erros comuns'));
  assert(!ANSWER_SYSTEM.includes('# Fechamento do ciclo (Super Pix)'));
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

Deno.test('pergunta da Central sai limpa e o prompt traz só os temas dela', () => {
  assert(!buildAskPrompt('meu e-mail é ana@exemplo.com').includes('ana@exemplo.com'));
  assert(ASK_SYSTEM.includes('"topics"'));
  // As instruções listam todos os títulos, sem o texto dos temas
  for (const t of SUPPORT_TOPICS) assert(ASK_SYSTEM.includes(`- ${t}`));
  assert(ASK_SYSTEM.length < 4000);
  const prompt = buildAskPrompt('Como convido um morador novo para a casa?');
  assert(prompt.includes('# Casa, moradores e permissões'));
  assert(prompt.includes('# Visão geral do Omni Lar'));
  assert(prompt.length < 15_000);
});

Deno.test('splitTopics separa os temas da base de usuário', () => {
  const topics = splitTopics();
  assertEquals(topics.map((t) => t.title), SUPPORT_TOPICS);
  assert(topics.every((t) => t.text.startsWith(`# ${t.title}`)));
});

Deno.test('keywords ignora acento, palavras comuns e plural simples', () => {
  assertEquals(keywords('Como eu pago as faturas do cartão?'), ['pago', 'fatura', 'cartao']);
});

Deno.test('selectKnowledge escolhe pelos assuntos e cai nas perguntas frequentes', () => {
  const emprestimo = selectKnowledge('Registrei errado um empréstimo para o morador');
  assert(emprestimo.includes('# Empréstimos entre moradores'));
  const nada = selectKnowledge('xyzw');
  assert(nada.startsWith('# Visão geral do Omni Lar'));
  assert(nada.includes('# Perguntas frequentes'));
  // Média bem menor que a base inteira (~38 mil caracteres)
  const amostras = ['caixinha meta', 'notificação não chega', 'importar fatura pdf', 'fôlego negativo', 'plano premium'];
  const media = amostras.map((q) => selectKnowledge(q).length).reduce((a, b) => a + b, 0) / amostras.length;
  assert(media < 12_000, `média ${media}`);
});

Deno.test('askCacheKey ignora maiúsculas, acento e pontuação, e muda com a base', async () => {
  const a = await askCacheKey('Como convido um morador?');
  assertEquals(a, await askCacheKey('como  CONVIDO um morador'));
  assert(a !== await askCacheKey('Como convido um morador?', 'outra base'));
  assertEquals(a.length, 64);
});

Deno.test('describeAiError mostra a causa real só na análise do admin', () => {
  const timeout = Object.assign(new Error('O modelo gemini-4-hydrogen não respondeu em 35 s.'), { name: 'GeminiTimeoutError' });
  const admin = describeAiError(timeout, { model: 'gemini-4-hydrogen', technical: true });
  assertEquals(admin.code, 'timeout');
  assertEquals(admin.status, 504);
  assert(admin.message.includes('gemini-4-hydrogen'));
  assert(admin.message.includes('Modelo da IA'));
  const user = describeAiError(timeout, { model: 'gemini-4-hydrogen', technical: false });
  assert(!user.message.includes('gemini'));

  const quota = Object.assign(new Error('limite'), { name: 'GeminiQuotaExhaustedError', scope: 'day', status: 429 });
  assert(describeAiError(quota, { model: 'm', technical: true }).message.includes('cota diária'));

  const api = new Error('Erro na API do Gemini (400): {"error":"bad"}');
  const d = describeAiError(api, { model: 'm', technical: true });
  assertEquals(d.code, 'model');
  assert(d.message.includes('400'));

  assertEquals(describeAiError(new Error('Nenhuma resposta gerada pelo modelo.'), { model: 'm', technical: true }).code, 'empty');
  assertEquals(describeAiError(new Error('x'), { model: 'm', technical: false }).code, 'unexpected');
});
