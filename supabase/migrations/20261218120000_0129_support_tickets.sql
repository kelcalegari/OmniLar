-- ==============================================================================
-- 0129: Ajuda e feedback (chamados de suporte)
-- Descrição:
--   Canal para o usuário falar com a administração do Omni Lar: relatar bug,
--   sugerir melhoria, pedir funcionalidade ou tirar dúvida, numa conversa.
--   - support_tickets: o chamado (tipo, título, situação, aparelho e build).
--   - support_messages: a conversa. Autor 'user' (quem abriu), 'staff'
--     (administração) ou 'ai' (resposta automática, só a função support-ai
--     grava, com a chave de serviço).
--   - support_ticket_logs: registros técnicos dos últimos minutos do app,
--     anexados com a permissão de quem abriu, já limpos no aparelho (sem
--     tokens, e-mails, CPF, cartões e valores). Apagados 90 dias depois do
--     chamado fechado.
--   - Prints de tela: imagem anexada a uma mensagem (support_messages.
--     attachment_path), no bucket privado 'support-attachments', caminho
--     {ticket_id}/{arquivo}. Só quem abriu e a administração leem. Saem junto
--     com os registros, 90 dias depois do chamado fechado (função
--     support-purge, chamada pelo agendador).
--   - support_ai_usage: contagem de uso da IA do suporte (limite diário).
--   O app só lê pelas regras de acesso; toda gravação passa pelas funções
--   abaixo. Quem abriu vê os próprios chamados; a administração vê todos.
--   Resposta da administração gera aviso (sino e push) para quem abriu;
--   mensagem de quem abriu gera aviso para a administração.
-- ==============================================================================

-- 1. Chamados
create table if not exists public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  house_id uuid references public.houses(id) on delete set null,
  kind text not null check (kind in ('bug', 'melhoria', 'funcionalidade', 'duvida')),
  title text not null check (char_length(btrim(title)) between 3 and 120),
  status text not null default 'open' check (status in ('open', 'answered', 'closed')),
  app_build text check (app_build is null or char_length(app_build) <= 80),
  platform text check (platform is null or char_length(platform) <= 40),
  device text check (device is null or char_length(device) <= 200),
  has_logs boolean not null default false,
  last_message_at timestamptz not null default now(),
  last_message_preview text,
  last_message_kind text check (last_message_kind in ('user', 'staff', 'ai')),
  user_last_read_at timestamptz not null default now(),
  staff_last_read_at timestamptz,
  closed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_support_tickets_user on public.support_tickets (user_id, last_message_at desc);
create index if not exists idx_support_tickets_status on public.support_tickets (status, last_message_at desc);

-- 2. Mensagens
create table if not exists public.support_messages (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.support_tickets(id) on delete cascade,
  author_id uuid references auth.users(id) on delete set null,
  author_kind text not null check (author_kind in ('user', 'staff', 'ai')),
  body text not null default '' check (char_length(body) <= 8000),
  attachment_path text,
  attachment_type text check (attachment_type is null or attachment_type in ('image/jpeg', 'image/png', 'image/webp')),
  attachment_removed_at timestamptz,
  created_at timestamptz not null default now(),
  -- Texto ou imagem (ou os dois)
  constraint support_messages_content check (
    char_length(btrim(body)) > 0 or attachment_path is not null or attachment_removed_at is not null
  )
);

create index if not exists idx_support_messages_ticket on public.support_messages (ticket_id, created_at);

-- 3. Registros técnicos anexados
create table if not exists public.support_ticket_logs (
  ticket_id uuid primary key references public.support_tickets(id) on delete cascade,
  entries jsonb not null check (jsonb_typeof(entries) = 'array'),
  entry_count integer not null default 0,
  window_start timestamptz,
  window_end timestamptz,
  created_at timestamptz not null default now()
);

-- 4. Uso da IA do suporte (só a função support-ai grava e lê)
create table if not exists public.support_ai_usage (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  action text not null check (action in ('suggest', 'answer', 'analyze')),
  ticket_id uuid references public.support_tickets(id) on delete set null,
  status text not null default 'success' check (status in ('success', 'error')),
  created_at timestamptz not null default now()
);

create index if not exists idx_support_ai_usage_user on public.support_ai_usage (user_id, created_at desc);

-- 5. Regras de acesso: leitura por RLS, gravação só pelas funções
alter table public.support_tickets enable row level security;
alter table public.support_messages enable row level security;
alter table public.support_ticket_logs enable row level security;
alter table public.support_ai_usage enable row level security;

revoke all on public.support_tickets from anon;
revoke all on public.support_messages from anon;
revoke all on public.support_ticket_logs from anon;
revoke all on public.support_ai_usage from anon, authenticated;
revoke insert, update, delete on public.support_tickets from authenticated;
revoke insert, update, delete on public.support_messages from authenticated;
revoke insert, update, delete on public.support_ticket_logs from authenticated;
grant select on public.support_tickets, public.support_messages, public.support_ticket_logs to authenticated;

drop policy if exists "support_tickets_read" on public.support_tickets;
create policy "support_tickets_read" on public.support_tickets for select
  using (user_id = auth.uid() or public.is_platform_admin());

drop policy if exists "support_messages_read" on public.support_messages;
create policy "support_messages_read" on public.support_messages for select
  using (exists (
    select 1 from public.support_tickets t
    where t.id = ticket_id and (t.user_id = auth.uid() or public.is_platform_admin())
  ));

drop policy if exists "support_ticket_logs_read" on public.support_ticket_logs;
create policy "support_ticket_logs_read" on public.support_ticket_logs for select
  using (exists (
    select 1 from public.support_tickets t
    where t.id = ticket_id and (t.user_id = auth.uid() or public.is_platform_admin())
  ));

-- 6. Auxiliares
create or replace function public.support_preview(p_body text, p_has_image boolean default false)
returns text
language sql
immutable
set search_path = public
as $$
  select coalesce(
    nullif(left(btrim(regexp_replace(coalesce(p_body, ''), '\s+', ' ', 'g')), 140), ''),
    case when p_has_image then '[imagem]' else '' end
  );
$$;

-- Registros: lista de até 1000 itens e no máximo ~600 KB
create or replace function public.support_save_logs(p_ticket_id uuid, p_logs jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  if p_logs is null or jsonb_typeof(p_logs) <> 'array' then
    raise exception 'Registros em formato inválido.';
  end if;
  v_count := jsonb_array_length(p_logs);
  if v_count = 0 then
    return;
  end if;
  if v_count > 1000 or octet_length(p_logs::text) > 600000 then
    raise exception 'Registros grandes demais para anexar.';
  end if;

  insert into public.support_ticket_logs (ticket_id, entries, entry_count, window_start, window_end)
  values (
    p_ticket_id, p_logs, v_count,
    (select min((e->>'t')::timestamptz) from jsonb_array_elements(p_logs) e where e ? 't'),
    (select max((e->>'t')::timestamptz) from jsonb_array_elements(p_logs) e where e ? 't')
  )
  on conflict (ticket_id) do update
    set entries = excluded.entries,
        entry_count = excluded.entry_count,
        window_start = excluded.window_start,
        window_end = excluded.window_end,
        created_at = now();

  update public.support_tickets set has_logs = true, updated_at = now() where id = p_ticket_id;
end;
$$;
revoke execute on function public.support_save_logs(uuid, jsonb) from public, anon, authenticated;

-- 7. Abrir chamado (com a primeira mensagem e, se houver, os registros)
create or replace function public.support_create_ticket(
  p_kind text,
  p_title text,
  p_body text,
  p_house_id uuid default null,
  p_app_build text default null,
  p_platform text default null,
  p_device text default null,
  p_logs jsonb default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_ticket uuid;
  v_house uuid;
begin
  if v_user is null then
    raise exception 'Faça login para falar com o suporte.';
  end if;
  if p_kind not in ('bug', 'melhoria', 'funcionalidade', 'duvida') then
    raise exception 'Tipo de chamado inválido.';
  end if;
  if char_length(btrim(coalesce(p_body, ''))) = 0 then
    raise exception 'Escreva a mensagem do chamado.';
  end if;
  if (select count(*) from public.support_tickets
      where user_id = v_user and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Você já abriu 10 chamados hoje. Continue a conversa num deles ou tente amanhã.';
  end if;

  -- A casa só vai junto se a pessoa mora nela
  select m.house_id into v_house
  from public.house_members m
  where m.house_id = p_house_id and m.user_id = v_user and m.left_at is null;

  insert into public.support_tickets (user_id, house_id, kind, title, app_build, platform, device)
  values (v_user, v_house, p_kind, btrim(p_title), left(p_app_build, 80), left(p_platform, 40), left(p_device, 200))
  returning id into v_ticket;

  if p_logs is not null then
    perform public.support_save_logs(v_ticket, p_logs);
  end if;

  insert into public.support_messages (ticket_id, author_id, author_kind, body)
  values (v_ticket, v_user, 'user', btrim(p_body));

  return v_ticket;
end;
$$;
revoke execute on function public.support_create_ticket(text, text, text, uuid, text, text, text, jsonb) from public, anon;
grant execute on function public.support_create_ticket(text, text, text, uuid, text, text, text, jsonb) to authenticated;

-- 8. Mandar mensagem: quem abriu fala como 'user'; a administração, como 'staff'
create or replace function public.support_send_message(
  p_ticket_id uuid,
  p_body text,
  p_attachment_path text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_ticket public.support_tickets%rowtype;
  v_kind text;
  v_id uuid;
  v_type text;
begin
  if v_user is null then
    raise exception 'Faça login para falar com o suporte.';
  end if;
  if char_length(btrim(coalesce(p_body, ''))) = 0 and p_attachment_path is null then
    raise exception 'Escreva a mensagem.';
  end if;

  select * into v_ticket from public.support_tickets where id = p_ticket_id for update;
  if not found then
    raise exception 'Chamado não encontrado.';
  end if;

  if v_ticket.user_id = v_user then
    v_kind := 'user';
  elsif public.is_platform_admin() then
    v_kind := 'staff';
  else
    raise exception 'Chamado não encontrado.';
  end if;

  if (select count(*) from public.support_messages
      where author_id = v_user and created_at > now() - interval '1 hour') >= 60 then
    raise exception 'Muitas mensagens em pouco tempo. Aguarde um pouco.';
  end if;

  -- A imagem precisa estar na pasta do chamado e já ter subido
  if p_attachment_path is not null then
    if split_part(p_attachment_path, '/', 1) <> p_ticket_id::text then
      raise exception 'Imagem fora do chamado.';
    end if;
    select o.metadata->>'mimetype' into v_type
    from storage.objects o
    where o.bucket_id = 'support-attachments' and o.name = p_attachment_path;
    if not found then
      raise exception 'A imagem não terminou de subir. Tente de novo.';
    end if;
    if exists (select 1 from public.support_messages where attachment_path = p_attachment_path) then
      raise exception 'Esta imagem já foi enviada.';
    end if;
  end if;

  insert into public.support_messages (ticket_id, author_id, author_kind, body, attachment_path, attachment_type)
  values (
    p_ticket_id, v_user, v_kind, btrim(coalesce(p_body, '')), p_attachment_path,
    case when p_attachment_path is null then null
         when v_type in ('image/jpeg', 'image/png', 'image/webp') then v_type
         else 'image/jpeg' end
  )
  returning id into v_id;

  return v_id;
end;
$$;
revoke execute on function public.support_send_message(uuid, text, text) from public, anon;
grant execute on function public.support_send_message(uuid, text, text) to authenticated;

-- 9. Fechar ou reabrir (quem abriu) e mudar a situação (administração)
create or replace function public.support_set_status(p_ticket_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_owner uuid;
begin
  if p_status not in ('open', 'answered', 'closed') then
    raise exception 'Situação inválida.';
  end if;
  select user_id into v_owner from public.support_tickets where id = p_ticket_id;
  if v_owner is null or (v_owner <> v_user and not public.is_platform_admin()) then
    raise exception 'Chamado não encontrado.';
  end if;
  if v_owner = v_user and not public.is_platform_admin() and p_status = 'answered' then
    raise exception 'Só a administração marca o chamado como respondido.';
  end if;

  update public.support_tickets
  set status = p_status,
      closed_at = case when p_status = 'closed' then coalesce(closed_at, now()) else null end,
      updated_at = now()
  where id = p_ticket_id;
end;
$$;
revoke execute on function public.support_set_status(uuid, text) from public, anon;
grant execute on function public.support_set_status(uuid, text) to authenticated;

-- 10. Marcar como lido (cada lado tem a sua marca)
create or replace function public.support_mark_read(p_ticket_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
begin
  update public.support_tickets set user_last_read_at = now()
  where id = p_ticket_id and user_id = v_user;
  if not found and public.is_platform_admin() then
    update public.support_tickets set staff_last_read_at = now() where id = p_ticket_id;
  end if;
end;
$$;
revoke execute on function public.support_mark_read(uuid) from public, anon;
grant execute on function public.support_mark_read(uuid) to authenticated;

-- 11. Anexar (ou trocar) os registros depois de aberto: só quem abriu
create or replace function public.support_attach_logs(p_ticket_id uuid, p_logs jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.support_tickets where id = p_ticket_id and user_id = auth.uid()) then
    raise exception 'Chamado não encontrado.';
  end if;
  perform public.support_save_logs(p_ticket_id, p_logs);
end;
$$;
revoke execute on function public.support_attach_logs(uuid, jsonb) from public, anon;
grant execute on function public.support_attach_logs(uuid, jsonb) to authenticated;

-- 12. Lista da administração, com nome e e-mail de quem abriu
create or replace function public.admin_support_tickets(p_status text default null, p_kind text default null)
returns table (
  id uuid,
  user_id uuid,
  user_name text,
  user_email text,
  kind text,
  title text,
  status text,
  has_logs boolean,
  app_build text,
  platform text,
  device text,
  last_message_at timestamptz,
  last_message_preview text,
  last_message_kind text,
  staff_unread boolean,
  created_at timestamptz,
  closed_at timestamptz
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.require_platform_admin();
  return query
  select t.id, t.user_id,
         (select p.full_name from public.profiles p where p.id = t.user_id),
         (select u.email::text from auth.users u where u.id = t.user_id),
         t.kind, t.title, t.status, t.has_logs, t.app_build, t.platform, t.device,
         t.last_message_at, t.last_message_preview, t.last_message_kind,
         (t.last_message_kind = 'user' and (t.staff_last_read_at is null or t.staff_last_read_at < t.last_message_at)),
         t.created_at, t.closed_at
  from public.support_tickets t
  where (p_status is null or t.status = p_status)
    and (p_kind is null or t.kind = p_kind)
  order by (t.status = 'closed'), t.last_message_at desc
  limit 500;
end;
$$;
revoke execute on function public.admin_support_tickets(text, text) from public, anon;
grant execute on function public.admin_support_tickets(text, text) to authenticated;

-- 13. Cada mensagem atualiza o chamado e avisa o outro lado
create or replace function public.support_on_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket public.support_tickets%rowtype;
  v_admin uuid;
  v_first boolean;
begin
  select * into v_ticket from public.support_tickets where id = new.ticket_id;
  v_first := not exists (
    select 1 from public.support_messages m where m.ticket_id = new.ticket_id and m.id <> new.id
  );

  update public.support_tickets
  set last_message_at = new.created_at,
      last_message_preview = public.support_preview(new.body, new.attachment_path is not null),
      last_message_kind = new.author_kind,
      -- Resposta da administração deixa "respondido"; mensagem de quem abriu reabre
      status = case
        when new.author_kind = 'staff' then 'answered'
        when new.author_kind = 'user' then 'open'
        else status end,
      closed_at = case when new.author_kind = 'user' then null else closed_at end,
      user_last_read_at = case when new.author_kind = 'user' then new.created_at else user_last_read_at end,
      staff_last_read_at = case when new.author_kind = 'staff' then new.created_at else staff_last_read_at end,
      updated_at = now()
  where id = new.ticket_id;

  if new.author_kind = 'staff' then
    perform public.notify_account(
      v_ticket.user_id, 'support_reply', 'Resposta do suporte',
      public.support_preview(new.body, new.attachment_path is not null), '/suporte/' || new.ticket_id, 'support_msg:' || new.id
    );
  elsif new.author_kind = 'user' then
    for v_admin in select a.user_id from public.platform_admins a where a.user_id <> v_ticket.user_id loop
      perform public.notify_account(
        v_admin,
        case when v_first then 'support_new' else 'support_user_reply' end,
        case when v_first then 'Novo chamado: ' || left(v_ticket.title, 60)
             else 'Mensagem no chamado: ' || left(v_ticket.title, 60) end,
        public.support_preview(new.body, new.attachment_path is not null), '/admin/suporte/' || new.ticket_id, 'support_msg:' || new.id
      );
    end loop;
  end if;

  return new;
end;
$$;
revoke execute on function public.support_on_message() from public, anon, authenticated;

drop trigger if exists trg_support_on_message on public.support_messages;
create trigger trg_support_on_message
  after insert on public.support_messages
  for each row execute function public.support_on_message();

-- 14. Prints de tela: bucket privado e regras de acesso
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('support-attachments', 'support-attachments', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set
  public = false,
  file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

-- Pasta = id do chamado; vale para quem abriu e para a administração
create or replace function public.support_can_access_folder(p_name text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ticket uuid;
begin
  begin
    v_ticket := split_part(p_name, '/', 1)::uuid;
  exception when others then
    return false;
  end;
  return exists (
    select 1 from public.support_tickets t
    where t.id = v_ticket and (t.user_id = auth.uid() or public.is_platform_admin())
  );
end;
$$;
revoke execute on function public.support_can_access_folder(text) from public, anon;
grant execute on function public.support_can_access_folder(text) to authenticated;

drop policy if exists "Support attachments read" on storage.objects;
create policy "Support attachments read" on storage.objects
  for select
  to authenticated
  using (bucket_id = 'support-attachments' and public.support_can_access_folder(name));

drop policy if exists "Support attachments upload" on storage.objects;
create policy "Support attachments upload" on storage.objects
  for insert
  to authenticated
  with check (bucket_id = 'support-attachments' and public.support_can_access_folder(name));

-- Arquivos a apagar: prints de chamados fechados há mais de 90 dias e
-- arquivos cujo chamado não existe mais (conta excluída). A função
-- support-purge apaga pelo Storage (o banco não apaga arquivo direto).
create or replace function public.support_claim_expired_attachments(p_limit integer default 500)
returns setof text
language plpgsql
security definer
set search_path = public
as $$
begin
  return query
  with expired as (
    select m.id, m.attachment_path
    from public.support_messages m
    join public.support_tickets t on t.id = m.ticket_id
    where m.attachment_path is not null
      and t.status = 'closed'
      and t.closed_at < now() - interval '90 days'
    limit greatest(coalesce(p_limit, 500), 1)
  ), marked as (
    update public.support_messages m
    set attachment_path = null, attachment_removed_at = now()
    from expired e
    where m.id = e.id
    returning e.attachment_path
  )
  select attachment_path from marked
  union all
  (
    select o.name
    from storage.objects o
    where o.bucket_id = 'support-attachments'
      and not exists (
        select 1 from public.support_tickets t where t.id::text = split_part(o.name, '/', 1)
      )
    limit greatest(coalesce(p_limit, 500), 1)
  );
end;
$$;
revoke execute on function public.support_claim_expired_attachments(integer) from public, anon, authenticated;
grant execute on function public.support_claim_expired_attachments(integer) to service_role;

-- Chama a função support-purge (sem corpo: ela mesma busca o que apagar)
create or replace function public.dispatch_support_purge()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform net.http_post(
    url := 'https://rygxmpwzofgieodvhpcy.supabase.co/functions/v1/support-purge',
    body := '{}'::jsonb,
    headers := jsonb_build_object('Content-Type', 'application/json'),
    timeout_milliseconds := 30000
  );
end;
$$;
revoke execute on function public.dispatch_support_purge() from public, anon, authenticated;

-- 15. Retenção: registros técnicos saem 90 dias depois do chamado fechado
create or replace function public.support_purge_old_logs()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  with gone as (
    delete from public.support_ticket_logs l
    using public.support_tickets t
    where t.id = l.ticket_id
      and t.status = 'closed'
      and t.closed_at < now() - interval '90 days'
    returning l.ticket_id
  )
  update public.support_tickets t set has_logs = false
  from gone where t.id = gone.ticket_id;
  get diagnostics v_count = row_count;

  delete from public.support_ai_usage where created_at < now() - interval '30 days';
  return v_count;
end;
$$;
revoke execute on function public.support_purge_old_logs() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule(jobid) from cron.job where jobname = 'omnilar-support-purge-daily';
    perform cron.schedule(
      'omnilar-support-purge-daily', '30 6 * * *',
      'select public.support_purge_old_logs(); select public.dispatch_support_purge();'
    );
  end if;
end;
$$;

-- 16. Tempo real: a conversa e a lista atualizam sozinhas
do $$
declare
  v_table text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach v_table in array array['support_tickets', 'support_messages'] loop
      if not exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = v_table
      ) then
        execute format('alter publication supabase_realtime add table public.%I', v_table);
      end if;
    end loop;
  end if;
end;
$$;

-- 17. "Baixar meus dados" passa a levar os chamados e as mensagens
do $$
begin
  if not exists (select 1 from pg_proc where proname = 'export_my_data_base' and pronamespace = 'public'::regnamespace) then
    alter function public.export_my_data() rename to export_my_data_base;
  end if;
end;
$$;
revoke execute on function public.export_my_data_base() from public, anon, authenticated;

create or replace function public.export_my_data()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
begin
  return public.export_my_data_base() || jsonb_build_object(
    'chamados_de_suporte', (
      select coalesce(jsonb_agg(to_jsonb(t) || jsonb_build_object(
               'mensagens', (select coalesce(jsonb_agg(jsonb_build_object(
                                 'autor', m.author_kind, 'texto', m.body, 'imagem', m.attachment_path, 'em', m.created_at)
                               order by m.created_at), '[]'::jsonb)
                             from public.support_messages m where m.ticket_id = t.id),
               'registros_tecnicos', (select l.entries from public.support_ticket_logs l where l.ticket_id = t.id))
             order by t.created_at), '[]'::jsonb)
      from public.support_tickets t where t.user_id = v_user)
  );
end;
$$;
revoke execute on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated, service_role;
