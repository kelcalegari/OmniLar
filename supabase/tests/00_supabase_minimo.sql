-- Imita o mínimo do Supabase (auth, storage, cron, net) para aplicar as migrations
-- num Postgres comum. Só para testes: nunca rodar no banco de verdade.
do $r$ begin create role anon nologin; exception when duplicate_object then null; end $r$;
do $r$ begin create role authenticated nologin; exception when duplicate_object then null; end $r$;
do $r$ begin create role service_role nologin bypassrls; exception when duplicate_object then null; end $r$;
create schema auth; create schema storage; create schema cron; create schema net; create schema extensions;
grant usage on schema public,auth,storage,extensions to anon,authenticated,service_role;
create table auth.users(id uuid primary key default gen_random_uuid(), email text, raw_user_meta_data jsonb default '{}', raw_app_meta_data jsonb default '{}', created_at timestamptz default now(), updated_at timestamptz default now(), last_sign_in_at timestamptz, email_confirmed_at timestamptz, phone text, encrypted_password text, banned_until timestamptz, deleted_at timestamptz);
create function auth.uid() returns uuid language sql stable as $$select nullif(nullif(current_setting('request.jwt.claims',true),'')::json->>'sub','')::uuid$$;
create function auth.role() returns text language sql stable as $$select nullif(current_setting('request.jwt.claims',true),'')::json->>'role'$$;
create function auth.jwt() returns jsonb language sql stable as $$select nullif(current_setting('request.jwt.claims',true),'')::jsonb$$;
create table storage.buckets(id text primary key,name text,public boolean default false,file_size_limit bigint,allowed_mime_types text[],created_at timestamptz default now(),updated_at timestamptz default now(),owner uuid);
create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text,owner uuid,owner_id text,created_at timestamptz default now(),updated_at timestamptz default now(),metadata jsonb);
alter table storage.objects enable row level security;
grant all on storage.objects,storage.buckets to anon,authenticated,service_role;
create function storage.foldername(name text) returns text[] language sql immutable as $$select (string_to_array(name,'/'))[1:array_length(string_to_array(name,'/'),1)-1]$$;
create table cron.job(jobid serial,jobname text,schedule text,command text);
create function cron.schedule(a text,b text,c text) returns bigint language sql as $$insert into cron.job(jobname,schedule,command) values(a,b,c) returning jobid$$;
create function cron.unschedule(a text) returns boolean language sql as $$delete from cron.job where jobname=a; select true$$;
create function cron.unschedule(a bigint) returns boolean language sql as $$delete from cron.job where jobid=a; select true$$;
create function net.http_post(url text, body jsonb default '{}', params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds int default 1000) returns bigint language sql as $$select 1::bigint$$;
create publication supabase_realtime;
alter default privileges in schema public grant all on tables to anon,authenticated,service_role;
alter default privileges in schema public grant all on functions to anon,authenticated,service_role;
alter default privileges in schema public grant all on sequences to anon,authenticated,service_role;
