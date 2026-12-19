-- 0132: diagnóstico da IA do suporte.
--
-- O "Analisar com IA" do painel falhava de vez em quando com "Falha 0" (o app
-- perdia a conexão porque o modelo levava mais de um minuto) e o banco só
-- guardava status 'error', sem dizer por quê. Agora cada uso registra o modelo,
-- quanto tempo levou e, se falhou, a causa.
alter table public.support_ai_usage
  add column if not exists model text,
  add column if not exists duration_ms integer,
  add column if not exists error text;

comment on column public.support_ai_usage.model is 'Modelo do Gemini usado (o substituto rápido, se houve troca).';
comment on column public.support_ai_usage.duration_ms is 'Tempo total da chamada à função support-ai, em ms.';
comment on column public.support_ai_usage.error is 'Causa da falha, com código entre colchetes (timeout, quota, busy, model, empty, unexpected).';
