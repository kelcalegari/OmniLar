-- ==============================================================================
-- 0134: ligar e desligar a IA pelo painel, teto de gasto e custo por chamada
-- ==============================================================================
-- Até aqui a única forma de desligar a IA era tirar o segredo GEMINI_API_KEY,
-- o que derrubava tudo de uma vez. E o registro de uso não dizia quanto cada
-- chamada custou: ai_usage guardava o total de tokens em tokens_out e
-- support_ai_usage nem guardava tokens. Agora:
--   - ai_settings ganha o interruptor geral, os interruptores por recurso, se
--     quem tem chave própria continua usando com a IA desligada, o teto de
--     gasto do dia e do mês (em dólar) e os limites diários do suporte.
--   - ai_usage e support_ai_usage guardam tokens de entrada, saída e cache e
--     o custo estimado em dólar (calculado na Edge Function pela tabela de
--     preço do modelo). ai_usage diz também se a chamada usou a chave do app
--     ou a do usuário: só a do app entra no gasto.
--   - Passou do teto, os pedidos com a chave do app param até virar o dia ou
--     o mês (horário de Brasília). Quem tem chave própria segue.
--   - ai_usage passa a ser gravada só pelas Edge Functions (chave de serviço):
--     sem isso, alguém poderia inserir custo falso e travar a IA de todos.
--   - public_ai_status(): o que o app precisa saber para esconder ou trocar
--     os botões de IA (sem valores de gasto). Vale também sem login, porque a
--     Central de ajuda abre sem conta na web.
-- ==============================================================================

-- 1. Interruptores, tetos e limites
alter table public.ai_settings
  add column if not exists ai_enabled boolean not null default true,
  add column if not exists disabled_features text[] not null default '{}',
  add column if not exists own_key_when_off boolean not null default true,
  add column if not exists daily_budget_usd numeric(10, 2),
  add column if not exists monthly_budget_usd numeric(10, 2),
  add column if not exists support_limits jsonb not null default '{}'::jsonb;

alter table public.ai_settings drop constraint if exists ai_settings_disabled_features_known;
alter table public.ai_settings
  add constraint ai_settings_disabled_features_known check (
    disabled_features <@ array['capture', 'import', 'nfce', 'assistant',
      'support_ask', 'support_answer', 'support_suggest', 'support_analyze']::text[]
  );
alter table public.ai_settings drop constraint if exists ai_settings_budgets_positive;
alter table public.ai_settings
  add constraint ai_settings_budgets_positive check (
    (daily_budget_usd is null or daily_budget_usd > 0) and (monthly_budget_usd is null or monthly_budget_usd > 0)
  );
alter table public.ai_settings drop constraint if exists ai_settings_support_limits_object;
alter table public.ai_settings
  add constraint ai_settings_support_limits_object check (jsonb_typeof(support_limits) = 'object');

comment on column public.ai_settings.ai_enabled is 'Interruptor geral da IA com a chave do app.';
comment on column public.ai_settings.disabled_features is 'Recursos de IA desligados um a um (capture, import, nfce, assistant, support_*).';
comment on column public.ai_settings.own_key_when_off is 'Com a IA desligada (ou o teto atingido), quem cadastrou chave própria continua usando.';
comment on column public.ai_settings.daily_budget_usd is 'Teto de gasto do dia com a chave do app, em US$. Nulo = sem teto.';
comment on column public.ai_settings.monthly_budget_usd is 'Teto de gasto do mês com a chave do app, em US$. Nulo = sem teto.';
comment on column public.ai_settings.support_limits is 'Limite diário por pessoa de cada ação do suporte (ask, answer, suggest, analyze); ausente = padrão do código.';

-- 2. Custo por chamada
alter table public.ai_usage
  add column if not exists tokens_cached integer not null default 0,
  add column if not exists cost_usd numeric(12, 6) not null default 0,
  add column if not exists key_source text not null default 'app';
alter table public.ai_usage drop constraint if exists ai_usage_key_source_check;
alter table public.ai_usage add constraint ai_usage_key_source_check check (key_source in ('app', 'own'));
-- A leitura da NFC-e passa a ser registrada com o próprio nome (antes entrava como capture)
alter table public.ai_usage drop constraint if exists ai_usage_feature_check;
alter table public.ai_usage
  add constraint ai_usage_feature_check check (feature in ('capture', 'import', 'assistant', 'nfce'));

comment on column public.ai_usage.tokens_in is 'Tokens de entrada (prompt, imagem). Antes da 0134 ficava 0.';
comment on column public.ai_usage.tokens_out is 'Tokens de saída, raciocínio incluído. Antes da 0134 guardava o total.';
comment on column public.ai_usage.tokens_cached is 'Parte da entrada cobrada como cache implícito do Gemini.';
comment on column public.ai_usage.cost_usd is 'Custo estimado em US$ pela tabela de preço do modelo (0 com chave própria).';
comment on column public.ai_usage.key_source is 'app = chave do Omni Lar (entra no gasto); own = chave do próprio usuário.';

alter table public.support_ai_usage
  add column if not exists tokens_in integer not null default 0,
  add column if not exists tokens_out integer not null default 0,
  add column if not exists tokens_cached integer not null default 0,
  add column if not exists cost_usd numeric(12, 6) not null default 0;

create index if not exists idx_ai_usage_created on public.ai_usage (created_at);
create index if not exists idx_support_ai_usage_created on public.support_ai_usage (created_at);

-- Só as Edge Functions gravam o uso (com a chave de serviço)
drop policy if exists ai_usage_insert_house_member on public.ai_usage;
revoke insert, update, delete on public.ai_usage from anon, authenticated;

-- 3. Gasto com a chave do app desde um instante
create or replace function public.ai_spend_usd(p_since timestamptz)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select sum(cost_usd) from public.ai_usage
                   where key_source = 'app' and created_at >= p_since), 0)
       + coalesce((select sum(cost_usd) from public.support_ai_usage
                   where created_at >= p_since), 0);
$$;
revoke execute on function public.ai_spend_usd(timestamptz) from public, anon, authenticated;

-- Início do dia e do mês no horário de Brasília
create or replace function public.ai_budget_periods()
returns table (day_start timestamptz, month_start timestamptz)
language sql
stable
set search_path = public
as $$
  select date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo',
         date_trunc('month', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
$$;
revoke execute on function public.ai_budget_periods() from public, anon, authenticated;

-- 4. Estado completo, lido pelas Edge Functions antes de chamar o Gemini
create or replace function public.ai_runtime_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.ai_settings%rowtype;
  v_day timestamptz;
  v_month timestamptz;
  v_spent_day numeric := 0;
  v_spent_month numeric := 0;
  v_blocked text;
begin
  select * into v_row from public.ai_settings where id;
  select day_start, month_start into v_day, v_month from public.ai_budget_periods();
  if v_row.daily_budget_usd is not null or v_row.monthly_budget_usd is not null then
    v_spent_day := public.ai_spend_usd(v_day);
    v_spent_month := public.ai_spend_usd(v_month);
  end if;
  if v_row.monthly_budget_usd is not null and v_spent_month >= v_row.monthly_budget_usd then
    v_blocked := 'month';
  elsif v_row.daily_budget_usd is not null and v_spent_day >= v_row.daily_budget_usd then
    v_blocked := 'day';
  end if;
  return jsonb_build_object(
    'ai_enabled', coalesce(v_row.ai_enabled, true),
    'disabled_features', to_jsonb(coalesce(v_row.disabled_features, '{}'::text[])),
    'own_key_when_off', coalesce(v_row.own_key_when_off, true),
    'budget_blocked', v_blocked,
    'support_limits', coalesce(v_row.support_limits, '{}'::jsonb),
    'spent_day_usd', v_spent_day,
    'spent_month_usd', v_spent_month
  );
end;
$$;
revoke execute on function public.ai_runtime_status() from public, anon, authenticated;
grant execute on function public.ai_runtime_status() to service_role;

-- 5. O que o app precisa saber (sem valores de gasto)
create or replace function public.public_ai_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_status jsonb := public.ai_runtime_status();
  v_reason text;
begin
  if not (v_status->>'ai_enabled')::boolean then
    v_reason := 'off';
  elsif v_status->>'budget_blocked' is not null then
    v_reason := 'budget';
  end if;
  return jsonb_build_object(
    'reason', v_reason,
    'disabled_features', v_status->'disabled_features',
    'own_key_when_off', v_status->'own_key_when_off'
  );
end;
$$;
revoke execute on function public.public_ai_status() from public;
grant execute on function public.public_ai_status() to anon, authenticated;

-- 6. Painel: ler e salvar
create or replace function public.admin_get_ai_controls()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.ai_settings%rowtype;
  v_day timestamptz;
  v_month timestamptz;
  v_by_feature jsonb;
begin
  perform public.require_platform_admin();
  select * into v_row from public.ai_settings where id;
  select day_start, month_start into v_day, v_month from public.ai_budget_periods();

  select coalesce(jsonb_agg(jsonb_build_object(
           'feature', feature, 'calls', calls, 'errors', errors,
           'tokens_in', tokens_in, 'tokens_out', tokens_out, 'cost_usd', cost_usd
         ) order by cost_usd desc, calls desc), '[]'::jsonb)
    into v_by_feature
  from (
    select feature, count(*) calls, count(*) filter (where status <> 'success') errors,
           sum(tokens_in) tokens_in, sum(tokens_out) tokens_out, sum(cost_usd) cost_usd
    from (
      select feature, status, tokens_in, tokens_out, cost_usd
      from public.ai_usage where key_source = 'app' and created_at >= v_month
      union all
      select 'support_' || action, status, tokens_in, tokens_out, cost_usd
      from public.support_ai_usage where created_at >= v_month
    ) u
    group by feature
  ) f;

  return jsonb_build_object(
    'ai_enabled', coalesce(v_row.ai_enabled, true),
    'disabled_features', to_jsonb(coalesce(v_row.disabled_features, '{}'::text[])),
    'own_key_when_off', coalesce(v_row.own_key_when_off, true),
    'daily_budget_usd', v_row.daily_budget_usd,
    'monthly_budget_usd', v_row.monthly_budget_usd,
    'support_limits', coalesce(v_row.support_limits, '{}'::jsonb),
    'spent_day_usd', public.ai_spend_usd(v_day),
    'spent_month_usd', public.ai_spend_usd(v_month),
    'own_key_calls_month', (select count(*) from public.ai_usage where key_source = 'own' and created_at >= v_month),
    'by_feature_month', v_by_feature,
    'updated_at', v_row.updated_at,
    'updated_by_name', (select full_name from public.profiles where id = v_row.updated_by)
  );
end;
$$;

create or replace function public.admin_set_ai_controls(
  p_ai_enabled boolean,
  p_disabled_features text[],
  p_own_key_when_off boolean,
  p_daily_budget_usd numeric,
  p_monthly_budget_usd numeric,
  p_support_limits jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_features text[] := coalesce(p_disabled_features, '{}'::text[]);
  v_limits jsonb := '{}'::jsonb;
  v_key text;
  v_value jsonb;
begin
  perform public.require_platform_admin();

  if not v_features <@ array['capture', 'import', 'nfce', 'assistant',
      'support_ask', 'support_answer', 'support_suggest', 'support_analyze']::text[] then
    raise exception 'Recurso de IA desconhecido na lista.';
  end if;
  if p_daily_budget_usd is not null and (p_daily_budget_usd <= 0 or p_daily_budget_usd > 10000) then
    raise exception 'O teto do dia precisa ficar entre US$ 0,01 e US$ 10.000.';
  end if;
  if p_monthly_budget_usd is not null and (p_monthly_budget_usd <= 0 or p_monthly_budget_usd > 100000) then
    raise exception 'O teto do mês precisa ficar entre US$ 0,01 e US$ 100.000.';
  end if;

  if p_support_limits is not null and jsonb_typeof(p_support_limits) <> 'object' then
    raise exception 'Limites do suporte inválidos.';
  end if;
  for v_key, v_value in select key, value from jsonb_each(coalesce(p_support_limits, '{}'::jsonb)) loop
    if v_key not in ('ask', 'answer', 'suggest', 'analyze') then
      raise exception 'Ação do suporte desconhecida: %', v_key;
    end if;
    continue when v_value is null or v_value = 'null'::jsonb;
    if jsonb_typeof(v_value) <> 'number' or (v_value)::numeric <> trunc((v_value)::numeric)
       or (v_value)::numeric < 0 or (v_value)::numeric > 1000 then
      raise exception 'O limite de % precisa ser um número inteiro de 0 a 1000.', v_key;
    end if;
    v_limits := v_limits || jsonb_build_object(v_key, (v_value)::int);
  end loop;

  update public.ai_settings
  set ai_enabled = coalesce(p_ai_enabled, true),
      disabled_features = (select coalesce(array_agg(distinct f order by f), '{}') from unnest(v_features) f),
      own_key_when_off = coalesce(p_own_key_when_off, true),
      daily_budget_usd = p_daily_budget_usd,
      monthly_budget_usd = p_monthly_budget_usd,
      support_limits = v_limits,
      updated_at = now(),
      updated_by = auth.uid()
  where id;

  insert into public.admin_audit_log (actor_id, action, details)
  values (auth.uid(), 'update_ai_controls', jsonb_build_object(
    'ai_enabled', coalesce(p_ai_enabled, true),
    'disabled_features', to_jsonb(v_features),
    'own_key_when_off', coalesce(p_own_key_when_off, true),
    'daily_budget_usd', p_daily_budget_usd,
    'monthly_budget_usd', p_monthly_budget_usd,
    'support_limits', v_limits));
end;
$$;

revoke execute on function public.admin_get_ai_controls() from public, anon;
revoke execute on function public.admin_set_ai_controls(boolean, text[], boolean, numeric, numeric, jsonb) from public, anon;
grant execute on function public.admin_get_ai_controls() to authenticated;
grant execute on function public.admin_set_ai_controls(boolean, text[], boolean, numeric, numeric, jsonb) to authenticated;

-- 7. Cache das respostas da Central de ajuda (support-ai, ação ask)
-- A mesma pergunta (normalizada) com a mesma versão da base devolve a resposta
-- guardada, sem chamar o Gemini. Guarda só o hash da pergunta, nunca o texto,
-- e só respostas seguras (confident). Vale 7 dias; a própria função apaga os
-- vencidos ao gravar um novo. Só a chave de serviço lê e grava.
create table if not exists public.support_ai_answer_cache (
  key text primary key,
  answer jsonb not null,
  hits integer not null default 0,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null
);
create index if not exists idx_support_ai_answer_cache_expires on public.support_ai_answer_cache (expires_at);
alter table public.support_ai_answer_cache enable row level security;
revoke all on public.support_ai_answer_cache from anon, authenticated;

comment on table public.support_ai_answer_cache is 'Respostas da Central por hash da pergunta + versão da base (7 dias). Sem o texto da pergunta.';

-- Resposta vinda do cache não chama a IA: registrada com model = 'cache' e custo 0
comment on column public.support_ai_usage.model is 'Modelo do Gemini usado (o substituto rápido, se houve troca); ''cache'' = resposta guardada, sem chamar a IA.';
