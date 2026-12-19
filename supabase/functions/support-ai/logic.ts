/**
 * Regras puras da IA do suporte (sem rede), para testar com `deno test`.
 */
import { maskSensitiveData } from '../_shared/mask.ts';
import { SUPPORT_KNOWLEDGE, SUPPORT_TECH_KNOWLEDGE } from './knowledge.ts';

export type SupportKind = 'bug' | 'melhoria' | 'funcionalidade' | 'duvida';
export const SUPPORT_KINDS: SupportKind[] = ['bug', 'melhoria', 'funcionalidade', 'duvida'];

export interface SupportLogEntry {
  t?: string;
  l?: string;
  c?: string;
  m?: string;
}

export interface SupportMessageRow {
  author_kind: 'user' | 'staff' | 'ai';
  body: string;
  created_at?: string;
  attachment_path?: string | null;
}

/** Limites diários por pessoa (a cota do Gemini é do app, não da casa). */
export const DAILY_LIMITS = { suggest: 40, answer: 15, analyze: 200, ask: 30 } as const;

/**
 * Limpeza antes de mandar texto à IA: além de CPF e cartão (mask.ts),
 * tira e-mails, tokens (JWT, Bearer, chaves) e telefones.
 */
export function maskSupportText(text: string): string {
  if (!text) return '';
  return maskSensitiveData(text)
    .replace(/\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g, '[token]')
    .replace(/\b(Bearer|apikey|api_key|access_token|refresh_token|token|key)\s*[:=]?\s*[A-Za-z0-9._\-]{16,}/gi, '$1 [token]')
    .replace(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '[e-mail]')
    .replace(/\(\d{2}\)\s?9?\d{4}-?\d{4}\b|\b\d{2}\s9?\d{4}-\d{4}\b/g, '[telefone]');
}

/** Registros em texto compacto, dos mais recentes, até [maxChars]. */
export function formatLogs(entries: SupportLogEntry[], maxChars = 30000): string {
  const lines: string[] = [];
  let size = 0;
  for (let i = entries.length - 1; i >= 0; i--) {
    const e = entries[i] ?? {};
    const line = `${e.t ?? '?'} [${(e.l ?? 'info').toUpperCase()}] ${e.c ?? ''}: ${maskSupportText(String(e.m ?? ''))}`;
    if (size + line.length + 1 > maxChars) {
      lines.push(`... (${i + 1} registros mais antigos omitidos)`);
      break;
    }
    lines.push(line);
    size += line.length + 1;
  }
  return lines.reverse().join('\n');
}

export function formatConversation(messages: SupportMessageRow[], maxChars = 12000): string {
  const who = { user: 'USUÁRIO', staff: 'SUPORTE', ai: 'RESPOSTA AUTOMÁTICA' } as const;
  const text = messages
    .map((m) =>
      `${who[m.author_kind] ?? 'USUÁRIO'}: ${maskSupportText(m.body)}${m.attachment_path ? ' [anexou um print de tela]' : ''}`
    )
    .join('\n\n');
  return text.length > maxChars ? text.slice(text.length - maxChars) : text;
}

// ------------------------------------------------------------------ Sugestão
export interface SuggestResult {
  kind: SupportKind;
  title: string;
  similarTicketIds: string[];
}

export function buildSuggestPrompt(text: string, ownTickets: { id: string; title: string; kind: string }[]): string {
  const list = ownTickets.length
    ? ownTickets.map((t) => `- id=${t.id} | ${t.kind} | ${maskSupportText(t.title)}`).join('\n')
    : '(nenhum)';
  return `Você classifica chamados de suporte do app Omni Lar (pt-BR).
Tipos: "bug" (algo quebrado ou errado), "melhoria" (melhorar algo que já existe),
"funcionalidade" (pedir algo novo), "duvida" (como usar).

Texto do usuário:
"""${maskSupportText(text).slice(0, 4000)}"""

Chamados ainda abertos deste mesmo usuário:
${list}

Responda só JSON: {"kind": "...", "title": "título curto de até 80 caracteres, sem ponto final",
"similarTicketIds": ["ids da lista acima que tratam do MESMO assunto; vazio se nenhum"]}`;
}

export function normalizeSuggest(raw: unknown, allowedIds: string[]): SuggestResult {
  const r = (raw ?? {}) as Record<string, unknown>;
  const kind = SUPPORT_KINDS.includes(r.kind as SupportKind) ? (r.kind as SupportKind) : 'duvida';
  const title = String(r.title ?? '').replace(/\s+/g, ' ').trim().slice(0, 80);
  const ids = Array.isArray(r.similarTicketIds) ? r.similarTicketIds.map(String) : [];
  return { kind, title, similarTicketIds: ids.filter((id) => allowedIds.includes(id)).slice(0, 3) };
}

// ------------------------------------------------------- Resposta automática
export interface AnswerResult {
  answer: string;
  confident: boolean;
}

export const ANSWER_SYSTEM = `Você é a resposta automática do suporte do app Omni Lar.
Responda em português do Brasil, em tom simples e cordial, em no máximo 8 linhas,
usando SÓ as informações da base de conhecimento abaixo. Indique o caminho nas telas
quando souber (ex.: Ajustes › Casa). Não invente telas, botões ou funções.
Se a base não responder a dúvida com segurança, ou se a resposta depender dos dados
da casa da pessoa (valores, lançamentos, um ciclo específico), diga que a equipe vai
responder em breve e marque confident=false. Nunca peça senha, código ou dados bancários.
Responda só JSON: {"answer": "texto", "confident": true|false}

A base de conhecimento vem na mensagem, antes da dúvida: só os temas que têm a ver com ela.`;

/** Dúvida do chamado com os temas da base que têm a ver com ela (ver selectKnowledge). */
export function buildAnswerPrompt(title: string, conversation: string): string {
  const base = selectKnowledge(`${title}\n${conversation}`);
  return `BASE DE CONHECIMENTO (temas escolhidos para esta dúvida):\n${base}\n\n---\nTítulo: ${maskSupportText(title)}\n\n${conversation}`;
}

export function normalizeAnswer(raw: unknown): AnswerResult | null {
  const r = (raw ?? {}) as Record<string, unknown>;
  const answer = String(r.answer ?? '').trim();
  if (!answer) return null;
  return { answer: answer.slice(0, 3000), confident: r.confident === true };
}

/** Texto gravado na conversa: deixa claro que é automático. */
export function aiMessageBody(result: AnswerResult): string {
  const tail = result.confident
    ? 'Se isso não resolver, responda aqui que a equipe continua com você.'
    : 'A equipe do Omni Lar vai olhar o seu chamado e responder aqui.';
  return `${result.answer}\n\n${tail}`;
}

// ------------------------------------------------- Central de ajuda (ask)
/**
 * Títulos dos temas da base de usuário (as linhas "# " de cada arquivo de
 * Documentacao/ajuda/usuario). O app liga a citação ao artigo por esse título.
 */
export const SUPPORT_TOPICS: string[] = SUPPORT_KNOWLEDGE.split('\n')
  .filter((l) => l.startsWith('# '))
  .map((l) => l.slice(2).trim());

export interface AskResult {
  answer: string;
  confident: boolean;
  topics: string[];
}

export const ASK_SYSTEM = `Você responde dúvidas na Central de ajuda do app Omni Lar.
Responda em português do Brasil, em tom simples e cordial, em no máximo 10 linhas,
usando SÓ as informações da base de conhecimento abaixo. A base é dividida em temas;
cada tema começa com uma linha "# Título". Indique o caminho nas telas quando souber
(ex.: Ajustes › Casa). Pode usar listas com "- " e **negrito**. Não invente telas,
botões, funções ou limites.
Em "topics" liste os títulos EXATOS (sem o "# ") dos temas que você usou, do mais para
o menos importante, no máximo 3.
Se a base não responder com segurança, ou se a resposta depender dos dados da casa da
pessoa (valores, lançamentos, um ciclo específico) ou de um erro no app, diga isso em
uma frase, sugira perguntar à equipe e marque confident=false.
Nunca peça senha, código ou dados bancários.
Responda só JSON: {"answer": "texto", "confident": true|false, "topics": ["Título"]}

A mensagem traz só os temas da base que parecem ter a ver com a pergunta. Se faltar
o tema certo, marque confident=false. Todos os temas que existem na Central:
${SUPPORT_TOPICS.map((t) => `- ${t}`).join('\n')}`;

/**
 * Pergunta da pessoa, limpa e com tamanho limitado, com os temas da base que
 * têm a ver com ela. Antes ia a base inteira (~10 mil tokens) em toda
 * pergunta; com a seleção ficam uns 2 a 4 mil.
 */
export function buildAskPrompt(question: string): string {
  const clean = maskSupportText(question).slice(0, 1000);
  return `BASE DE CONHECIMENTO (temas escolhidos para esta pergunta):\n${selectKnowledge(clean)}\n\n---\nPergunta: ${clean}`;
}

// ------------------------------------------- Seleção de temas e cache do ask
export interface KnowledgeTopic {
  title: string;
  text: string;
}

/** Os temas da base de usuário, cada um com o "# Título" e o texto até o próximo. */
export function splitTopics(knowledge: string = SUPPORT_KNOWLEDGE): KnowledgeTopic[] {
  const topics: KnowledgeTopic[] = [];
  for (const chunk of knowledge.split(/\n(?=# )/)) {
    const text = chunk.trim();
    if (!text.startsWith('# ')) continue;
    topics.push({ title: text.split('\n', 1)[0].slice(2).trim(), text });
  }
  return topics;
}

const STOPWORDS = new Set((
  'que com como para por uma uns umas dos das nos nas num numa pelo pela pelos pelas ' +
  'meu minha meus minhas seu sua seus suas ele ela eles elas voce voces isso esse essa este ' +
  'esta aqui ali mas mais muito pouco tem ter tenho temos foi ser sou era sao esta estou ' +
  'quando onde qual quais quem porque pois entao nao sim ainda depois antes sobre entre ' +
  'fazer faco faz posso pode consigo quero queria preciso gostaria app omni lar dia hoje'
).split(' '));

/** Minúsculas, sem acento e sem pontuação, com espaços simples. */
export function normalizeText(text: string): string {
  return text
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

/** Palavras que contam para a busca: sem as comuns e com plural simples cortado. */
export function keywords(text: string): string[] {
  const words = new Set<string>();
  for (const w of normalizeText(text).split(' ')) {
    if (w.length < 3 || STOPWORDS.has(w)) continue;
    words.add(w.length > 4 ? w.replace(/(oes|aes|es|s)$/, '') : w);
  }
  return [...words];
}

const TOPIC_INDEX = splitTopics().map((t) => ({
  ...t,
  titleNorm: normalizeText(t.title),
  bodyNorm: normalizeText(t.text),
}));

/** Tema com o mapa das telas: vai sempre junto, ajuda a indicar caminhos. */
const ALWAYS_TOPIC = 'Visão geral do Omni Lar';
/** Usado quando nenhuma palavra bate: as dúvidas mais comuns. */
const FALLBACK_TOPIC = 'Perguntas frequentes';

/**
 * Os temas da base que têm a ver com [text]: a visão geral e os 3 com mais
 * palavras em comum (palavra no título vale mais), sem passar de [maxChars].
 * Nenhuma palavra em comum: visão geral e perguntas frequentes.
 */
export function selectKnowledge(text: string, maxChars = 14_000, maxTopics = 3): string {
  const words = keywords(text);
  const scored = TOPIC_INDEX.map((t) => {
    let score = 0;
    for (const w of words) {
      if (t.titleNorm.includes(w)) score += 3;
      if (t.bodyNorm.includes(w)) score += 1;
    }
    return { t, score };
  })
    .filter((x) => x.score > 0 && x.t.title !== ALWAYS_TOPIC)
    .sort((a, b) => b.score - a.score)
    .slice(0, maxTopics)
    .map((x) => x.t);

  const chosen = [
    ...TOPIC_INDEX.filter((t) => t.title === ALWAYS_TOPIC),
    ...(scored.length ? scored : TOPIC_INDEX.filter((t) => t.title === FALLBACK_TOPIC)),
  ];
  const parts: string[] = [];
  let size = 0;
  for (const t of chosen) {
    if (parts.length && size + t.text.length > maxChars) break;
    parts.push(t.text);
    size += t.text.length + 2;
  }
  return parts.join('\n\n');
}

/** Respostas da Central guardadas por 7 dias (só as seguras). */
export const ASK_CACHE_TTL_MS = 7 * 24 * 3600 * 1000;

/**
 * Chave do cache: hash da pergunta normalizada e da versão da base. Mudou a
 * base, mudam as chaves e as respostas antigas deixam de valer. A pergunta
 * em si não é guardada.
 */
export async function askCacheKey(question: string, knowledge: string = SUPPORT_KNOWLEDGE): Promise<string> {
  return sha256(`${await sha256(knowledge)}|${normalizeText(question)}`);
}

async function sha256(text: string): Promise<string> {
  return sha256Bytes(new TextEncoder().encode(text));
}

async function sha256Bytes(data: Uint8Array<ArrayBuffer>): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', data);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export function normalizeAsk(raw: unknown, knownTopics: string[] = SUPPORT_TOPICS): AskResult | null {
  const r = (raw ?? {}) as Record<string, unknown>;
  const answer = String(r.answer ?? '').trim();
  if (!answer) return null;
  const norm = (t: string) => t.replace(/^#+\s*/, '').trim().toLowerCase();
  const byNorm = new Map(knownTopics.map((t) => [norm(t), t]));
  const topics: string[] = [];
  for (const t of Array.isArray(r.topics) ? r.topics : []) {
    const known = byNorm.get(norm(String(t)));
    if (known && !topics.includes(known)) topics.push(known);
  }
  return { answer: answer.slice(0, 3000), confident: r.confident === true, topics: topics.slice(0, 3) };
}

// ------------------------------------------------------------ Análise (admin)
export interface AnalyzeResult {
  summary: string;
  probableCause: string;
  evidence: string[];
  nextSteps: string[];
  draftReply: string;
  /** Modelo que fez a análise (pode ser o substituto rápido). */
  model?: string;
  /** Aviso para o admin, como a troca para o modelo rápido. */
  notice?: string;
}

export const ANALYZE_SYSTEM = `Você ajuda o desenvolvedor do app Omni Lar (Flutter + Supabase) a atender chamados.
Leia a conversa e os registros técnicos do aparelho (os mais recentes por último; erros
marcados com [ERROR]) e responda em português do Brasil, de forma objetiva.
Em "evidence" cite as linhas de registro que sustentam a causa (com horário).
Em "draftReply" escreva uma resposta curta e cordial para o usuário, sem jargão técnico,
sem prometer prazo. Se faltar informação, diga o que perguntar.
Responda só JSON: {"summary": "...", "probableCause": "...", "evidence": ["..."],
"nextSteps": ["..."], "draftReply": "..."}

Use os nomes das telas da base do usuário no rascunho e a base técnica para achar a causa.

BASE DO USUÁRIO (o que existe no app e onde fica):
${SUPPORT_KNOWLEDGE}

BASE TÉCNICA (como funciona por dentro, nunca citar ao usuário):
${SUPPORT_TECH_KNOWLEDGE}`;

export function buildAnalyzePrompt(params: {
  kind: string;
  title: string;
  platform?: string | null;
  device?: string | null;
  appBuild?: string | null;
  conversation: string;
  logs: string;
}): string {
  return `Chamado: ${params.kind} | ${maskSupportText(params.title)}
Aparelho: ${params.platform ?? '?'} | ${params.device ?? '?'} | build ${params.appBuild ?? '?'}

CONVERSA:
${params.conversation}

REGISTROS TÉCNICOS:
${params.logs || '(nenhum registro anexado)'}`;
}

function strList(v: unknown): string[] {
  return Array.isArray(v) ? v.map((x) => String(x).trim()).filter(Boolean).slice(0, 10) : [];
}

export function normalizeAnalyze(raw: unknown): AnalyzeResult {
  const r = (raw ?? {}) as Record<string, unknown>;
  return {
    summary: String(r.summary ?? '').trim(),
    probableCause: String(r.probableCause ?? '').trim(),
    evidence: strList(r.evidence),
    nextSteps: strList(r.nextSteps),
    draftReply: String(r.draftReply ?? '').trim(),
  };
}

/**
 * Tempo de cada chamada ao Gemini, por ação. O app perde a conexão se a
 * função demora demais (por volta de um minuto em rede móvel), então a
 * análise, que tem o prompt maior, para em 35 s e ainda tenta um modelo
 * rápido (ANALYZE_FALLBACK_TIMEOUT_MS) antes de desistir.
 */
export const AI_TIMEOUTS_MS: Record<keyof typeof DAILY_LIMITS, number> = {
  suggest: 15_000,
  answer: 25_000,
  ask: 25_000,
  analyze: 35_000,
};
export const ANALYZE_FALLBACK_TIMEOUT_MS = 20_000;

/** Erro da IA traduzido para o app: status HTTP, mensagem e código curto para os registros. */
export interface DescribedAiError {
  status: number;
  code: 'timeout' | 'quota' | 'busy' | 'model' | 'empty' | 'unexpected';
  message: string;
}

/**
 * Traduz um erro do Gemini. [technical] (análise no painel de administração)
 * inclui modelo, status do Google e o texto do erro; para quem abriu o
 * chamado a mensagem fica simples.
 */
export function describeAiError(error: any, params: { model: string; technical: boolean }): DescribedAiError {
  const { model, technical } = params;
  const name = String(error?.name ?? '');
  const raw = String(error?.message ?? error ?? '').replace(/\s+/g, ' ').trim();
  const short = raw.length > 300 ? `${raw.slice(0, 300)}…` : raw;

  if (name === 'GeminiTimeoutError') {
    return {
      status: 504,
      code: 'timeout',
      message: technical
        ? `${short} Tente de novo ou escolha um modelo mais rápido em Configurações › Modelo da IA.`
        : 'A IA demorou demais para responder. Tente de novo em instantes.',
    };
  }
  if (name === 'GeminiQuotaExhaustedError') {
    const scope = error?.scope === 'day' ? 'cota diária esgotada' : 'limite por minuto';
    return {
      status: 429,
      code: 'quota',
      message: technical
        ? `Gemini recusou por ${scope} (HTTP ${error?.status ?? 429}, modelo ${model}). ${short}`
        : 'A IA está ocupada agora. Tente de novo em instantes.',
    };
  }
  if (name === 'GeminiBusyError') {
    return {
      status: 503,
      code: 'busy',
      message: technical
        ? `Gemini sobrecarregado ou sem rede depois de 3 tentativas (HTTP ${error?.status ?? 503}, modelo ${model}).`
        : 'A IA está ocupada agora. Tente de novo em instantes.',
    };
  }
  if (raw.startsWith('Erro na API do Gemini')) {
    return {
      status: 502,
      code: 'model',
      message: technical ? `${short} (modelo ${model})` : 'Não foi possível usar a IA do suporte agora.',
    };
  }
  if (raw.startsWith('Nenhuma resposta') || raw.startsWith('Falha ao deserializar') || raw.includes('não é JSON')) {
    return {
      status: 502,
      code: 'empty',
      message: technical
        ? `O modelo ${model} não devolveu uma análise válida: ${short}`
        : 'Não foi possível usar a IA do suporte agora.',
    };
  }
  return {
    status: 500,
    code: 'unexpected',
    message: technical ? `Erro inesperado na função support-ai: ${short}` : 'Não foi possível usar a IA do suporte agora.',
  };
}
