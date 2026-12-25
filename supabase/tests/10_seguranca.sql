-- Tentativas de burlar as permissões, como usuários comuns. Cada teste roda numa
-- subtransação e é desfeito; qualquer resultado inesperado para o script.
\set ON_ERROR_STOP on
create schema tst;
grant usage on schema tst to authenticated;

create function tst.id(p text) returns uuid language sql immutable as $$
  select case p
    when 'ana' then 'aaaaaaaa-0000-0000-0000-000000000001' when 'bia' then 'bbbbbbbb-0000-0000-0000-000000000002'
    when 'caio' then 'cccccccc-0000-0000-0000-000000000003' when 'davi' then 'dddddddd-0000-0000-0000-000000000004'
    when 'caixinha' then '11111111-0000-0000-0000-000000000001'
    when 'emp_casa' then '22222222-0000-0000-0000-000000000001' when 'emp_ana_bia' then '22222222-0000-0000-0000-000000000002'
    when 'parc_casa' then '33333333-0000-0000-0000-000000000001' when 'parc_ana_bia' then '33333333-0000-0000-0000-000000000002'
    when 'evento' then '44444444-0000-0000-0000-000000000001' when 'pgto' then '55555555-0000-0000-0000-000000000001'
    when 'luz' then '66666666-0000-0000-0000-000000000001' end::uuid $$;
create table tst.casas(nome text primary key, id uuid);
grant select on tst.casas to authenticated;
create function tst.casa(p text) returns uuid language sql stable as $$ select id from tst.casas where nome = p $$;

-- Roda p_sql como p_quem (depois de p_preparo, como dono do banco) e desfaz tudo.
-- p_espera: 'nega' (erro ou nenhuma linha afetada) ou o texto que o resultado deve ter.
create function tst.t(p_nome text, p_quem text, p_sql text, p_espera text, p_preparo text default null, p_confere text default null)
returns void language plpgsql as $$
declare v_res text; v_n bigint; v_ok boolean;
begin
  begin
    if p_preparo is not null then execute p_preparo; end if;
    perform set_config('request.jwt.claims', json_build_object('sub', tst.id(p_quem), 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      execute p_sql into v_res;
      get diagnostics v_n = row_count;
      if v_n = 0 then v_res := 'nega'; end if;
      v_res := coalesce(v_res, 'ok');
    exception when others then
      v_res := 'nega: ' || sqlerrm;
    end;
    reset role;
    if p_confere is not null then execute p_confere into v_res; end if;
    raise exception using errcode = 'TST00', message = v_res;
  exception when sqlstate 'TST00' then
    v_res := sqlerrm;
  end;
  perform set_config('request.jwt.claims', '', true);
  v_ok := case when p_espera = 'nega' then v_res like 'nega%' else v_res = p_espera end;
  if not v_ok then raise exception 'FALHOU: % (esperado %, veio %)', p_nome, p_espera, v_res; end if;
  raise info 'ok: %  [%]', p_nome, left(v_res, 90);
end $$;

insert into auth.users(id, email, raw_user_meta_data) values
  (tst.id('ana'), 'a@x', '{"full_name":"Ana Dona"}'), (tst.id('bia'), 'b@x', '{"full_name":"Bia Moradora"}'),
  (tst.id('caio'), 'c@x', '{"full_name":"Caio De Fora"}'), (tst.id('davi'), 'd@x', '{"full_name":"Davi Admin"}');
update account_status set status = 'active';
update plan_limits set max_value = null where resource in ('members_per_house', 'houses_owned');

select set_config('request.jwt.claims', json_build_object('sub', tst.id('ana'))::text, false) \g /dev/null
insert into tst.casas select 'A', (create_house_with_owner('Casa A') ->> 'id')::uuid;
insert into tst.casas select 'A2', (create_house_with_owner('Casa A2') ->> 'id')::uuid;
select set_config('request.jwt.claims', json_build_object('sub', tst.id('caio'))::text, false) \g /dev/null
insert into tst.casas select 'C', (create_house_with_owner('Casa C') ->> 'id')::uuid;
select set_config('request.jwt.claims', '', false) \g /dev/null

insert into house_members(house_id, user_id, role, default_split_percent) values
  (tst.casa('A'), tst.id('bia'), 'member', 0), (tst.casa('A'), tst.id('davi'), 'admin', 0);
insert into savings_vaults(id, house_id, name, current_balance_cents) values (tst.id('caixinha'), tst.casa('A'), 'Viagem', 10000);
insert into p2p_loans(id, house_id, lender_id, lender_is_house, borrower_id, title, total_amount_cents, installments_count, created_by, repay_to_vault_id) values
  (tst.id('emp_casa'), tst.casa('A'), null, true, tst.id('bia'), 'Da casa', 50000, 1, tst.id('ana'), tst.id('caixinha')),
  (tst.id('emp_ana_bia'), tst.casa('A'), tst.id('ana'), false, tst.id('bia'), 'Pessoal', 30000, 1, tst.id('bia'), null);
insert into p2p_installments(id, loan_id, installment_number, amount_cents, due_date) values
  (tst.id('parc_casa'), tst.id('emp_casa'), 1, 50000, current_date), (tst.id('parc_ana_bia'), tst.id('emp_ana_bia'), 1, 30000, current_date);
insert into events(id, house_id, title, start_time, end_time, visibility, created_by) values
  (tst.id('evento'), tst.casa('A'), 'Restrito', now(), now(), 'restricted', tst.id('ana'));
insert into house_expenses(id, house_id, title, amount_cents, paid_by_id, due_date, cycle_start_date, date, paid_at, status, created_by) values
  (tst.id('luz'), tst.casa('A'), 'Luz', 20000, tst.id('ana'), current_date - 20, current_date - 40, now() - interval '20 days', now() - interval '20 days', 'paid', tst.id('ana'));
insert into split_rules(expense_id, member_id, percentage_basis_points, calculated_cents) values (tst.id('luz'), tst.id('ana'), 10000, 20000);

\set saldo 'select current_balance_cents::text from savings_vaults where name = ''Viagem'''

-- Pagamentos
select tst.t('outra casa não grava pagamento', 'caio', $$insert into payments(id,house_id,payer_id,amount_cents,type,created_by) values(tst.id('pgto'),tst.casa('C'),tst.id('caio'),1,'p2p_installment',tst.id('caio'))$$, 'nega');
select tst.t('outra casa não aloca em parcela', 'caio', $$insert into payment_allocations(payment_id,installment_id,allocated_cents) values(tst.id('pgto'),tst.id('parc_casa'),700000)$$, '10000',
  $$insert into payments(id,house_id,payer_id,amount_cents,type,created_by) values(tst.id('pgto'),tst.casa('C'),tst.id('caio'),1,'p2p_installment',tst.id('caio'))$$, :'saldo');
select tst.t('morador não aloca direto', 'bia', $$insert into payment_allocations(payment_id,installment_id,allocated_cents) values(tst.id('pgto'),tst.id('parc_casa'),700000)$$, '10000',
  $$insert into payments(id,house_id,payer_id,amount_cents,type,created_by) values(tst.id('pgto'),tst.casa('A'),tst.id('bia'),1,'p2p_installment',tst.id('bia'))$$, :'saldo');
select tst.t('pagamento normal cai na caixinha', 'bia', $$select 'ok' from pay_p2p_loan(tst.id('emp_casa'),20000)$$, '30000', null, :'saldo');
select tst.t('estorno tira da caixinha', 'bia', $$select reverse_p2p_payment((select id from payments limit 1))::text$$, '10000',
  $$select set_config('request.jwt.claims', json_build_object('sub', tst.id('bia'))::text, true), pay_p2p_loan(tst.id('emp_casa'),20000)$$, :'saldo');

-- Empréstimos
select tst.t('morador não inclui parcela', 'davi', $$insert into p2p_installments(loan_id,installment_number,amount_cents,due_date) values(tst.id('emp_ana_bia'),9,900000,current_date)$$, 'nega');
select tst.t('devedor não apaga parcela', 'bia', $$delete from p2p_installments where id=tst.id('parc_ana_bia') returning 'apagou'$$, 'nega');
select tst.t('função de parcelas não serve para inflar', 'bia', $$select insert_new_loan_installments(tst.id('emp_ana_bia'),'[{"installment_number":2,"amount_cents":1,"due_date":"2027-01-01"}]')::text$$, 'nega');
select tst.t('empréstimo cancelado não recebe', 'bia', $$select 'pagou' from pay_p2p_loan(tst.id('emp_casa'),50000)$$, 'nega', $$update p2p_loans set status='cancelled' where id=tst.id('emp_casa')$$);
select tst.t('parcela de cancelado não recebe', 'bia', $$select 'pagou' from pay_p2p_installment(tst.id('parc_casa'),50000)$$, 'nega', $$update p2p_loans set status='cancelled' where id=tst.id('emp_casa')$$);
select tst.t('cancelado não renegocia', 'ana', $$select renegotiate_p2p_loan(tst.id('emp_ana_bia'),2,current_date)::text$$, 'nega', $$update p2p_loans set status='cancelled' where id=tst.id('emp_ana_bia')$$);
select tst.t('aguardando aprovação não recebe', 'bia', $$select 'pagou' from pay_p2p_loan(tst.id('emp_casa'),50000)$$, 'nega', $$update p2p_loans set awaiting_approval=true where id=tst.id('emp_casa')$$);
select tst.t('credor não força aceite', 'ana', $$select 'pagou' from pay_p2p_loan(tst.id('emp_ana_bia'),1)$$, 'true', $$update p2p_loans set awaiting_acceptance=true where id=tst.id('emp_ana_bia')$$, $$select awaiting_acceptance::text from p2p_loans where id=tst.id('emp_ana_bia')$$);
select tst.t('devedor paga e aceita', 'bia', $$select 'pagou' from pay_p2p_loan(tst.id('emp_ana_bia'),1)$$, 'false', $$update p2p_loans set awaiting_acceptance=true where id=tst.id('emp_ana_bia')$$, $$select awaiting_acceptance::text from p2p_loans where id=tst.id('emp_ana_bia')$$);
select tst.t('ex-morador não renegocia', 'bia', $$select renegotiate_p2p_loan(tst.id('emp_ana_bia'),10,current_date)::text$$, 'nega', $$update house_members set left_at=now() where user_id=tst.id('bia')$$);
select tst.t('credor renegocia', 'ana', $$select renegotiate_p2p_loan(tst.id('emp_ana_bia'),3,current_date)::text$$, 'true');
select tst.t('empréstimo novo com parcelas', 'ana', $$select 'ok' from create_p2p_loan(jsonb_build_object('house_id',tst.casa('A'),'lender_id',tst.id('ana'),'borrower_id',tst.id('bia'),'title','Novo','total_amount_cents',1000,'installments',jsonb_build_array(jsonb_build_object('installment_number',1,'amount_cents',1000,'due_date',current_date))))$$, 'ok');
select tst.t('empréstimo novo com soma errada', 'ana', $$select 'ok' from create_p2p_loan(jsonb_build_object('house_id',tst.casa('A'),'lender_id',tst.id('ana'),'borrower_id',tst.id('bia'),'title','Novo','total_amount_cents',1000,'installments',jsonb_build_array(jsonb_build_object('installment_number',1,'amount_cents',999000,'due_date',current_date))))$$, 'nega');
select tst.t('empréstimo da casa nasce aguardando aceite', 'ana', $$select 'ok' from create_house_loan(jsonb_build_object('house_id',tst.casa('A'),'borrower_id',tst.id('bia'),'title','Novo','total_amount_cents',1000,'installments',jsonb_build_array(jsonb_build_object('installment_number',1,'amount_cents',1000,'due_date',current_date))),'vault',tst.id('caixinha'))$$, '9000', null, :'saldo');
select tst.t('empréstimo cita gente de fora', 'ana', $$insert into p2p_loans(house_id,lender_id,borrower_id,title,total_amount_cents,installments_count,created_by) values(tst.casa('A'),tst.id('ana'),tst.id('caio'),'x',1,1,tst.id('ana'))$$, 'nega');

-- Moradores
select tst.t('admin não vira dono', 'davi', $$update house_members set role='owner' where user_id=tst.id('davi') returning role$$, 'nega');
select tst.t('admin não rebaixa a dona', 'davi', $$update house_members set role='member' where user_id=tst.id('ana') and house_id=tst.casa('A') returning role$$, 'nega');
select tst.t('admin não remove a dona', 'davi', $$delete from house_members where user_id=tst.id('ana') and house_id=tst.casa('A') returning 'removeu'$$, 'nega');
select tst.t('admin não troca quem criou', 'davi', $$update houses set created_by=tst.id('davi') where id=tst.casa('A') returning 'trocou'$$, 'nega');
select tst.t('admin muda percentual', 'davi', $$update house_members set default_split_percent=40 where user_id=tst.id('ana') and house_id=tst.casa('A') returning 'ok'$$, 'ok');
select tst.t('admin muda nome da casa', 'davi', $$update houses set name='Nova' where id=tst.casa('A') returning name$$, 'Nova');
select tst.t('dona promove', 'ana', $$update house_members set role='owner' where user_id=tst.id('bia') returning role$$, 'owner');
select tst.t('admin remove morador', 'davi', $$delete from house_members where user_id=tst.id('bia') returning 'removeu'$$, 'removeu');
select tst.t('criador removido não volta', 'ana', $$insert into house_members(house_id,user_id,role,default_split_percent) values(tst.casa('A'),tst.id('ana'),'owner',0)$$, 'nega', $$delete from house_members where user_id=tst.id('ana') and house_id=tst.casa('A')$$);
select tst.t('criador que saiu não vê a casa', 'ana', $$select name from houses where id=tst.casa('A')$$, 'nega', $$update house_members set left_at=now() where user_id=tst.id('ana') and house_id=tst.casa('A')$$);
select tst.t('admin não põe gente sem convite', 'davi', $$insert into house_members(house_id,user_id,role) values(tst.casa('A'),tst.id('caio'),'member')$$, 'nega');
select tst.t('criar casa direto: criador entra', 'bia', $$with x as (select 1) insert into house_members(house_id,user_id,role) values('77777777-0000-0000-0000-000000000001',tst.id('bia'),'owner') returning role$$, 'owner',
  $$insert into houses(id,name,created_by) values('77777777-0000-0000-0000-000000000001','Direta',tst.id('bia'))$$);
select tst.t('sair da casa passa a posse', 'ana', $$select leave_house(tst.casa('A'))$$, 'sim', null, $$select case when created_by <> tst.id('ana') then 'sim' else 'não' end from houses where id=tst.casa('A')$$);
select tst.t('excluir casa', 'ana', $$select delete_house(tst.casa('A'))$$, '0', null, $$select count(*)::text from houses where id=tst.casa('A')$$);
select tst.t('excluir casa arquivada', 'ana', $$select delete_house(tst.casa('A'))$$, '0', $$update houses set archived_at=now() where id=tst.casa('A')$$, $$select count(*)::text from houses where id=tst.casa('A')$$);

-- Conta suspensa e casa arquivada
select tst.t('suspensa não lê', 'bia', $$select count(*)::text from house_expenses$$, '0', $$update account_status set status='suspended' where user_id=tst.id('bia')$$);
select tst.t('suspensa não grava', 'bia', $$insert into contributions(house_id,member_id,amount_cents,cycle_start_date,created_by) values(tst.casa('A'),tst.id('bia'),100,current_date,tst.id('bia'))$$, 'nega', $$update account_status set status='suspended' where user_id=tst.id('bia')$$);
select tst.t('arquivada não recebe aporte', 'bia', $$insert into contributions(house_id,member_id,amount_cents,cycle_start_date,created_by) values(tst.casa('A'),tst.id('bia'),100,current_date,tst.id('bia'))$$, 'nega', $$update houses set archived_at=now() where id=tst.casa('A')$$);
select tst.t('arquivada continua legível', 'bia', $$select count(*)::text from house_expenses$$, '1', $$update houses set archived_at=now() where id=tst.casa('A')$$);
select tst.t('desarquivar', 'ana', $$select unarchive_house(tst.casa('A'))$$, 'ativa', $$update houses set archived_at=now() where id=tst.casa('A')$$, $$select case when archived_at is null then 'ativa' end from houses where id=tst.casa('A')$$);
select tst.t('aporte normal', 'bia', $$insert into contributions(house_id,member_id,amount_cents,cycle_start_date,created_by) values(tst.casa('A'),tst.id('bia'),100,current_date,tst.id('bia')) returning 'ok'$$, 'ok');
select tst.t('outra casa lê nada', 'caio', $$select ((select count(*) from house_expenses)+(select count(*) from p2p_loans)+(select count(*) from savings_vaults where house_id=tst.casa('A')))::text$$, '0');

-- Agenda
select tst.t('não entra em evento restrito', 'bia', $$insert into event_participants(event_id,user_id) values(tst.id('evento'),tst.id('bia'))$$, 'nega');
select tst.t('outra casa não entra em evento', 'caio', $$insert into event_participants(event_id,user_id) values(tst.id('evento'),tst.id('caio'))$$, 'nega');
select tst.t('criadora convida', 'ana', $$insert into event_participants(event_id,user_id,house_id) values(tst.id('evento'),tst.id('bia'),tst.casa('A')) on conflict (event_id,user_id) do update set is_essential=true returning 'ok'$$, 'ok');
select tst.t('evento da casa aceita convite de morador', 'bia', $$insert into event_participants(event_id,user_id) values(tst.id('evento'),tst.id('davi')) returning 'ok'$$, 'ok', $$update events set visibility='house' where id=tst.id('evento')$$);

-- Despesas acertadas
\set acertada 'update house_expenses set settled_at=now() where id=tst.id(''luz'')'
\set fechado 'insert into settlements(house_id,cycle_start_date,status,cycle_end_date) values(tst.casa(''A''),current_date-40,''confirmed'',current_date-10)'
select tst.t('não limpa a marca do acerto', 'bia', $$update house_expenses set settled_at=null where id=tst.id('luz') returning 'limpou'$$, 'nega', :'acertada');
select tst.t('título de acertada muda', 'bia', $$update house_expenses set title='Luz nov' where id=tst.id('luz') returning title$$, 'Luz nov', :'acertada');
select tst.t('rateio de acertada não muda', 'bia', $$update split_rules set member_id=tst.id('bia') where expense_id=tst.id('luz') returning 'trocou'$$, 'nega', :'acertada');
select tst.t('rateio de acertada não some', 'bia', $$delete from split_rules where expense_id=tst.id('luz') returning 'apagou'$$, 'nega', :'acertada');
select tst.t('rateio de ciclo aberto muda', 'bia', $$delete from split_rules where expense_id=tst.id('luz') returning 'ok'$$, 'ok');
select tst.t('ciclo fechado: não apaga direto', 'bia', $$delete from house_expenses where id=tst.id('luz') returning 'apagou'$$, 'nega', :'fechado');
select tst.t('ciclo fechado: não apaga pela função', 'bia', $$select delete_house_expense(tst.id('luz'))::text$$, 'nega', :'fechado');
select tst.t('ciclo aberto: apaga pela função', 'bia', $$select delete_house_expense(tst.id('luz'))::text$$, 'true');
select tst.t('despesa paga por gente de fora', 'ana', $$insert into house_expenses(house_id,title,amount_cents,paid_by_id,due_date,cycle_start_date,created_by) values(tst.casa('A'),'x',1,tst.id('caio'),current_date,current_date,tst.id('ana'))$$, 'nega');
select tst.t('formas de pagamento: morador não apaga', 'bia', $$delete from payment_methods where house_id=tst.casa('A') returning 'apagou'$$, 'nega');

-- Fechamento: quem saiu com contas também acerta
select tst.t('ex-morador entra no fechamento', 'ana',
  $$select 'ok' from confirm_cycle_settlement(jsonb_build_object('house_id',tst.casa('A'),'cycle_start_date',current_date-29,'cycle_end_date',current_date,'data_version',settlement_data_version(tst.casa('A')),
    'contributions',jsonb_build_array(jsonb_build_object('member_id',tst.id('bia'),'amount_cents',500)),
    'transfers',jsonb_build_array(jsonb_build_object('from_member_id',tst.id('bia'),'to_member_id',tst.id('ana'),'amount_cents',500))))$$, 'ok',
  $$update house_members set left_at=now() where user_id=tst.id('bia')$$);
select tst.t('morador não fecha', 'bia', $$select 'ok' from confirm_cycle_settlement(jsonb_build_object('house_id',tst.casa('A'),'cycle_start_date',current_date-29,'data_version','x'))$$, 'nega');

-- Cota de IA
select tst.t('app não reserva cota', 'bia', $$select reserve_ai_usage(tst.casa('A'),tst.id('bia'),'capture','m')::text$$, 'nega');
do $$
declare v_limit integer := plan_limit(house_plan(tst.casa('A')), 'ai_reads_per_day');
begin
  if v_limit is null then raise exception 'FALHOU: plano Free sem cota de IA'; end if;
  for i in 1..v_limit loop
    if reserve_ai_usage(tst.casa('A'), tst.id('bia'), 'capture', 'm') is null then raise exception 'FALHOU: cota acabou cedo'; end if;
  end loop;
  if reserve_ai_usage(tst.casa('A'), tst.id('bia'), 'capture', 'm') is not null then raise exception 'FALHOU: cota passou do limite'; end if;
  update ai_usage set status = 'error' where id = (select id from ai_usage limit 1);
  if reserve_ai_usage(tst.casa('A'), tst.id('bia'), 'capture', 'm') is null then raise exception 'FALHOU: leitura que falhou gastou a cota'; end if;
  raise info 'ok: cota de IA';
end $$;

-- Toda tabela do app tem RLS
do $$
declare v text;
begin
  select string_agg(relname, ', ') into v from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity;
  if v is not null then raise exception 'FALHOU: tabelas sem RLS: %', v; end if;
end $$;
\echo Testes de segurança: todos passaram
