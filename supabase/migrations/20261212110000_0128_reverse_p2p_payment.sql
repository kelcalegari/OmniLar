-- ==============================================================================
-- 0128: Estornar pagamento de empréstimo
-- Descrição:
--   O ledger (payments e payment_allocations) é imutável: um pagamento lançado
--   errado não pode ser apagado. O estorno é um registro próprio, ligado ao
--   pagamento, que desfaz o efeito dele:
--   - a parcela volta a ficar em aberto (e entra de novo no fechamento);
--   - o empréstimo quitado volta a ficar ativo;
--   - o que tinha ido para uma Caixinha sai dela;
--   - house_loans_repaid_to_cycle e a baixa pelo aporte (0127) deixam de
--     contar o pagamento estornado.
--   Só em ciclo aberto (o dia do pagamento não pode estar num ciclo fechado),
--   nunca o pagamento gravado pelo Fechamento do Ciclo, e só por quem pagou,
--   quem lançou ou quem administra a casa.
-- ==============================================================================

create table if not exists public.payment_reversals (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null unique references public.payments(id) on delete cascade,
  house_id uuid not null references public.houses(id) on delete cascade,
  reversed_by uuid not null references auth.users(id),
  reason text,
  created_at timestamptz not null default now()
);

create index if not exists idx_payment_reversals_house on public.payment_reversals (house_id);

alter table public.payment_reversals enable row level security;

drop policy if exists payment_reversals_select_member on public.payment_reversals;
create policy payment_reversals_select_member on public.payment_reversals for select
  using (public.is_house_member(house_id));

-- Só a RPC grava estornos
revoke insert, update, delete on public.payment_reversals from anon, authenticated;
grant select on public.payment_reversals to authenticated;

create or replace function public.reverse_p2p_payment(p_payment_id uuid, p_reason text default null)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_payment public.payments%rowtype;
  v_alloc record;
  v_loan public.p2p_loans%rowtype;
  v_installment public.p2p_installments%rowtype;
  v_day date;
  v_vault record;
  v_count integer := 0;
begin
  select * into v_payment from public.payments where id = p_payment_id for update;
  if not found or v_payment.type <> 'p2p_installment' then
    raise exception 'Pagamento de empréstimo não encontrado.';
  end if;

  if not public.is_house_member(v_payment.house_id) then
    raise exception 'Acesso negado: você não é membro desta casa';
  end if;

  if auth.uid() is distinct from v_payment.payer_id
     and auth.uid() is distinct from v_payment.created_by
     and not public.is_house_admin(v_payment.house_id) then
    raise exception 'Só quem pagou, quem lançou ou quem administra a casa pode estornar.';
  end if;

  if exists (select 1 from public.payment_reversals r where r.payment_id = p_payment_id) then
    raise exception 'Este pagamento já foi estornado.';
  end if;

  if v_payment.notes = 'Fechamento do ciclo' then
    raise exception 'Pagamento do Fechamento do Ciclo não é estornado aqui: reabra o ciclo.';
  end if;

  select (v_payment.created_at at time zone coalesce(h.timezone, 'America/Sao_Paulo'))::date
    into v_day
  from public.houses h where h.id = v_payment.house_id;

  if public.is_date_in_closed_cycle(v_payment.house_id, v_day) then
    raise exception 'O ciclo deste pagamento já foi fechado. Reabra o ciclo para estornar.';
  end if;

  for v_alloc in
    select pa.installment_id, pa.allocated_cents
    from public.payment_allocations pa
    where pa.payment_id = p_payment_id and pa.installment_id is not null
  loop
    select * into v_installment from public.p2p_installments where id = v_alloc.installment_id for update;
    select * into v_loan from public.p2p_loans where id = v_installment.loan_id for update;

    -- Parcela renegociada ou perdoada depois do pagamento: o estorno não volta
    if v_installment.status not in ('paid', 'partial') then
      raise exception 'A parcela de "%" mudou depois do pagamento (renegociada ou perdoada) e não pode ser estornada.', v_loan.title;
    end if;

    update public.p2p_installments
    set
      paid_cents = greatest(0, paid_cents - v_alloc.allocated_cents),
      status = case when paid_cents - v_alloc.allocated_cents > 0 then 'partial' else 'pending' end,
      paid_at = case when paid_cents - v_alloc.allocated_cents > 0 then paid_at else null end
    where id = v_installment.id;

    if v_loan.status = 'completed' then
      update public.p2p_loans set status = 'active' where id = v_loan.id;
    end if;

    -- O pagamento caiu numa Caixinha (gatilho de 0037/0088, gravado na mesma
    -- transação): sai dela
    select st.vault_id, st.member_id into v_vault
    from public.savings_transactions st
    where st.house_id = v_payment.house_id
      and st.created_at = v_payment.created_at
      and st.type = 'deposit'
      and st.amount_cents = v_alloc.allocated_cents
      and st.description = 'Pagamento de acordo com o Lar: ' || v_loan.title
    limit 1;

    if found then
      update public.savings_vaults
      set current_balance_cents = current_balance_cents - v_alloc.allocated_cents
      where id = v_vault.vault_id;

      insert into public.savings_transactions (vault_id, house_id, member_id, amount_cents, type, description)
      values (
        v_vault.vault_id, v_payment.house_id, v_loan.borrower_id, v_alloc.allocated_cents, 'withdraw',
        'Estorno de pagamento: ' || v_loan.title
      );
    end if;

    v_count := v_count + 1;
  end loop;

  if v_count = 0 then
    raise exception 'Este pagamento não tem parcelas para estornar.';
  end if;

  insert into public.payment_reversals (payment_id, house_id, reversed_by, reason)
  values (p_payment_id, v_payment.house_id, auth.uid(), nullif(trim(p_reason), ''));

  return v_count;
end;
$$;
revoke execute on function public.reverse_p2p_payment(uuid, text) from public, anon;
grant execute on function public.reverse_p2p_payment(uuid, text) to authenticated;

-- Pagamento estornado não voltou ao Caixa
create or replace function public.house_loans_repaid_to_cycle(p_house_id uuid, p_start date, p_end date)
returns bigint
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(sum(pa.allocated_cents), 0)::bigint
  from public.payment_allocations pa
  join public.payments p on p.id = pa.payment_id
  join public.p2p_installments i on i.id = pa.installment_id
  join public.p2p_loans l on l.id = i.loan_id
  join public.houses h on h.id = l.house_id
  where public.is_house_member(p_house_id)
    and l.house_id = p_house_id
    and l.lender_is_house
    and l.house_funding = 'cycle'
    and l.status <> 'cancelled'
    and (p.created_at at time zone coalesce(h.timezone, 'America/Sao_Paulo'))::date
        between p_start and p_end
    and p.type = 'p2p_installment'
    and p.notes is distinct from 'Fechamento do ciclo'
    -- Paga com o aporte do ciclo (0127): o dinheiro já está nos aportes
    and p.contribution_cycle_start is null
    -- Estornado (0128)
    and not exists (select 1 from public.payment_reversals r where r.payment_id = p.id)
    -- Pago para uma Caixinha antes da 0088: voltou como retirada para o ciclo
    and not exists (
      select 1 from public.savings_transactions st
      where st.house_id = p.house_id and st.created_at = p.created_at
        and st.type = 'deposit' and st.amount_cents = pa.allocated_cents
    );
$$;
revoke execute on function public.house_loans_repaid_to_cycle(uuid, date, date) from public, anon;
grant execute on function public.house_loans_repaid_to_cycle(uuid, date, date) to authenticated, service_role;

-- A trava do aporte na baixa pelo aporte (0127) não conta o que foi estornado
create or replace function public.contribution_used_for_loans(p_house_id uuid, p_member_id uuid, p_cycle_start date)
returns bigint
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(sum(p.amount_cents), 0)::bigint
  from public.payments p
  where p.house_id = p_house_id
    and p.payer_id = p_member_id
    and p.contribution_cycle_start = p_cycle_start
    and not exists (select 1 from public.payment_reversals r where r.payment_id = p.id);
$$;
revoke execute on function public.contribution_used_for_loans(uuid, uuid, date) from public, anon, authenticated;

notify pgrst, 'reload schema';
