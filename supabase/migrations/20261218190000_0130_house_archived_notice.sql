-- ==============================================================================
-- 0130: Avisar os moradores quando a casa é arquivada
-- Descrição:
--   Até aqui, quando quem criou a casa a arquivava (0112/0114), os outros
--   moradores simplesmente deixavam de ver a casa, sem aviso nenhum.
--   1) archive_house avisa os demais moradores (sino + push), com aviso
--      essencial: chega mesmo com o grupo "Casa" desligado no sino.
--      unarchive_house avisa que a casa voltou.
--   2) enqueue_notification deixa de gerar avisos de casa arquivada (lembretes
--      de conta, fatura, fechamento, resumo semanal...), para ninguém receber
--      lembrete de uma casa que não aparece mais no app. A exceção é o próprio
--      aviso de arquivamento.
--   A regra de 0114 continua: só quem criou a casa arquiva ou desarquiva, e o
--   arquivamento vale para todos os moradores. Ninguém perde dados: o
--   histórico fica guardado e volta inteiro se a casa for desarquivada.
-- ==============================================================================

-- 1. Sem avisos de casa arquivada, exceto o do próprio arquivamento
create or replace function public.enqueue_notification(
  p_house_id uuid,
  p_user_ids uuid[],
  p_type text,
  p_category text,
  p_title text,
  p_body text,
  p_deeplink text default null,
  p_entity_type text default null,
  p_entity_id uuid default null,
  p_dedupe_key text default null,
  p_is_essential boolean default false,
  p_payload jsonb default '{}'::jsonb,
  p_group_key text default null,
  p_group_title text default null,
  p_group_body text default null,
  p_amount_cents bigint default null,
  p_group_deeplink text default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_user uuid;
  v_existing public.notifications%rowtype;
  v_count integer;
  v_total bigint;
  v_done integer := 0;
  v_rows integer;
begin
  if p_house_id is not null
     and p_type <> 'house_archived'
     and exists (select 1 from public.houses where id = p_house_id and archived_at is not null) then
    return 0;
  end if;

  for v_user in
    select distinct u
    from unnest(coalesce(p_user_ids, '{}'::uuid[])) as u
    where u is not null
      and u is distinct from v_actor
      and exists (
        select 1 from public.house_members m
        where m.house_id = p_house_id and m.user_id = u and m.left_at is null
      )
      and (
        p_is_essential
        or not exists (
          select 1 from public.notification_preferences np
          where np.user_id = u and np.house_id = p_house_id
            and np.category = p_category and not np.in_app
        )
      )
  loop
    if p_group_key is not null then
      select * into v_existing
      from public.notifications
      where user_id = v_user
        and group_key = p_group_key
        and read_at is null
        and created_at > now() - interval '10 minutes'
      order by created_at desc
      limit 1
      for update;

      if found then
        v_count := coalesce((v_existing.payload->>'count')::int, 1) + 1;
        v_total := coalesce((v_existing.payload->>'total_cents')::bigint, 0) + coalesce(p_amount_cents, 0);
        update public.notifications
        set title = replace(replace(coalesce(p_group_title, p_title), '{n}', v_count::text),
                            '{total}', public.notification_brl(v_total)),
            body = replace(replace(coalesce(p_group_body, p_body), '{n}', v_count::text),
                           '{total}', public.notification_brl(v_total)),
            payload = v_existing.payload
              || jsonb_build_object('count', v_count, 'total_cents', v_total),
            deeplink = coalesce(p_group_deeplink, deeplink),
            entity_id = null,
            created_at = now(),
            -- O push sai de novo com o texto do grupo (substitui o anterior no aparelho)
            push_status = case when exists (select 1 from public.device_tokens t where t.user_id = v_user)
                               then 'pending' else push_status end
        where id = v_existing.id;
        v_done := v_done + 1;
        continue;
      end if;
    end if;

    insert into public.notifications (
      house_id, user_id, type, category, title, body, payload, deeplink,
      entity_type, entity_id, actor_id, is_essential, dedupe_key, group_key,
      push_status
    ) values (
      p_house_id, v_user, p_type, p_category, p_title, p_body,
      coalesce(p_payload, '{}'::jsonb)
        || case when p_group_key is not null
             then jsonb_build_object('count', 1, 'total_cents', coalesce(p_amount_cents, 0))
             else '{}'::jsonb end,
      p_deeplink, p_entity_type, p_entity_id, v_actor, p_is_essential,
      p_dedupe_key, p_group_key,
      case when exists (select 1 from public.device_tokens t where t.user_id = v_user)
           then 'pending' else 'skipped' end
    )
    on conflict (user_id, dedupe_key) where dedupe_key is not null do nothing;
    get diagnostics v_rows = row_count;
    v_done := v_done + v_rows;
  end loop;

  return v_done;
end;
$$;

revoke execute on function public.enqueue_notification(
  uuid, uuid[], text, text, text, text, text, text, uuid, text, boolean, jsonb, text, text, text, bigint, text
) from public, anon, authenticated;

-- 2. Arquivar: mesma regra da 0114, agora avisando os demais moradores
create or replace function public.archive_house(p_house_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_created_by uuid;
  v_name text;
  v_active_count integer;
  v_archived_at timestamptz := now();
begin
  if auth.uid() is null then
    raise exception 'Usuário não autenticado.';
  end if;

  select created_by, name into v_created_by, v_name
  from public.houses
  where id = p_house_id;

  if not found then
    raise exception 'Casa não encontrada.';
  end if;

  if v_created_by is distinct from auth.uid() or not public.is_house_member(p_house_id) then
    raise exception 'Apenas quem criou a casa pode arquivá-la.';
  end if;

  -- Conferir se o usuário possui pelo menos outra casa ativa
  select count(*) into v_active_count
  from public.house_members m
  join public.houses h on h.id = m.house_id
  where m.user_id = auth.uid()
    and m.left_at is null
    and h.archived_at is null
    and h.id <> p_house_id;

  if v_active_count < 1 then
    raise exception 'Você precisa ter pelo menos uma casa ativa no Omni Lar.';
  end if;

  update public.houses
  set archived_at = v_archived_at
  where id = p_house_id;

  -- Quem arquivou fica de fora (enqueue_notification pula quem agiu)
  perform public.enqueue_notification(
    p_house_id, public.notification_house_member_ids(p_house_id),
    'house_archived', 'casa',
    'Casa arquivada',
    public.notification_first_name(auth.uid()) || ' arquivou a casa "' || v_name
      || '". O histórico fica guardado, mas ela sai da sua lista e não recebe mais lançamentos.',
    '/casa-arquivada?id=' || p_house_id, 'house', p_house_id,
    'house_archived:' || p_house_id || ':' || extract(epoch from v_archived_at)::bigint,
    true,
    jsonb_build_object('house_name', v_name, 'archived_at', v_archived_at)
  );
end;
$$;

-- 3. Desarquivar: avisa que a casa voltou
create or replace function public.unarchive_house(p_house_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_created_by uuid;
  v_name text;
  v_plan text;
  v_limit integer;
  v_owned integer;
begin
  if auth.uid() is null then
    raise exception 'Usuário não autenticado.';
  end if;

  select created_by, name into v_created_by, v_name
  from public.houses
  where id = p_house_id;

  if not found then
    raise exception 'Casa não encontrada.';
  end if;

  if v_created_by is distinct from auth.uid() or not public.is_house_member(p_house_id) then
    raise exception 'Apenas quem criou a casa pode desarquivá-la.';
  end if;

  v_plan := public.account_plan(auth.uid());
  v_limit := public.plan_limit(v_plan, 'houses_owned');
  if v_limit is not null then
    select count(*) into v_owned
    from public.house_members m join public.houses h on h.id = m.house_id
    where m.user_id = auth.uid() and m.role = 'owner' and m.left_at is null and h.archived_at is null;
    if v_owned >= v_limit then
      raise exception 'No plano % você pode ter até % casa(s) ativa(s) como dono.', public.plan_label(v_plan), v_limit;
    end if;
  end if;

  update public.houses
  set archived_at = null
  where id = p_house_id;

  perform public.enqueue_notification(
    p_house_id, public.notification_house_member_ids(p_house_id),
    'house_unarchived', 'casa',
    'Casa de volta',
    public.notification_first_name(auth.uid()) || ' desarquivou a casa "' || v_name
      || '". Ela voltou para a sua lista de casas.',
    '/casa', 'house', p_house_id,
    'house_unarchived:' || p_house_id || ':' || extract(epoch from now())::bigint,
    true,
    jsonb_build_object('house_name', v_name)
  );
end;
$$;

revoke execute on function public.archive_house(uuid) from public, anon;
revoke execute on function public.unarchive_house(uuid) from public, anon;
grant execute on function public.archive_house(uuid) to authenticated, service_role;
grant execute on function public.unarchive_house(uuid) to authenticated, service_role;

notify pgrst, 'reload schema';
