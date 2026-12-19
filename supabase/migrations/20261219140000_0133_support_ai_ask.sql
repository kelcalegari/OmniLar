-- ==============================================================================
-- 0133: Central de ajuda pergunta à IA (função support-ai, ação 'ask')
-- ==============================================================================
-- A Central de ajuda do app (rota /ajuda) mostra os temas de
-- Documentacao/ajuda/usuario e deixa a pessoa perguntar à IA, que responde na
-- hora com base nesses temas. A pergunta não abre chamado e não é guardada; só
-- o uso entra em support_ai_usage para o limite diário (30 por pessoa).
-- ==============================================================================

alter table public.support_ai_usage drop constraint if exists support_ai_usage_action_check;
alter table public.support_ai_usage
  add constraint support_ai_usage_action_check check (action in ('suggest', 'answer', 'analyze', 'ask'));
