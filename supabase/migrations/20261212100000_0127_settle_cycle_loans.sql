-- ==============================================================================
-- 0127: Baixar empréstimos do ciclo antes do fechamento
-- Descrição:
--   A tela de Empréstimos P2P ganha "Baixar empréstimos do ciclo": quita de uma
--   vez as parcelas que o Fechamento do Ciclo cobraria (vencidas até o fim do
--   ciclo, sem os empréstimos sem data, fora do ciclo ou aguardando aceite ou
--   aprovação). O dinheiro vem de um de dois lugares:
--   - Pix à parte: pagamento comum, como o "Antecipar" de hoje.
--   - Já veio no aporte: o morador já mandou o valor junto com o aporte do
--     ciclo. O pagamento guarda o ciclo do aporte em
--     payments.contribution_cycle_start. Não é dinheiro novo no Caixa, então
--     não entra em house_loans_repaid_to_cycle; o fechamento desconta esse valor
--     do aporte do morador (o app faz a conta).
--   1. payments.contribution_cycle_start (null = dinheiro novo).
--   2. settle_cycle_loans: baixa em lote, numa transação só.
--   3. house_loans_repaid_to_cycle deixa de fora a baixa pelo aporte.
-- ==============================================================================

alter table public.payments
  add column if not exists contribution_cycle_start date;

comment on column public.payments.contribution_cycle_start is
  'Baixa de empréstimo com o Caixa paga com o aporte deste ciclo (0127). Null = dinheiro novo.';

create index if not exists idx_payments_contribution_cycle
  on public.payments (house_id, contribution_cycle_start)
  where contribution_cycle_start is not null;

-- p_installments: [{ "installment_id": uuid, "amount_cents": int }]
create or replace function public.settle_cycle_loans(
  p_house_id uuid,
  p_cycle_start date,
  p_cycle_end date,
  p_installments jsonb,
  p_from_contribution boolean default false
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item jsonb;
  v_installment public.p2p_installments%rowtype;
  v_loan public.p2p_loans%rowtype;
  v_amount bigint;
  v_payment_id uuid;
  v_count integer := 0;
  v_notes text := case when p_from_contribution then 'Baixa pelo aporte do ciclo' else 'Baixa do ciclo' end;
  v_aporte bigint;
  v_used bigint;
begin
  if not public.is_house_member(p_house_id) then
    raise exception 'Acesso negado: você não é membro desta casa';
  end if;

  if p_cycle_start is null or p_cycle_end is null or p_cycle_end < p_cycle_start then
    raise exception 'Ciclo inválido.';
  end if;

  if exists (
    select 1 from public.settlements s
    where s.house_id = p_house_id
      and s.cycle_start_date = p_cycle_start
      and s.status in ('confirmed', 'completed')
  ) then
    raise exception 'Este ciclo já foi fechado. Reabra o ciclo para baixar empréstimos.';
  end if;

  if jsonb_typeof(p_installments) is distinct from 'array' or jsonb_array_length(p_installments) = 0 then
    raise exception 'Escolha ao menos uma parcela.';
  end if;

  for v_item in select * from jsonb_array_elements(p_installments)
  loop
    v_amount := (v_item->>'amount_cents')::bigint;

    select * into v_installment
    from public.p2p_installments
    where id = (v_item->>'installment_id')::uuid
    for update;
    if not found then
      raise exception 'Parcela não encontrada.';
    end if;

    select * into v_loan from public.p2p_loans where id = v_installment.loan_id for update;
    if not found or v_loan.house_id is distinct from p_house_id then
      raise exception 'Empréstimo não encontrado nesta casa.';
    end if;

    -- Devedor ou credor podem baixar; no Caixa da Casa, também o admin (mesma
    -- regra de pay_p2p_installment)
    if auth.uid() is distinct from v_loan.borrower_id
       and auth.uid() is distinct from v_loan.lender_id
       and not (v_loan.lender_is_house and public.is_house_admin(v_loan.house_id)) then
      raise exception 'Permissão negada para baixar o empréstimo "%".', v_loan.title;
    end if;

    -- Só o que o Fechamento do Ciclo cobraria
    if v_loan.status in ('cancelled', 'completed', 'forgiven')
       or coalesce(v_loan.repayment_mode, 'installments') = 'open_ended'
       or not coalesce(v_loan.settle_in_cycle, true)
       or coalesce(v_loan.awaiting_acceptance, false)
       or coalesce(v_loan.awaiting_approval, false)
       or v_installment.due_date > p_cycle_end then
      raise exception 'O empréstimo "%" não entra no fechamento deste ciclo.', v_loan.title;
    end if;

    if v_installment.status not in ('pending', 'partial') then
      raise exception 'Uma parcela de "%" não está mais em aberto.', v_loan.title;
    end if;

    if v_amount is null or v_amount <= 0 or v_amount > v_installment.amount_cents - v_installment.paid_cents then
      raise exception 'Valor inválido para a parcela de "%".', v_loan.title;
    end if;

    if p_from_contribution then
      -- O aporte está no Caixa: só serve para o que se deve ao próprio Caixa
      if not v_loan.lender_is_house
         or public.p2p_loan_repay_vault(v_loan.id) is not null
         or v_loan.house_funding = 'vault' then
        raise exception 'O empréstimo "%" não pode ser pago com o aporte: só empréstimos com o Caixa do ciclo.', v_loan.title;
      end if;

      -- Nunca mais do que o morador aportou no ciclo (o app limita ao que
      -- passou da meta; aqui é a trava de segurança)
      select coalesce(sum(c.amount_cents), 0) into v_aporte
      from public.contributions c
      where c.house_id = p_house_id
        and c.member_id = v_loan.borrower_id
        and c.cycle_start_date between p_cycle_start and p_cycle_end;

      select coalesce(sum(p.amount_cents), 0) into v_used
      from public.payments p
      where p.house_id = p_house_id
        and p.payer_id = v_loan.borrower_id
        and p.contribution_cycle_start = p_cycle_start;

      if v_used + v_amount > v_aporte then
        raise exception 'O aporte deste ciclo não cobre a baixa de "%".', v_loan.title;
      end if;
    end if;

    -- 1. Ledger imutável (receiver_id null = pagamento para a Casa)
    insert into public.payments (
      house_id, payer_id, receiver_id, amount_cents, type, notes, created_by, contribution_cycle_start
    ) values (
      v_loan.house_id, v_loan.borrower_id, v_loan.lender_id, v_amount, 'p2p_installment', v_notes, auth.uid(),
      case when p_from_contribution then p_cycle_start end
    ) returning id into v_payment_id;

    -- 2. Alocação (o gatilho leva para a Caixinha o que é reposição de Caixinha)
    insert into public.payment_allocations (payment_id, installment_id, allocated_cents)
    values (v_payment_id, v_installment.id, v_amount);

    -- 3. Parcela
    update public.p2p_installments
    set
      paid_cents = paid_cents + v_amount,
      status = case when (paid_cents + v_amount) >= amount_cents then 'paid' else 'partial' end,
      paid_at = now()
    where id = v_installment.id;

    -- 4. Nada mais em aberto: empréstimo quitado
    if not exists (
      select 1 from public.p2p_installments
      where loan_id = v_loan.id and status in ('pending', 'partial')
    ) then
      update public.p2p_loans set status = 'completed' where id = v_loan.id;
    end if;

    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;
revoke execute on function public.settle_cycle_loans(uuid, date, date, jsonb, boolean) from public, anon;
grant execute on function public.settle_cycle_loans(uuid, date, date, jsonb, boolean) to authenticated;

-- A baixa pelo aporte não é dinheiro novo voltando ao Caixa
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
    -- Pago para uma Caixinha antes da 0088: voltou como retirada para o ciclo
    and not exists (
      select 1 from public.savings_transactions st
      where st.house_id = p.house_id and st.created_at = p.created_at
        and st.type = 'deposit' and st.amount_cents = pa.allocated_cents
    );
$$;
revoke execute on function public.house_loans_repaid_to_cycle(uuid, date, date) from public, anon;
grant execute on function public.house_loans_repaid_to_cycle(uuid, date, date) to authenticated, service_role;

notify pgrst, 'reload schema';
