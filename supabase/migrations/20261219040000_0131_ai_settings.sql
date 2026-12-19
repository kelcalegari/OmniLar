-- 0131: modelo da IA escolhido no painel /admin.
--
-- Até aqui o modelo do Gemini estava fixo no código (e nos segredos AI_MODEL_*).
-- Quando o Google desativou o gemini-1.5-flash, a IA do suporte parou. Agora:
--   - ai_settings guarda o modelo padrão e, se quiser, um modelo por uso
--     (support, assistant, capture, import, nfce). Vale para os pedidos que
--     usam a chave do app; quem tem chave própria segue com a escolha dele.
--   - models_cache guarda a última lista de modelos lida do Google
--     (models.list), para o painel não consultar o Google toda vez.
--   - last_fallback registra quando o modelo escolhido saiu do ar e as Edge
--     Functions trocaram sozinhas por outro, para o painel avisar.
-- Só administradores leem e mudam (admin_get_ai_settings e
-- admin_set_ai_settings); as Edge Functions leem com a chave de serviço.

create table if not exists public.ai_settings (
  id boolean primary key default true check (id),
  default_model text,
  feature_models jsonb not null default '{}'::jsonb,
  models_cache jsonb,
  models_fetched_at timestamptz,
  last_fallback jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null,
  constraint ai_settings_feature_models_object check (jsonb_typeof(feature_models) = 'object')
);
alter table public.ai_settings enable row level security;
revoke all on public.ai_settings from anon, authenticated;
insert into public.ai_settings (id) values (true) on conflict (id) do nothing;

create or replace function public.admin_get_ai_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.ai_settings%rowtype;
begin
  perform public.require_platform_admin();
  select * into v_row from public.ai_settings where id;
  return jsonb_build_object(
    'default_model', v_row.default_model,
    'feature_models', coalesce(v_row.feature_models, '{}'::jsonb),
    'models_cache', v_row.models_cache,
    'models_fetched_at', v_row.models_fetched_at,
    'last_fallback', v_row.last_fallback,
    'updated_at', v_row.updated_at,
    'updated_by_name', (select full_name from public.profiles where id = v_row.updated_by)
  );
end;
$$;

-- Modelo vazio ou nulo = volta ao padrão (do admin, para um uso; do código, para o padrão).
create or replace function public.admin_set_ai_settings(
  p_default_model text,
  p_feature_models jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_default text := nullif(btrim(coalesce(p_default_model, '')), '');
  v_features jsonb := '{}'::jsonb;
  v_key text;
  v_value text;
begin
  perform public.require_platform_admin();

  if v_default is not null and v_default !~ '^[a-z0-9][a-z0-9.\-]{1,79}$' then
    raise exception 'Modelo inválido: %', v_default;
  end if;

  if p_feature_models is not null and jsonb_typeof(p_feature_models) <> 'object' then
    raise exception 'Lista de modelos por uso inválida.';
  end if;
  for v_key, v_value in select key, btrim(value) from jsonb_each_text(coalesce(p_feature_models, '{}'::jsonb)) loop
    if v_key not in ('support', 'assistant', 'capture', 'import', 'nfce') then
      raise exception 'Uso de IA desconhecido: %', v_key;
    end if;
    continue when v_value is null or v_value = '';
    if v_value !~ '^[a-z0-9][a-z0-9.\-]{1,79}$' then
      raise exception 'Modelo inválido: %', v_value;
    end if;
    v_features := v_features || jsonb_build_object(v_key, v_value);
  end loop;

  update public.ai_settings
  set default_model = v_default,
      feature_models = v_features,
      -- Escolha nova: o aviso de troca automática deixa de valer
      last_fallback = null,
      updated_at = now(),
      updated_by = auth.uid()
  where id;

  insert into public.admin_audit_log (actor_id, action, details)
  values (auth.uid(), 'update_ai_settings', jsonb_build_object(
    'default_model', v_default,
    'feature_models', v_features));
end;
$$;

revoke execute on function public.admin_get_ai_settings() from public, anon;
revoke execute on function public.admin_set_ai_settings(text, jsonb) from public, anon;
grant execute on function public.admin_get_ai_settings() to authenticated;
grant execute on function public.admin_set_ai_settings(text, jsonb) to authenticated;
