-- ==============================================================================
-- 0136: Correções da auditoria de 25/12/2026
-- Descrição:
--   1) Pagamentos e alocações só entram pelas funções do banco. Antes, qualquer
--      conta gravava direto e creditava a caixinha até de outra casa.
--   2) Moradores: só o dono mexe em dono; quem criou a casa e foi removido não
--      volta sozinho; ninguém troca quem criou a casa pelo app.
--   3) Conta suspensa deixa de ler e gravar os dados da casa.
--   4) Empréstimos: parcela só entra junto com o empréstimo; cancelado, à espera
--      de aprovação ou não aceito não recebe pagamento do credor.
--   5) Agenda: evento restrito só ganha participante por quem o criou.
--   6) Despesa acertada: a marca do fechamento e o rateio não mudam pelo app.
--   7) Casa arquivada não recebe lançamento; quem paga ou deve é da casa.
--   8) Fechamento: quem saiu com contas em aberto também acerta, e a versão dos
--      dados cobre as formas de pagamento e as regras da casa.
--   9) Cota diária de IA reservada numa operação só, pelo dia de Brasília.
-- ==============================================================================

-- 1. Pagamentos ----------------------------------------------------------------

drop policy if exists "payments_insert_member" on public.payments;
drop policy if exists "payment_allocations_insert_member" on public.payment_allocations;
revoke insert, update, delete on public.payments from anon, authenticated;
revoke insert, update, delete on public.payment_allocations from anon, authenticated;

create or replace function public.route_house_loan_payment_to_vault()
 returns trigger
 language plpgsql
 security definer
 set search_path = public
as $$
declare
  v_loan public.p2p_loans%rowtype;
  v_payment public.payments%rowtype;
  v_vault_id uuid;
  v_chosen text;
begin
  select l.* into v_loan
  from public.p2p_installments i
  join public.p2p_loans l on l.id = i.loan_id
  where i.id = new.installment_id;

  -- A parcela e o pagamento são da mesma casa, e a alocação não passa do que foi pago
  if found then
    select * into v_payment from public.payments where id = new.payment_id;
    if v_payment.house_id is distinct from v_loan.house_id then
      raise exception 'A parcela não pertence à casa deste pagamento.';
    end if;
    if new.allocated_cents > v_payment.amount_cents then
      raise exception 'A parte da parcela passa do valor do pagamento.';
    end if;
  end if;

  -- Empréstimo do ciclo: o pagamento volta para o Caixa, nunca para uma Caixinha
  if v_loan.id is null or not v_loan.lender_is_house or v_loan.house_funding = 'cycle' then
    return new;
  end if;

  v_vault_id := public.p2p_loan_repay_vault(v_loan.id);

  -- Sem caixinha de origem: vale a escolhida por quem está pagando
  if v_vault_id is null then
    v_chosen := nullif(current_setting('omnilar.repay_vault_id', true), '');
    if v_chosen is not null then
      select v.id into v_vault_id
      from public.savings_vaults v
      where v.id = v_chosen::uuid and v.house_id = v_loan.house_id and v.deleted_at is null;
      if v_vault_id is null then
        raise exception 'Caixinha não encontrada nesta casa.';
      end if;
    end if;
  end if;

  if v_vault_id is null then
    return new;
  end if;

  update public.savings_vaults
  set current_balance_cents = current_balance_cents + new.allocated_cents
  where id = v_vault_id;

  insert into public.savings_transactions (vault_id, house_id, member_id, amount_cents, type, description)
  values (
    v_vault_id, v_loan.house_id, v_loan.borrower_id, new.allocated_cents, 'deposit',
    'Pagamento de acordo com o Lar: ' || v_loan.title
  );

  return new;
end;
$$;

-- 2 e 3. Moradores e contas ----------------------------------------------------

create or replace function public.is_house_member(h uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.house_members
    where house_id = h and user_id = auth.uid() and left_at is null
  ) and public.account_is_active(auth.uid());
$$;

create or replace function public.is_house_admin(h uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.house_members
    where house_id = h and user_id = auth.uid() and role in ('owner', 'admin') and left_at is null
  ) and public.account_is_active(auth.uid());
$$;

-- Diz se a casa já teve algum morador (inclusive quem saiu)
create or replace function public.house_has_members(p_house_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.house_members where house_id = p_house_id);
$$;
revoke execute on function public.house_has_members(uuid) from public, anon;
grant execute on function public.house_has_members(uuid) to authenticated, service_role;

-- Quem criou a casa entra nela uma vez só, ao criar; os demais, pelo convite
drop policy if exists "house_members_insert_owner_or_admin" on public.house_members;
drop policy if exists "house_members_insert_creator" on public.house_members;
create policy "house_members_insert_creator" on public.house_members for insert
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.houses h
      where h.id = house_members.house_id and h.created_by = (select auth.uid())
    )
    and not public.house_has_members(house_id)
  );

drop policy if exists "houses_select_member" on public.houses;
create policy "houses_select_member" on public.houses for select
  using (
    public.is_house_member(id)
    or (created_by = (select auth.uid()) and not public.house_has_members(id))
  );

drop policy if exists "categories_insert_member" on public.categories;
create policy "categories_insert_member" on public.categories for insert
  with check (public.is_house_member(house_id));

drop policy if exists "payment_methods_insert_member" on public.payment_methods;
create policy "payment_methods_insert_member" on public.payment_methods for insert
  with check (public.is_house_member(house_id));

-- Mudar ou excluir forma de pagamento: administrador, dono dela ou quem a criou
-- Produção já não tinha as duas políticas abertas a qualquer morador; banco novo tinha
drop policy if exists "payment_methods_update_member" on public.payment_methods;
drop policy if exists "payment_methods_update_owner_or_admin" on public.payment_methods;
create policy "payment_methods_update_owner_or_admin" on public.payment_methods for update
  using (public.is_house_member(house_id) and (public.is_house_admin(house_id)
    or owner_id = (select auth.uid()) or created_by = (select auth.uid())))
  with check (public.is_house_member(house_id) and (public.is_house_admin(house_id)
    or owner_id = (select auth.uid()) or created_by = (select auth.uid())));
drop policy if exists "payment_methods_delete_member" on public.payment_methods;
drop policy if exists "payment_methods_delete_owner_or_admin" on public.payment_methods;
create policy "payment_methods_delete_owner_or_admin" on public.payment_methods for delete
  using (
    public.is_house_member(house_id)
    and (
      public.is_house_admin(house_id)
      or owner_id = (select auth.uid())
      or created_by = (select auth.uid())
    )
  );

create or replace function public.guard_house_member_roles()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_is_owner boolean;
begin
  -- As funções do banco (convite, saída, exclusão de conta) aplicam as próprias regras
  if current_user not in ('authenticated', 'anon') or pg_trigger_depth() > 1 then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  select exists (
    select 1 from public.house_members m
    where m.house_id = old.house_id and m.user_id = auth.uid()
      and m.role = 'owner' and m.left_at is null
  ) into v_is_owner;

  if tg_op = 'DELETE' then
    if old.role = 'owner' and old.user_id is distinct from auth.uid() and not v_is_owner then
      raise exception 'Só quem é dono da casa pode remover um dono.';
    end if;
    return old;
  end if;

  if new.house_id is distinct from old.house_id or new.user_id is distinct from old.user_id then
    raise exception 'O vínculo do morador com a casa não pode ser trocado.';
  end if;
  if new.role is distinct from old.role and (new.role = 'owner' or old.role = 'owner') and not v_is_owner then
    raise exception 'Só quem é dono da casa pode dar ou tirar o papel de dono.';
  end if;
  if new.left_at is distinct from old.left_at then
    if old.left_at is not null then
      raise exception 'Quem saiu da casa volta por um convite.';
    elsif old.role = 'owner' and not v_is_owner then
      raise exception 'Só quem é dono da casa pode remover um dono.';
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_house_member_roles() from public, anon, authenticated;
drop trigger if exists trg_house_members_guard_roles on public.house_members;
create trigger trg_house_members_guard_roles
  before update or delete on public.house_members
  for each row execute function public.guard_house_member_roles();

create or replace function public.guard_house_identity()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon') then
    if new.created_by is distinct from old.created_by then
      raise exception 'Quem criou a casa não pode ser trocado por aqui.';
    end if;
    if new.archived_at is distinct from old.archived_at then
      raise exception 'Use Arquivar ou Desarquivar a casa em Configurações.';
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_house_identity() from public, anon, authenticated;
drop trigger if exists trg_houses_guard_identity on public.houses;
create trigger trg_houses_guard_identity
  before update on public.houses
  for each row execute function public.guard_house_identity();

-- 4. Empréstimos ---------------------------------------------------------------

drop policy if exists "p2p_installments_insert_parties" on public.p2p_installments;
drop policy if exists "p2p_installments_delete_parties" on public.p2p_installments;
revoke insert, update, delete on public.p2p_installments from anon, authenticated;

-- Parcelas de um empréstimo recém-criado: uma vez só, por quem o lançou. O
-- empréstimo em si continua sendo gravado com as permissões de quem lança.
create or replace function public.insert_new_loan_installments(p_loan_id uuid, p_installments jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_loan public.p2p_loans%rowtype;
begin
  select * into v_loan from public.p2p_loans where id = p_loan_id for update;
  if not found or v_loan.created_by is distinct from auth.uid() then
    raise exception 'Empréstimo não encontrado.';
  end if;
  if exists (select 1 from public.p2p_installments where loan_id = p_loan_id) then
    raise exception 'As parcelas deste empréstimo já foram lançadas.';
  end if;
  if (select sum((i->>'amount_cents')::bigint) from jsonb_array_elements(p_installments) i)
     is distinct from v_loan.total_amount_cents then
    raise exception 'As parcelas não somam o valor do empréstimo.';
  end if;

  insert into public.p2p_installments (
    id, loan_id, installment_number, amount_cents, paid_cents, due_date, status, paid_at
  )
  select
    coalesce((inst->>'id')::uuid, gen_random_uuid()),
    p_loan_id,
    (inst->>'installment_number')::integer,
    (inst->>'amount_cents')::bigint,
    coalesce((inst->>'paid_cents')::bigint, 0),
    (inst->>'due_date')::date,
    coalesce(inst->>'status', 'pending'),
    (inst->>'paid_at')::timestamptz
  from jsonb_array_elements(p_installments) as inst;
end;
$$;
revoke execute on function public.insert_new_loan_installments(uuid, jsonb) from public, anon;
grant execute on function public.insert_new_loan_installments(uuid, jsonb) to authenticated, service_role;

create or replace function public.create_p2p_loan(p_loan jsonb)
 returns uuid
 language plpgsql
 set search_path = public
as $$
declare
  v_id uuid;
  v_house uuid := (p_loan->>'house_id')::uuid;
  v_funding text := nullif(p_loan->>'house_funding', '');
  v_funded_on date := (p_loan->>'funded_on')::date;
begin
  if jsonb_array_length(coalesce(p_loan->'installments', '[]'::jsonb)) = 0 then
    raise exception 'O empréstimo precisa de ao menos uma parcela.';
  end if;
  if v_funding is not null then
    if v_funding <> 'cycle' then
      raise exception 'Empréstimo de caixinha é criado por create_house_loan.';
    end if;
    if not coalesce((p_loan->>'lender_is_house')::boolean, false) then
      raise exception 'Só o Caixa da Casa empresta dinheiro do ciclo.';
    end if;
    if v_funded_on is null then
      raise exception 'Informe o dia em que o dinheiro saiu do Caixa.';
    end if;
    if public.house_date_is_closed(v_house, v_funded_on) then
      raise exception 'Este ciclo já foi fechado. Reabra o ciclo no Fechamento para tirar dinheiro do Caixa dele.';
    end if;
  end if;

  insert into public.p2p_loans (
    id, house_id, lender_id, lender_is_house, repayment_mode, settle_in_cycle,
    borrower_id, title, description, total_amount_cents, installments_count,
    status, created_by, created_at, house_funding, funded_on, installment_plan_ids
  ) values (
    coalesce((p_loan->>'id')::uuid, gen_random_uuid()),
    v_house,
    (p_loan->>'lender_id')::uuid,
    coalesce((p_loan->>'lender_is_house')::boolean, false),
    coalesce(p_loan->>'repayment_mode', 'installments'),
    coalesce((p_loan->>'settle_in_cycle')::boolean, true),
    (p_loan->>'borrower_id')::uuid,
    p_loan->>'title',
    p_loan->>'description',
    (p_loan->>'total_amount_cents')::bigint,
    coalesce((p_loan->>'installments_count')::integer, 1),
    coalesce(p_loan->>'status', 'active'),
    auth.uid(),
    coalesce((p_loan->>'created_at')::timestamptz, now()),
    v_funding,
    case when v_funding is not null then v_funded_on end,
    coalesce(
      array(
        select (value #>> '{}')::uuid
        from jsonb_array_elements(coalesce(p_loan->'installment_plan_ids', '[]'::jsonb))
      ),
      '{}'::uuid[]
    )
  )
  returning id into v_id;

  perform public.insert_new_loan_installments(v_id, p_loan->'installments');

  return v_id;
end;
$$;

create or replace function public.accept_p2p_loan_on_payment()
 returns trigger
 language plpgsql
 security definer
 set search_path = public
as $$
begin
  if new.paid_cents > coalesce(old.paid_cents, 0) then
    update public.p2p_loans
       set awaiting_acceptance = false, accepted_at = now()
     where id = new.loan_id and awaiting_acceptance
       -- Só o pagamento feito por quem deve vale como aceite
       and (auth.uid() is null or borrower_id = auth.uid());
  end if;
  return new;
end;
$$;

create or replace function public.pay_p2p_loan(p_loan_id uuid, p_amount_cents bigint, p_payment_method_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 returns uuid
 language plpgsql
 security definer
 set search_path = public
as $$
declare
  v_loan public.p2p_loans%rowtype;
  v_installment public.p2p_installments%rowtype;
  v_payment_id uuid;
  v_total_remaining bigint;
  v_left bigint;
  v_part bigint;
begin
  select * into v_loan from public.p2p_loans where id = p_loan_id for update;
  if not found then
    raise exception 'Empréstimo não encontrado.';
  end if;

  if not public.is_house_member(v_loan.house_id) then
    raise exception 'Acesso negado: você não é membro desta casa';
  end if;

  -- Devedor ou credor podem pagar/baixar; no Caixa da Casa, também o admin
  if auth.uid() is distinct from v_loan.borrower_id
     and auth.uid() is distinct from v_loan.lender_id
     and not (v_loan.lender_is_house and public.is_house_admin(v_loan.house_id)) then
    raise exception 'Permissão negada para abater este empréstimo.';
  end if;

  if v_loan.status not in ('active', 'renegotiated') then
    raise exception 'Este empréstimo não está em aberto.';
  end if;
  if v_loan.awaiting_approval then
    raise exception 'Este empréstimo ainda aguarda a aprovação de quem administra a casa.';
  end if;
  -- Um pagamento lançado pelo credor não pode valer como aceite do devedor
  if v_loan.awaiting_acceptance and auth.uid() is distinct from v_loan.borrower_id then
    raise exception 'Quem deve ainda não aceitou este empréstimo. Registre o pagamento depois do aceite.';
  end if;

  select coalesce(sum(amount_cents - paid_cents), 0) into v_total_remaining
  from public.p2p_installments
  where loan_id = p_loan_id and status in ('pending', 'partial');

  if p_amount_cents <= 0 or p_amount_cents > v_total_remaining then
    raise exception 'Valor inválido. Saldo devedor: % centavos.', v_total_remaining;
  end if;

  -- 1. Ledger imutável (receiver_id null = pagamento para a Casa)
  insert into public.payments (
    house_id, payer_id, receiver_id, amount_cents, type, notes, payment_method_id, created_by
  ) values (
    v_loan.house_id, v_loan.borrower_id, v_loan.lender_id, p_amount_cents, 'p2p_installment', p_notes, p_payment_method_id, auth.uid()
  ) returning id into v_payment_id;

  -- 2. Distribui das parcelas mais antigas para as mais novas
  v_left := p_amount_cents;
  for v_installment in
    select * from public.p2p_installments
    where loan_id = p_loan_id and status in ('pending', 'partial')
    order by due_date, installment_number
    for update
  loop
    exit when v_left <= 0;
    v_part := least(v_left, v_installment.amount_cents - v_installment.paid_cents);
    continue when v_part <= 0;

    insert into public.payment_allocations (
      payment_id, installment_id, allocated_cents
    ) values (
      v_payment_id, v_installment.id, v_part
    );

    update public.p2p_installments
    set
      paid_cents = paid_cents + v_part,
      status = case
        when (paid_cents + v_part) >= amount_cents then 'paid'
        else 'partial'
      end,
      paid_at = now()
    where id = v_installment.id;

    v_left := v_left - v_part;
  end loop;

  -- 3. Saldo zerado: empréstimo quitado
  if p_amount_cents = v_total_remaining then
    update public.p2p_loans set status = 'completed' where id = p_loan_id;
  end if;

  return v_payment_id;
end;
$$;

create or replace function public.pay_p2p_installment(p_installment_id uuid, p_amount_cents bigint, p_payment_method_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 returns uuid
 language plpgsql
 security definer
 set search_path = public
as $$
declare
  v_loan public.p2p_loans%rowtype;
begin
  select l.* into v_loan
  from public.p2p_installments i
  join public.p2p_loans l on l.id = i.loan_id
  where i.id = p_installment_id;

  if not found then
    raise exception 'Parcela não encontrada.';
  end if;

  if not public.is_house_member(v_loan.house_id) then
    raise exception 'Acesso negado: você não é membro desta casa';
  end if;

  -- Devedor ou credor podem pagar/baixar; no Caixa da Casa, também o admin
  if auth.uid() is distinct from v_loan.borrower_id
     and auth.uid() is distinct from v_loan.lender_id
     and not (v_loan.lender_is_house and public.is_house_admin(v_loan.house_id)) then
    raise exception 'Permissão negada para quitar esta parcela.';
  end if;

  if v_loan.status not in ('active', 'renegotiated') then
    raise exception 'Este empréstimo não está em aberto.';
  end if;
  if v_loan.awaiting_approval then
    raise exception 'Este empréstimo ainda aguarda a aprovação de quem administra a casa.';
  end if;
  -- Um pagamento lançado pelo credor não pode valer como aceite do devedor
  if v_loan.awaiting_acceptance and auth.uid() is distinct from v_loan.borrower_id then
    raise exception 'Quem deve ainda não aceitou este empréstimo. Registre o pagamento depois do aceite.';
  end if;

  return public.apply_p2p_installment_payment(p_installment_id, p_amount_cents, p_payment_method_id, p_notes);
end;
$$;

create or replace function public.renegotiate_p2p_loan(p_loan_id uuid, p_installments_count integer, p_first_due_date date)
 returns boolean
 language plpgsql
 security definer
 set search_path = public
as $$
declare
  v_loan public.p2p_loans%rowtype;
  v_remaining bigint;
  v_paid_count integer;
  v_kept integer[];
  v_quotient bigint;
  v_remainder bigint;
  v_next integer := 0;
begin
  select * into v_loan from public.p2p_loans where id = p_loan_id for update;
  if not found then
    raise exception 'Empréstimo não encontrado.';
  end if;

  if not public.is_house_member(v_loan.house_id) then
    raise exception 'Acesso negado: você não é membro desta casa';
  end if;

  -- Devedor ou credor podem renegociar; no Caixa da Casa, também o admin
  if auth.uid() is distinct from v_loan.borrower_id
     and auth.uid() is distinct from v_loan.lender_id
     and not (v_loan.lender_is_house and public.is_house_admin(v_loan.house_id)) then
    raise exception 'Permissão negada para renegociar este empréstimo.';
  end if;

  if v_loan.status not in ('active', 'renegotiated') then
    raise exception 'Este empréstimo não está em aberto.';
  end if;
  if v_loan.awaiting_approval then
    raise exception 'Este empréstimo ainda aguarda a aprovação de quem administra a casa.';
  end if;

  if p_installments_count is null or p_installments_count < 1 or p_installments_count > 120 then
    raise exception 'Número de parcelas inválido.';
  end if;
  if p_first_due_date is null then
    raise exception 'Data do primeiro vencimento é obrigatória.';
  end if;

  perform 1 from public.p2p_installments where loan_id = p_loan_id for update;

  select
    coalesce(sum(amount_cents - paid_cents) filter (where status in ('pending', 'partial')), 0),
    count(*) filter (where status = 'paid'),
    coalesce(array_agg(installment_number) filter (where status in ('paid', 'forgiven')), '{}')
  into v_remaining, v_paid_count, v_kept
  from public.p2p_installments
  where loan_id = p_loan_id;

  if v_remaining <= 0 then
    raise exception 'Não há saldo remanescente a ser renegociado.';
  end if;
  if v_remaining < p_installments_count then
    raise exception 'Saldo pequeno demais para esse número de parcelas.';
  end if;

  -- Parcelas em aberto saem de cena; pagas e perdoadas continuam valendo
  update public.p2p_installments
  set status = 'renegotiated'
  where loan_id = p_loan_id and status in ('pending', 'partial');

  v_quotient := v_remaining / p_installments_count;
  v_remainder := v_remaining % p_installments_count;

  for i in 0..(p_installments_count - 1) loop
    -- Números de parcelas pagas/perdoadas não são reutilizados
    loop
      v_next := v_next + 1;
      exit when not (v_next = any (v_kept));
    end loop;

    insert into public.p2p_installments (
      loan_id, installment_number, amount_cents, paid_cents, due_date, status
    ) values (
      p_loan_id,
      v_next,
      v_quotient + case when i < v_remainder then 1 else 0 end,
      0,
      (p_first_due_date + make_interval(months => i))::date,
      'pending'
    );
  end loop;

  -- Ao definir um parcelamento, um empréstimo sem prazo passa a ser parcelado
  update public.p2p_loans
  set
    status = 'renegotiated',
    installments_count = v_paid_count + p_installments_count,
    repayment_mode = 'installments'
  where id = p_loan_id;

  return true;
end;
$$;

create or replace function public.forgive_p2p_loan(p_loan_id uuid)
 returns boolean
 language plpgsql
 security definer
 set search_path = public
as $$
declare
  v_loan public.p2p_loans%rowtype;
begin
  select * into v_loan from public.p2p_loans where id = p_loan_id for update;
  if not found then
    raise exception 'Empréstimo não encontrado.';
  end if;

  if not public.is_house_member(v_loan.house_id) then
    raise exception 'Acesso negado: você não é membro desta casa';
  end if;

  if not (
    coalesce(auth.uid() = v_loan.lender_id, false)
    or (v_loan.lender_is_house and public.is_house_admin(v_loan.house_id))
  ) then
    raise exception 'Apenas o credor pode perdoar este empréstimo.';
  end if;

  if v_loan.status not in ('active', 'renegotiated') then
    raise exception 'Este empréstimo não está em aberto.';
  end if;

  update public.p2p_installments
  set status = 'forgiven'
  where loan_id = p_loan_id and status in ('pending', 'partial');

  update public.p2p_loans set status = 'forgiven' where id = p_loan_id;

  return true;
end;
$$;

-- 5. Agenda --------------------------------------------------------------------

-- Evento da casa: qualquer morador convida. Restrito ou privado: só quem criou.
create or replace function public.can_add_event_participant(p_event_id uuid, p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.events e
    where e.id = p_event_id
      and public.is_house_member(e.house_id)
      and (e.visibility = 'house' or e.created_by = auth.uid())
      and exists (
        select 1 from public.house_members m
        where m.house_id = e.house_id and m.user_id = p_user_id
      )
  );
$$;
revoke execute on function public.can_add_event_participant(uuid, uuid) from public, anon;
grant execute on function public.can_add_event_participant(uuid, uuid) to authenticated, service_role;

drop policy if exists "event_participants_insert_member" on public.event_participants;
create policy "event_participants_insert_member" on public.event_participants for insert
  with check (public.can_add_event_participant(event_id, user_id));

create or replace function public.guard_event_participant_identity()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.event_id is distinct from old.event_id or new.user_id is distinct from old.user_id) then
    raise exception 'O convite não pode ser passado para outro evento ou pessoa.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_event_participant_identity() from public, anon, authenticated;
drop trigger if exists trg_event_participants_guard_identity on public.event_participants;
create trigger trg_event_participants_guard_identity
  before update on public.event_participants
  for each row execute function public.guard_event_participant_identity();

-- 6. Despesas acertadas --------------------------------------------------------

create or replace function public.protect_settled_expense()
 returns trigger
 language plpgsql
 set search_path = public
as $$
begin
  -- As funções do banco aplicam a regra por conta própria, e exclusões em
  -- cascata (ex: a casa inteira) não passam por aqui
  if current_user not in ('authenticated', 'anon') or pg_trigger_depth() > 1 then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  -- A marca de "já acertada" é do fechamento: limpá-la reembolsaria em dobro
  if tg_op = 'UPDATE' and new.settled_at is distinct from old.settled_at then
    raise exception 'Só o Fechamento do Ciclo marca uma despesa como acertada.';
  end if;
  if tg_op = 'DELETE' and public.expense_counts_in_closed_cycle(old) then
    raise exception 'Esta despesa conta em um ciclo que já foi fechado. Reabra o ciclo no Fechamento para excluí-la.';
  end if;

  if old.settled_at is not null then
    if tg_op = 'DELETE' then
      raise exception 'Esta despesa já entrou em um fechamento de ciclo e não pode ser excluída. Lance um ajuste para corrigir o valor.';
    elsif new.deleted_at is not null and old.deleted_at is null then
      raise exception 'Esta despesa já entrou em um fechamento de ciclo e não pode ser excluída. Lance um ajuste para corrigir o valor.';
    elsif new.amount_cents is distinct from old.amount_cents
       or new.paid_by_id is distinct from old.paid_by_id
       or new.paid_out_of_pocket is distinct from old.paid_out_of_pocket then
      raise exception 'Esta despesa já entrou em um fechamento de ciclo: o valor e quem pagou não podem ser alterados. Lance um ajuste para corrigir a diferença.';
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create or replace function public.guard_settled_split_rules()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_row public.split_rules%rowtype;
  v_expense public.house_expenses%rowtype;
begin
  if tg_op = 'DELETE' then
    v_row := old;
  else
    v_row := new;
  end if;
  if current_user not in ('authenticated', 'anon') or pg_trigger_depth() > 1 then
    return v_row;
  end if;
  if tg_op = 'UPDATE' and new.expense_id is distinct from old.expense_id then
    raise exception 'O rateio não pode ser passado para outra despesa.';
  end if;

  select * into v_expense from public.house_expenses where id = v_row.expense_id;
  if found and (v_expense.settled_at is not null or public.expense_counts_in_closed_cycle(v_expense)) then
    raise exception 'O rateio desta despesa já entrou em um ciclo fechado e não pode ser alterado.';
  end if;
  if tg_op <> 'DELETE' and v_expense.id is not null and not exists (
    select 1 from public.house_members m
    where m.house_id = v_expense.house_id and m.user_id = new.member_id
  ) then
    raise exception 'O rateio só pode citar moradores da casa.';
  end if;
  return v_row;
end;
$$;
revoke execute on function public.guard_settled_split_rules() from public, anon, authenticated;
drop trigger if exists trg_split_rules_guard_settled on public.split_rules;
create trigger trg_split_rules_guard_settled
  before insert or update or delete on public.split_rules
  for each row execute function public.guard_settled_split_rules();

create or replace function public.delete_house_expense(p_expense_id uuid, p_scope text DEFAULT 'thisInstanceOnly'::text)
 returns boolean
 language plpgsql
 security definer
 set search_path = public
as $$
declare
  v_house_id uuid;
  v_series_id uuid;
  v_is_recurring boolean;
  v_due_date date;
  v_settled_at timestamptz;
  v_group_id uuid;
begin
  select house_id, recurring_series_id, is_recurring, due_date, settled_at, payment_group_id
  into v_house_id, v_series_id, v_is_recurring, v_due_date, v_settled_at, v_group_id
  from public.house_expenses
  where id = p_expense_id;

  if v_house_id is null then
    return false;
  end if;

  -- Valida se o usuário pertence à casa
  if not public.is_house_member(v_house_id) then
    raise exception 'Acesso negado: você não é membro desta casa';
  end if;

  if v_settled_at is not null then
    raise exception 'Esta despesa já entrou em um fechamento de ciclo e não pode ser excluída. Lance um ajuste para corrigir o valor.';
  end if;
  if exists (
    select 1 from public.house_expenses e
    where e.id = p_expense_id and public.expense_counts_in_closed_cycle(e)
  ) then
    raise exception 'Esta despesa conta em um ciclo que já foi fechado. Reabra o ciclo no Fechamento para excluí-la.';
  end if;

  -- Nota paga com mais de um meio: sai inteira ou não sai
  if v_group_id is not null then
    if coalesce(current_setting('omnilar.deleting_installment_plan', true), '') <> 'on'
       and exists (
         select 1 from public.house_expenses e
         where e.payment_group_id = v_group_id and e.house_id = v_house_id
           and e.deleted_at is null and e.installment_plan_id is not null
       ) then
      raise exception 'Esta nota tem uma compra parcelada no cartão. Exclua a compra parcelada inteira, que leva junto as outras partes da nota.';
    end if;

    if exists (
      select 1 from public.house_expenses e
      where e.payment_group_id = v_group_id
        and e.house_id = v_house_id
        and e.deleted_at is null
        and (e.settled_at is not null or public.expense_counts_in_closed_cycle(e))
    ) then
      raise exception 'Uma parte desta nota conta em um ciclo já fechado. Reabra o ciclo no Fechamento para excluí-la.';
    end if;

    update public.house_expenses
    set deleted_at = now()
    where payment_group_id = v_group_id
      and house_id = v_house_id
      and deleted_at is null;
    return true;
  end if;

  v_series_id := coalesce(v_series_id, case when v_is_recurring then p_expense_id else null end);

  -- Nos escopos de série, as ocorrências já acertadas ficam como histórico
  if p_scope = 'allInstances' then
    update public.house_expenses
    set deleted_at = now(), is_active = false
    where house_id = v_house_id
      and settled_at is null
      and not public.expense_counts_in_closed_cycle(house_expenses)
      and (
        id = p_expense_id
        or (v_series_id is not null and (id = v_series_id or recurring_series_id = v_series_id))
      );

  elsif p_scope = 'thisAndFuture' then
    if v_series_id is not null then
      update public.house_expenses
      set is_active = false
      where id = v_series_id;
    end if;

    update public.house_expenses
    set deleted_at = now()
    where house_id = v_house_id
      and settled_at is null
      and not public.expense_counts_in_closed_cycle(house_expenses)
      and (
        id = p_expense_id
        or (v_series_id is not null and (id = v_series_id or recurring_series_id = v_series_id))
      )
      and (v_due_date is null or due_date >= v_due_date);

  else
    -- Apenas esta ocorrência pontual
    update public.house_expenses
    set deleted_at = now()
    where id = p_expense_id;
  end if;

  return true;
end;
$$;

-- 7. Casa arquivada e pessoas da casa ------------------------------------------

create or replace function public.guard_archived_house()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Rotinas do servidor (sem usuário) e a exclusão da casa seguem
  if auth.uid() is null or coalesce(current_setting('omnilar.deleting_house', true), '') = 'on' then
    return new;
  end if;
  if exists (select 1 from public.houses h where h.id = new.house_id and h.archived_at is not null) then
    raise exception 'Esta casa está arquivada e não recebe lançamentos. Desarquive a casa para continuar.';
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_archived_house() from public, anon, authenticated;

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'house_expenses', 'contributions', 'p2p_loans', 'payments', 'house_inflows',
    'savings_transactions', 'savings_vaults', 'settlements', 'shared_projects'
  ]
  loop
    execute format('drop trigger if exists trg_guard_archived_house on public.%I', v_table);
    execute format(
      'create trigger trg_guard_archived_house before insert or update on public.%I
         for each row execute function public.guard_archived_house()', v_table);
  end loop;
end;
$$;

-- Quem paga, deve ou aporta precisa ter vínculo com a casa do lançamento. Vale
-- para o que o app grava; quem já saiu continua valendo no histórico.
create or replace function public.guard_person_of_house()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_column text;
  v_person uuid;
  v_old uuid;
begin
  if current_user not in ('authenticated', 'anon') or pg_trigger_depth() > 1 then
    return new;
  end if;
  foreach v_column in array tg_argv
  loop
    v_person := (to_jsonb(new) ->> v_column)::uuid;
    v_old := case when tg_op = 'UPDATE' then (to_jsonb(old) ->> v_column)::uuid end;
    if v_person is not null and v_person is distinct from v_old and not exists (
      select 1 from public.house_members m where m.house_id = new.house_id and m.user_id = v_person
    ) then
      raise exception 'A pessoa informada não é moradora desta casa.';
    end if;
  end loop;
  return new;
end;
$$;
revoke execute on function public.guard_person_of_house() from public, anon, authenticated;
drop trigger if exists trg_guard_person_of_house on public.house_expenses;
create trigger trg_guard_person_of_house before insert or update on public.house_expenses
  for each row execute function public.guard_person_of_house('paid_by_id');
drop trigger if exists trg_guard_person_of_house on public.contributions;
create trigger trg_guard_person_of_house before insert or update on public.contributions
  for each row execute function public.guard_person_of_house('member_id');
drop trigger if exists trg_guard_person_of_house on public.p2p_loans;
create trigger trg_guard_person_of_house before insert or update on public.p2p_loans
  for each row execute function public.guard_person_of_house('lender_id', 'borrower_id');

-- 8. Fechamento ----------------------------------------------------------------

create or replace function public.settlement_data_version(p_house_id uuid)
 returns text
 language plpgsql
 security definer
 set search_path = public
as $$
declare
  v_version text;
begin
  if not public.is_house_member(p_house_id) then
    raise exception 'Acesso negado: você não é membro desta casa';
  end if;

  select md5(concat_ws('|',
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select e.id, e.updated_at, e.deleted_at
             from public.house_expenses e where e.house_id = p_house_id) x),
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select s.id, s.expense_id, s.member_id, s.percentage_basis_points, s.fixed_amount_cents, s.calculated_cents
             from public.split_rules s
             join public.house_expenses e on e.id = s.expense_id
             where e.house_id = p_house_id) x),
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select i.id, i.expense_id, i.amount_cents, i.responsible_member_id, i.split_type
             from public.house_expense_items i
             join public.house_expenses e on e.id = i.expense_id
             where e.house_id = p_house_id) x),
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select c.id, c.member_id, c.amount_cents, c.cycle_start_date, c.date
             from public.contributions c where c.house_id = p_house_id) x),
    (select md5(coalesce(string_agg(x::text, ',' order by x.user_id), ''))
       from (select hm.user_id, hm.role, hm.left_at, hm.default_split_percent, hm.default_fixed_amount_cents
             from public.house_members hm where hm.house_id = p_house_id) x),
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select l.id, l.updated_at
             from public.p2p_loans l where l.house_id = p_house_id) x),
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select i.id, i.updated_at
             from public.p2p_installments i
             join public.p2p_loans l on l.id = i.loan_id
             where l.house_id = p_house_id) x),
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select v.id, v.current_balance_cents, v.deleted_at
             from public.savings_vaults v where v.house_id = p_house_id) x),
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select pm.id, pm.type, pm.consumes_contributions, pm.cycle_assignment
             from public.payment_methods pm where pm.house_id = p_house_id) x),
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select st.id, st.cycle_start_date, st.status, st.surplus_vaulted_cents, st.deficit_covered_cents,
                    st.surplus_rolled_cents, st.surplus_refunded_cents,
                    st.house_receivable_cents, st.house_forgiven_cents, st.house_loans_received_cents
             from public.settlements st where st.house_id = p_house_id) x),
    -- Entradas de fora (0096)
    (select md5(coalesce(string_agg(x::text, ',' order by x.id), ''))
       from (select hi.id, hi.amount_cents, hi.received_on, hi.updated_at
             from public.house_inflows hi where hi.house_id = p_house_id) x),
    -- Regras da casa que entram no cálculo (0136)
    (select md5((to_jsonb(h) - 'updated_at' - 'name' - 'folego_params' - 'budget_alert_stages'
                 - 'import_matching' - 'import_defaults' - 'csv_mappings' - 'shopping_units')::text)
       from public.houses h where h.id = p_house_id)
  )) into v_version;

  return v_version;
end;
$$;

create or replace function public.confirm_cycle_settlement(p_plan jsonb)
 returns uuid
 language plpgsql
 security definer
 set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_house_id uuid := (p_plan->>'house_id')::uuid;
  v_cycle date := (p_plan->>'cycle_start_date')::date;
  v_item jsonb;
  v_sub jsonb;
  v_vault public.savings_vaults%rowtype;
  v_amount bigint;
  v_member uuid;
  v_lender uuid;
  v_loan_id uuid;
  v_settlement_id uuid;
  v_house_received bigint := 0;
  v_cycle_end date := (p_plan->>'cycle_end_date')::date;
begin
  if v_uid is null then
    raise exception 'Usuário precisa estar autenticado.';
  end if;
  if v_house_id is null or v_cycle is null then
    raise exception 'Plano de fechamento incompleto.';
  end if;
  if not public.has_house_permission(v_house_id, 'fechar_ciclo') then
    raise exception 'Apenas administradores da casa podem fechar o ciclo.';
  end if;
  -- Fim do ciclo informado pelo app: um ciclo tem de 15 a 46 dias
  if v_cycle_end is not null and (v_cycle_end < v_cycle + 14 or v_cycle_end > v_cycle + 46) then
    raise exception 'O plano de fechamento tem um fim de ciclo inválido.';
  end if;

  -- Um fechamento por vez para o mesmo ciclo
  perform pg_advisory_xact_lock(hashtextextended(v_house_id::text || v_cycle::text, 0));

  if exists (
    select 1 from public.settlements
    where house_id = v_house_id and cycle_start_date = v_cycle and status in ('confirmed', 'completed')
  ) then
    raise exception 'Este ciclo já foi fechado.';
  end if;

  -- Quem lança despesa ou aporte nesta casa espera o fechamento terminar, e o
  -- fechamento espera os lançamentos em andamento
  perform pg_advisory_xact_lock(hashtextextended('house-ledger:' || v_house_id::text, 0));

  -- O plano foi calculado sobre os dados que o app leu: se algo mudou desde
  -- então, o admin revisa antes de fechar
  if p_plan->>'data_version' is null then
    raise exception 'Atualize o aplicativo para fechar o ciclo.';
  end if;
  if p_plan->>'data_version' <> public.settlement_data_version(v_house_id) then
    raise exception 'Os dados da casa mudaram desde o cálculo do fechamento. Revise os valores e confirme de novo.';
  end if;

  -- O plano é calculado no app de quem fecha: confere antes de gravar qualquer coisa
  if coalesce((p_plan->>'total_expenses_cents')::bigint, 0) < 0
     or coalesce((p_plan->>'total_contributions_cents')::bigint, 0) < 0
     or coalesce((p_plan->>'total_cleared_p2p_cents')::bigint, 0) < 0
     or coalesce((p_plan->>'surplus_vaulted_cents')::bigint, 0) < 0
     or coalesce((p_plan->>'deficit_covered_cents')::bigint, 0) < 0
     or coalesce((p_plan->>'surplus_rolled_cents')::bigint, 0) < 0
     or coalesce((p_plan->>'surplus_refunded_cents')::bigint, 0) < 0
     or coalesce((p_plan->>'house_receivable_cents')::bigint, 0) < 0
     or coalesce((p_plan->>'house_forgiven_cents')::bigint, 0) < 0 then
    raise exception 'O plano de fechamento tem um total negativo.';
  end if;

  if exists (
    select 1
    from (
      select value::uuid as id
      from jsonb_array_elements_text(coalesce(p_plan->'expense_ids', '[]'::jsonb))
      union all
      select value::uuid
      from jsonb_array_elements_text(coalesce(p_plan->'settled_expense_ids', '[]'::jsonb))
      union all
      select (value->>'expense_id')::uuid
      from jsonb_array_elements(coalesce(p_plan->'split_snapshots', '[]'::jsonb))
    ) x
    where not exists (
      select 1 from public.house_expenses e
      where e.id = x.id and e.house_id = v_house_id and e.deleted_at is null
    )
  ) then
    raise exception 'O plano de fechamento cita uma despesa que não existe nesta casa. Atualize a tela e tente de novo.';
  end if;

  -- O rateio congelado de cada despesa precisa somar o valor dela, entre moradores da casa
  if exists (
    select 1
    from jsonb_array_elements(coalesce(p_plan->'split_snapshots', '[]'::jsonb)) snap
    join public.house_expenses e on e.id = (snap->>'expense_id')::uuid
    where e.amount_cents <> (
        select coalesce(sum((rule->>'calculated_cents')::bigint), 0)
        from jsonb_array_elements(coalesce(snap->'rules', '[]'::jsonb)) rule
      )
      or exists (
        select 1
        from jsonb_array_elements(coalesce(snap->'rules', '[]'::jsonb)) rule
        where coalesce((rule->>'calculated_cents')::bigint, -1) < 0
          or not exists (
            select 1 from public.house_members hm
            where hm.house_id = v_house_id and hm.user_id = (rule->>'member_id')::uuid
          )
      )
  ) then
    raise exception 'O rateio de uma despesa no plano de fechamento não soma o valor dela. Atualize a tela e tente de novo.';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(coalesce(p_plan->'transfers', '[]'::jsonb)) t
    where coalesce((t->>'amount_cents')::bigint, 0) <= 0
      or t->>'from_member_id' is null
      or t->>'to_member_id' is null
      or t->>'from_member_id' = t->>'to_member_id'
      or not exists (
        select 1 from public.house_members hm
        where hm.house_id = v_house_id and hm.user_id = (t->>'from_member_id')::uuid
      )
      or not exists (
        select 1 from public.house_members hm
        where hm.house_id = v_house_id and hm.user_id = (t->>'to_member_id')::uuid
      )
  ) then
    raise exception 'O plano de fechamento tem uma transferência inválida.';
  end if;

  if exists (
    select 1
    from jsonb_array_elements(coalesce(p_plan->'new_loans', '[]'::jsonb)) l
    where (l->>'total_amount_cents')::bigint is distinct from (
      select sum((i->>'amount_cents')::bigint)
      from jsonb_array_elements(coalesce(l->'installments', '[]'::jsonb)) i
    )
  ) then
    raise exception 'O plano de fechamento tem um acordo cujas parcelas não somam o total.';
  end if;

  -- O que ficou a receber pelo Caixa precisa estar coberto por acordos com o Lar
  if coalesce((p_plan->>'house_receivable_cents')::bigint, 0) > (
       select coalesce(sum((l->>'total_amount_cents')::bigint), 0)
       from jsonb_array_elements(coalesce(p_plan->'new_loans', '[]'::jsonb)) l
       where l->>'lender_id' is null
     ) then
    raise exception 'O plano de fechamento diz ter a receber mais do que os acordos com o Lar somam.';
  end if;

  -- Aportes e devoluções do fechamento: valores positivos, para moradores da casa
  if exists (
    select 1
    from (
      select value from jsonb_array_elements(coalesce(p_plan->'contributions', '[]'::jsonb))
      union all
      select value from jsonb_array_elements(coalesce(p_plan->'contribution_refunds', '[]'::jsonb))
    ) c
    where coalesce((c.value->>'amount_cents')::bigint, 0) <= 0
      or not exists (
        select 1 from public.house_members hm
        where hm.house_id = v_house_id and hm.user_id = (c.value->>'member_id')::uuid
      )
  ) then
    raise exception 'O plano de fechamento tem um aporte ou uma devolução inválida.';
  end if;

  -- O que o fechamento diz ter movido nas caixinhas precisa bater com as movimentações
  if coalesce((p_plan->>'surplus_vaulted_cents')::bigint, 0) <> (
       select coalesce(sum((op->>'amount_cents')::bigint), 0)
       from jsonb_array_elements(coalesce(p_plan->'vault_operations', '[]'::jsonb)) op
       where op->>'type' = 'deposit'
     )
     or coalesce((p_plan->>'deficit_covered_cents')::bigint, 0) > (
       select coalesce(sum((op->>'amount_cents')::bigint), 0)
       from jsonb_array_elements(coalesce(p_plan->'vault_operations', '[]'::jsonb)) op
       where op->>'type' = 'withdraw'
     ) then
    raise exception 'O plano de fechamento não bate com as movimentações de caixinha.';
  end if;

  -- Quem saiu da casa com contas neste ciclo (0136) também acerta: basta ter
  -- morado nela.
  -- 1. Caixinhas (sobra do Caixa guardada / cobertura de quem pagou a menos)
  for v_item in select * from jsonb_array_elements(coalesce(p_plan->'vault_operations', '[]'::jsonb))
  loop
    v_amount := (v_item->>'amount_cents')::bigint;
    v_member := coalesce((v_item->>'member_id')::uuid, v_uid);

    select * into v_vault
    from public.savings_vaults
    where id = (v_item->>'vault_id')::uuid and house_id = v_house_id and deleted_at is null
    for update;
    if not found then
      raise exception 'Caixinha não encontrada nesta casa.';
    end if;
    if not exists (
      select 1 from public.house_members
      where house_id = v_house_id and user_id = v_member
    ) then
      raise exception 'Movimentação de caixinha para quem não mora na casa.';
    end if;

    if v_item->>'type' = 'deposit' then
      update public.savings_vaults
      set current_balance_cents = current_balance_cents + v_amount
      where id = v_vault.id;
    elsif v_item->>'type' = 'withdraw' then
      if v_vault.current_balance_cents < v_amount then
        raise exception 'Saldo insuficiente na caixinha "%".', v_vault.name;
      end if;
      update public.savings_vaults
      set current_balance_cents = current_balance_cents - v_amount
      where id = v_vault.id;
    else
      raise exception 'Tipo de movimentação de caixinha inválido.';
    end if;

    insert into public.savings_transactions (vault_id, house_id, member_id, amount_cents, type, description)
    values (v_vault.id, v_house_id, v_member, v_amount, v_item->>'type', v_item->>'description');
  end loop;

  -- 2. Aportes compensatórios no Caixa da Casa
  for v_item in select * from jsonb_array_elements(coalesce(p_plan->'contributions', '[]'::jsonb))
  loop
    v_member := (v_item->>'member_id')::uuid;
    if not exists (
      select 1 from public.house_members
      where house_id = v_house_id and user_id = v_member
    ) then
      raise exception 'Aporte para quem não mora na casa.';
    end if;

    insert into public.contributions (house_id, member_id, amount_cents, cycle_start_date, notes, created_by)
    values (v_house_id, v_member, (v_item->>'amount_cents')::bigint, v_cycle, 'Aporte do fechamento do ciclo', v_uid);
  end loop;

  -- Quem já tinha aportado mais do que deve recebe a diferença de volta do Caixa:
  -- fica registrada como aporte negativo no ciclo
  for v_item in select * from jsonb_array_elements(coalesce(p_plan->'contribution_refunds', '[]'::jsonb))
  loop
    insert into public.contributions (house_id, member_id, amount_cents, cycle_start_date, notes, created_by)
    values (v_house_id, (v_item->>'member_id')::uuid, -((v_item->>'amount_cents')::bigint), v_cycle,
            'Devolução de aporte no fechamento do ciclo', v_uid);
  end loop;

  -- 3. Baixa das contas pendentes do ciclo
  update public.house_expenses
  set status = 'paid',
      paid_at = coalesce((p_plan->>'expenses_paid_at')::timestamptz, now())
  where house_id = v_house_id
    and status = 'pending'
    and deleted_at is null
    and id in (
      select value::uuid
      from jsonb_array_elements_text(coalesce(p_plan->'expense_ids', '[]'::jsonb))
    );

  -- Despesas que entram neste acerto: se o ciclo for reaberto, quem pagou do
  -- bolso não é reembolsado de novo por elas
  update public.house_expenses
  set settled_at = now()
  where house_id = v_house_id
    and deleted_at is null
    and settled_at is null
    and id in (
      select value::uuid
      from jsonb_array_elements_text(coalesce(p_plan->'settled_expense_ids', '[]'::jsonb))
    );

  -- Congela o rateio: despesas que usaram o padrão da casa passam a carregar os
  -- percentuais deste fechamento. Mudar o padrão ou entrar um morador novo depois
  -- não altera o que já foi acertado.
  for v_item in select * from jsonb_array_elements(coalesce(p_plan->'split_snapshots', '[]'::jsonb))
  loop
    if exists (
      select 1 from public.house_expenses e
      where e.id = (v_item->>'expense_id')::uuid and e.house_id = v_house_id
    ) and not exists (
      select 1 from public.split_rules s
      where s.expense_id = (v_item->>'expense_id')::uuid
    ) then
      insert into public.split_rules (expense_id, member_id, percentage_basis_points, calculated_cents)
      select
        (v_item->>'expense_id')::uuid,
        (rule->>'member_id')::uuid,
        (rule->>'percentage_basis_points')::integer,
        (rule->>'calculated_cents')::bigint
      from jsonb_array_elements(coalesce(v_item->'rules', '[]'::jsonb)) as rule;
    end if;
  end loop;

  -- 4. Parcelas P2P cobradas neste fechamento (antes de criar os acordos novos,
  --    que só começam a vencer nos próximos ciclos)
  for v_item in select * from jsonb_array_elements(coalesce(p_plan->'installment_payments', '[]'::jsonb))
  loop
    if not exists (
      select 1
      from public.p2p_installments i
      join public.p2p_loans l on l.id = i.loan_id
      where i.id = (v_item->>'installment_id')::uuid and l.house_id = v_house_id
    ) then
      raise exception 'Parcela não pertence a esta casa.';
    end if;

    perform public.apply_p2p_installment_payment(
      (v_item->>'installment_id')::uuid,
      (v_item->>'amount_cents')::bigint,
      null,
      'Fechamento do ciclo'
    );

    -- Parcela de acordo com o Lar: o dinheiro entra no Caixa neste ciclo
    if exists (
      select 1
      from public.p2p_installments i
      join public.p2p_loans l on l.id = i.loan_id
      where i.id = (v_item->>'installment_id')::uuid and l.lender_is_house
        -- Reposição de caixinha volta para a caixinha, não para o Caixa
        and public.p2p_loan_repay_vault(l.id) is null
    ) then
      v_house_received := v_house_received + (v_item->>'amount_cents')::bigint;
    end if;
  end loop;

  -- 5. Acordos P2P do saldo que ficou em aberto
  for v_item in select * from jsonb_array_elements(coalesce(p_plan->'new_loans', '[]'::jsonb))
  loop
    v_lender := (v_item->>'lender_id')::uuid;
    v_member := (v_item->>'borrower_id')::uuid;

    if not exists (
      select 1 from public.house_members
      where house_id = v_house_id and user_id = v_member
    ) or (
      v_lender is not null and not exists (
        select 1 from public.house_members
        where house_id = v_house_id and user_id = v_lender
      )
    ) then
      raise exception 'Acordo envolvendo quem não mora na casa.';
    end if;

    insert into public.p2p_loans (
      house_id, lender_id, lender_is_house, borrower_id, title, description,
      total_amount_cents, installments_count, repayment_mode, status, created_by,
      repay_to_vault_id
    ) values (
      v_house_id,
      v_lender,
      v_lender is null,
      v_member,
      v_item->>'title',
      v_item->>'description',
      (v_item->>'total_amount_cents')::bigint,
      greatest(jsonb_array_length(coalesce(v_item->'installments', '[]'::jsonb)), 1),
      coalesce(v_item->>'repayment_mode', 'installments'),
      'active',
      v_uid,
      -- Só acordo com o Lar pode devolver a uma caixinha, e só a uma desta casa
      case when v_lender is null then (
        select v.id from public.savings_vaults v
        where v.id = (v_item->>'repay_to_vault_id')::uuid
          and v.house_id = v_house_id
          and v.deleted_at is null
      ) end
    ) returning id into v_loan_id;

    for v_sub in select * from jsonb_array_elements(coalesce(v_item->'installments', '[]'::jsonb))
    loop
      insert into public.p2p_installments (loan_id, installment_number, amount_cents, paid_cents, due_date, status)
      values (
        v_loan_id,
        (v_sub->>'number')::integer,
        (v_sub->>'amount_cents')::bigint,
        0,
        (v_sub->>'due_date')::date,
        'pending'
      );
    end loop;
  end loop;

  -- 6. Registro do fechamento e do Super Pix
  insert into public.settlements (
    house_id, cycle_start_date, status,
    total_expenses_cents, total_contributions_cents, total_cleared_p2p_cents,
    surplus_vaulted_cents, deficit_covered_cents,
    surplus_rolled_cents, surplus_refunded_cents,
    house_receivable_cents, house_forgiven_cents, house_loans_received_cents,
    cycle_end_date,
    settled_at, settled_by
  ) values (
    v_house_id, v_cycle, 'confirmed',
    coalesce((p_plan->>'total_expenses_cents')::bigint, 0),
    coalesce((p_plan->>'total_contributions_cents')::bigint, 0),
    coalesce((p_plan->>'total_cleared_p2p_cents')::bigint, 0),
    coalesce((p_plan->>'surplus_vaulted_cents')::bigint, 0),
    coalesce((p_plan->>'deficit_covered_cents')::bigint, 0),
    coalesce((p_plan->>'surplus_rolled_cents')::bigint, 0),
    coalesce((p_plan->>'surplus_refunded_cents')::bigint, 0),
    coalesce((p_plan->>'house_receivable_cents')::bigint, 0),
    coalesce((p_plan->>'house_forgiven_cents')::bigint, 0),
    v_house_received,
    v_cycle_end,
    now(), v_uid
  )
  on conflict (house_id, cycle_start_date) do update
    set status = 'confirmed',
        total_expenses_cents = excluded.total_expenses_cents,
        total_contributions_cents = excluded.total_contributions_cents,
        total_cleared_p2p_cents = excluded.total_cleared_p2p_cents,
        -- Ciclo reaberto: soma ao que o fechamento anterior já movimentou nas caixinhas
        surplus_vaulted_cents = public.settlements.surplus_vaulted_cents + excluded.surplus_vaulted_cents,
        deficit_covered_cents = public.settlements.deficit_covered_cents + excluded.deficit_covered_cents,
        surplus_rolled_cents = public.settlements.surplus_rolled_cents + excluded.surplus_rolled_cents,
        surplus_refunded_cents = public.settlements.surplus_refunded_cents + excluded.surplus_refunded_cents,
        house_receivable_cents = public.settlements.house_receivable_cents + excluded.house_receivable_cents,
        house_forgiven_cents = public.settlements.house_forgiven_cents + excluded.house_forgiven_cents,
        house_loans_received_cents = public.settlements.house_loans_received_cents + excluded.house_loans_received_cents,
        cycle_end_date = coalesce(excluded.cycle_end_date, public.settlements.cycle_end_date),
        settled_at = excluded.settled_at,
        settled_by = excluded.settled_by
  returning id into v_settlement_id;

  -- As transferências de um fechamento anterior (ciclo reaberto) ficam no histórico;
  -- as novas são somadas a elas.
  for v_item in select * from jsonb_array_elements(coalesce(p_plan->'transfers', '[]'::jsonb))
  loop
    insert into public.settlement_transfers (settlement_id, from_member_id, to_member_id, amount_cents, status, paid_at)
    values (
      v_settlement_id,
      (v_item->>'from_member_id')::uuid,
      (v_item->>'to_member_id')::uuid,
      (v_item->>'amount_cents')::bigint,
      'confirmed',
      now()
    );
  end loop;

  return v_settlement_id;
end;
$$;

-- 9. Cota diária de IA ---------------------------------------------------------

-- Conta e reserva de uma vez: dois pedidos ao mesmo tempo não passam do limite.
-- Devolve o id do uso reservado, ou nulo quando a cota do dia acabou. O dia é o
-- de Brasília; tentativa recusada e leitura que falhou não gastam a cota.
create or replace function public.reserve_ai_usage(
  p_house_id uuid,
  p_member_id uuid,
  p_feature text,
  p_model text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit integer := public.plan_limit(public.house_plan(p_house_id), 'ai_reads_per_day');
  v_day_start timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  v_id uuid;
begin
  perform pg_advisory_xact_lock(hashtextextended('ai-quota:' || p_house_id::text, 0));
  if v_limit is not null and (
    select count(*) from public.ai_usage a
    where a.house_id = p_house_id and a.status = 'success'
      and a.key_source = 'app' and a.created_at >= v_day_start
  ) >= v_limit then
    return null;
  end if;
  insert into public.ai_usage (house_id, member_id, feature, model, status, key_source)
  values (p_house_id, p_member_id, p_feature, p_model, 'success', 'app')
  returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function public.reserve_ai_usage(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.reserve_ai_usage(uuid, uuid, text, text) to service_role;

notify pgrst, 'reload schema';

-- Sobras de produção: versão antiga do resumo semanal (trocada na 0099) e
-- funções de gatilho que o visitante sem login conseguia chamar
drop function if exists public.notification_sched_weekly(uuid, date);
revoke execute on function public.guard_savings_vault_quota() from public, anon, authenticated;
revoke execute on function public.notifications_member_alert_gate() from public, anon, authenticated;
