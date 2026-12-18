-- ==============================================================================
-- 0130: Conferir a fatura fechada com a prévia
-- Descrição:
--   A mesma fatura do cartão costuma ser importada duas vezes: a prévia (texto
--   do app do banco, às vezes com valor lido errado) e depois a fatura
--   fechada. A conferência no app mostra o que a prévia lançou e a fatura
--   fechada já trouxe (ou não tem), e esta função tira as cópias da prévia
--   de uma vez:
--   - despesa da Casa criada pela prévia: excluída (delete_house_expense,
--     que recusa a já acertada num fechamento ou de ciclo fechado);
--   - compra que virou empréstimo: o valor sai do empréstimo; se não sobra
--     nada, ele é cancelado. Recusa empréstimo com pagamento, parcelado ou
--     renegociado, do Caixa de um ciclo já fechado, e o de Caixinha que
--     sobraria com valor (esse só sai inteiro);
--   - a linha fica marcada como substituída (superseded_at) e deixa de contar
--     na fatura inteira e nas compras do empréstimo.
--   Só linhas que a importação criou e só de uma importação que tem outra
--   mais nova da mesma fatura (ou seja, de uma prévia). Quem pode: morador
--   da casa; no empréstimo, quem emprestou, quem lançou ou quem administra.
--
--   Para saber o que a fatura fechada tem, confirm_import passa a gravar
--   também as compras que ela deixou de lançar por já terem vindo na prévia
--   (already_imported). Sem isso, a compra que a prévia lançou e a fatura
--   fechada reconheceu pareceria "só na prévia". Essas linhas não contam em
--   lines_count nem na fatura inteira. O lote marca records_already_imported
--   (o app antigo não manda, e o lote dele fica como antes).
-- ==============================================================================

alter table public.import_lines
  add column if not exists superseded_at timestamptz,
  add column if not exists superseded_by uuid references auth.users(id) on delete set null;

alter table public.import_lines
  add column if not exists already_imported boolean not null default false;

-- A importação gravou as compras já importadas (app com esta versão). Nas
-- anteriores, a falta de uma compra na fatura fechada não quer dizer nada.
alter table public.import_batches
  add column if not exists records_already_imported boolean not null default false;

-- confirm_import (0116) com already_imported
create or replace function public.confirm_import(p_import jsonb)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_batch jsonb := p_import->'batch';
  v_house_id uuid := (p_import->'batch'->>'house_id')::uuid;
  v_batch_id uuid := coalesce((p_import->'batch'->>'id')::uuid, gen_random_uuid());
  v_item jsonb;
  v_expense_id uuid;
  v_previous jsonb := '[]'::jsonb;
  v_old jsonb;
begin
  if v_house_id is null or not public.is_house_member(v_house_id) then
    raise exception 'Acesso negado: você não é membro desta casa.';
  end if;

  -- O lote vem antes: o plano de parcelamento aponta para a importação que o criou
  insert into public.import_batches (
    id, house_id, source_type, account_name, payment_method_id, file_name, invoice_due_date,
    payer_id, total_cents, lines_count, is_reconciled, status, created_by, replaced_forecast_ids,
    records_already_imported
  ) values (
    v_batch_id,
    v_house_id,
    v_batch->>'source_type',
    v_batch->>'account_name',
    (v_batch->>'payment_method_id')::uuid,
    v_batch->>'file_name',
    (v_batch->>'invoice_due_date')::date,
    (v_batch->>'payer_id')::uuid,
    coalesce((v_batch->>'total_cents')::bigint, 0),
    (select count(*) from jsonb_array_elements(coalesce(p_import->'lines', '[]'::jsonb)) as l
      where not coalesce((l->>'already_imported')::boolean, false)),
    true,
    'confirmed',
    auth.uid(),
    coalesce(
      array(
        select (value #>> '{}')::uuid
        from jsonb_array_elements(coalesce(p_import->'forecast_deletions', '[]'::jsonb))
      ),
      '{}'::uuid[]
    ),
    coalesce((v_batch->>'records_already_imported')::boolean, false)
  );

  -- Planos novos nascem; nos que já existiam só muda o que a casa decidiu
  for v_item in select * from jsonb_array_elements(coalesce(p_import->'installment_plans', '[]'::jsonb)) loop
    select jsonb_build_object(
      'id', id, 'destination', destination, 'category_id', category_id,
      'assigned_member_id', assigned_member_id, 'status', status
    ) into v_old
    from public.installment_plans
    where id = (v_item->>'id')::uuid and house_id = v_house_id;
    if v_old is not null then
      v_previous := v_previous || jsonb_build_array(v_old);
    end if;

    insert into public.installment_plans (
      id, house_id, payment_method_id, merchant_key, title, installments_total,
      installment_cents, anchor_number, anchor_line_date, anchor_due_date, destination,
      category_id, assigned_member_id, created_batch_id, status
    ) values (
      (v_item->>'id')::uuid,
      v_house_id,
      (v_item->>'payment_method_id')::uuid,
      v_item->>'merchant_key',
      v_item->>'title',
      (v_item->>'installments_total')::integer,
      (v_item->>'installment_cents')::bigint,
      (v_item->>'anchor_number')::integer,
      (v_item->>'anchor_line_date')::date,
      (v_item->>'anchor_due_date')::date,
      coalesce(v_item->>'destination', 'house'),
      (v_item->>'category_id')::uuid,
      (v_item->>'assigned_member_id')::uuid,
      v_batch_id,
      coalesce(v_item->>'status', 'active')
    )
    on conflict (id) do update
      set destination = excluded.destination,
          category_id = excluded.category_id,
          assigned_member_id = excluded.assigned_member_id,
          status = excluded.status,
          updated_at = now()
      where public.installment_plans.house_id = v_house_id;
  end loop;

  update public.import_batches set previous_plan_states = v_previous where id = v_batch_id;

  for v_item in select * from jsonb_array_elements(coalesce(p_import->'expenses', '[]'::jsonb)) loop
    if (v_item->>'house_id')::uuid is distinct from v_house_id then
      raise exception 'A importação tem uma despesa de outra casa.';
    end if;
    perform public.create_house_expense(v_item);
  end loop;

  -- Os empréstimos daqui contam como vindos da importação (aceite por origem)
  perform set_config('omnilar.loan_origin', 'import', true);
  for v_item in select * from jsonb_array_elements(coalesce(p_import->'loans', '[]'::jsonb)) loop
    if (v_item->>'house_id')::uuid is distinct from v_house_id then
      raise exception 'A importação tem um empréstimo de outra casa.';
    end if;
    perform public.create_p2p_loan(v_item);
  end loop;
  perform set_config('omnilar.loan_origin', '', true);

  -- Despesa que já existia e a fatura corrige (valor real, cartão, vencimento)
  for v_item in select * from jsonb_array_elements(coalesce(p_import->'expense_updates', '[]'::jsonb)) loop
    update public.house_expenses
    set amount_cents = coalesce((v_item->>'amount_cents')::bigint, amount_cents),
        payment_method_id = coalesce((v_item->>'payment_method_id')::uuid, payment_method_id),
        paid_by_id = coalesce((v_item->>'paid_by_id')::uuid, paid_by_id),
        paid_out_of_pocket = coalesce((v_item->>'paid_out_of_pocket')::boolean, paid_out_of_pocket),
        due_date = coalesce((v_item->>'due_date')::date, due_date)
    where id = (v_item->>'id')::uuid and house_id = v_house_id;

    if not found then
      raise exception 'Uma despesa que a importação ia corrigir não existe mais. Abra a importação de novo.';
    end if;

    -- Valor novo: o rateio gravado é recalculado pelo app
    if jsonb_typeof(v_item->'split_rules') = 'array' then
      delete from public.split_rules where expense_id = (v_item->>'id')::uuid;
      insert into public.split_rules (
        expense_id, member_id, percentage_basis_points, fixed_amount_cents, calculated_cents
      )
      select
        (v_item->>'id')::uuid,
        (rule->>'member_id')::uuid,
        (rule->>'percentage_basis_points')::integer,
        (rule->>'fixed_amount_cents')::bigint,
        (rule->>'calculated_cents')::bigint
      from jsonb_array_elements(v_item->'split_rules') as rule;
    end if;
  end loop;

  -- Prevista que a fatura trouxe com outro destino, quitou ou cancelou:
  -- deixa de ser despesa da casa
  for v_expense_id in
    select (value #>> '{}')::uuid
    from jsonb_array_elements(coalesce(p_import->'forecast_deletions', '[]'::jsonb))
  loop
    if not exists (
      select 1 from public.house_expenses
      where id = v_expense_id and house_id = v_house_id and is_forecast and deleted_at is null
    ) then
      raise exception 'Uma parcela prevista que a importação ia substituir não existe mais. Abra a importação de novo.';
    end if;
    perform public.delete_house_expense(v_expense_id, 'thisInstanceOnly');
  end loop;

  -- Cada despesa de parcela aponta para o plano; a confirmada deixa de ser prevista
  begin
    for v_item in select * from jsonb_array_elements(coalesce(p_import->'installment_links', '[]'::jsonb)) loop
      update public.house_expenses
      set installment_plan_id = (v_item->>'plan_id')::uuid,
          installment_number = (v_item->>'number')::integer,
          is_forecast = coalesce((v_item->>'is_forecast')::boolean, false)
      where id = (v_item->>'expense_id')::uuid and house_id = v_house_id and deleted_at is null;

      if not found then
        raise exception 'Uma parcela que a importação ia confirmar não existe mais. Abra a importação de novo.';
      end if;
    end loop;
  exception when unique_violation then
    raise exception 'Uma parcela desta fatura já está lançada no app. Abra a importação de novo.';
  end;

  insert into public.import_lines (
    batch_id, house_id, line_date, description, amount_cents, kind, external_id, signature,
    title, split_destination, category_id, assigned_member_id, decision, expense_id, loan_id,
    installment_plan_id, installment_number, is_confirmed, already_imported
  )
  select
    v_batch_id,
    v_house_id,
    (line->>'line_date')::date,
    line->>'description',
    (line->>'amount_cents')::bigint,
    coalesce(line->>'kind', 'purchase'),
    line->>'external_id',
    line->>'signature',
    line->>'title',
    coalesce(line->>'split_destination', 'ignored'),
    (line->>'category_id')::uuid,
    (line->>'assigned_member_id')::uuid,
    coalesce(line->>'decision', 'ignored'),
    (line->>'expense_id')::uuid,
    (line->>'loan_id')::uuid,
    (line->>'installment_plan_id')::uuid,
    (line->>'installment_number')::integer,
    true,
    coalesce((line->>'already_imported')::boolean, false)
  from jsonb_array_elements(coalesce(p_import->'lines', '[]'::jsonb)) as line;

  return v_batch_id;
end;
$$;

revoke execute on function public.confirm_import(jsonb) from public, anon;
grant execute on function public.confirm_import(jsonb) to authenticated;

create or replace function public.resolve_invoice_divergences(p_line_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line record;
  v_loan public.p2p_loans%rowtype;
  v_installments integer;
  v_resolved integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta para conferir a fatura.';
  end if;

  for v_line in
    select l.id, l.house_id, l.batch_id, l.decision, l.expense_id, l.loan_id,
           l.amount_cents, l.superseded_at, l.description,
           b.status as batch_status, b.payment_method_id, b.invoice_due_date, b.created_at as batch_created_at
    from public.import_lines l
    join public.import_batches b on b.id = l.batch_id
    where l.id = any(coalesce(p_line_ids, '{}'::uuid[]))
    order by l.id
    for update of l
  loop
    if not public.is_house_member(v_line.house_id) then
      raise exception 'Você não faz parte desta casa.';
    end if;
    if v_line.superseded_at is not null then
      continue;
    end if;
    if v_line.batch_status <> 'confirmed' then
      raise exception 'A importação de "%" foi desfeita.', v_line.description;
    end if;
    if v_line.decision <> 'created' then
      raise exception 'Só sai o que a prévia lançou: "%" ligou a um lançamento que já existia.', v_line.description;
    end if;
    if v_line.invoice_due_date is null or not exists (
      select 1 from public.import_batches nb
      where nb.house_id = v_line.house_id
        and nb.payment_method_id is not distinct from v_line.payment_method_id
        and nb.invoice_due_date = v_line.invoice_due_date
        and nb.status = 'confirmed'
        and nb.created_at > v_line.batch_created_at
    ) then
      raise exception '"%" não é de uma prévia: não há importação mais nova da mesma fatura.', v_line.description;
    end if;

    if v_line.expense_id is not null then
      if exists (
        select 1 from public.house_expenses
        where id = v_line.expense_id and deleted_at is null
      ) then
        -- A mensagem de despesa acertada ou de ciclo fechado vem da função
        perform public.delete_house_expense(v_line.expense_id, 'thisInstanceOnly');
      end if;
    elsif v_line.loan_id is not null then
      select * into v_loan from public.p2p_loans where id = v_line.loan_id for update;
      if found and v_loan.status <> 'cancelled' then
        if not (v_loan.lender_id = auth.uid() or v_loan.created_by = auth.uid()
                or public.is_house_admin(v_loan.house_id)) then
          raise exception 'Só quem emprestou, quem lançou ou quem administra a casa muda o empréstimo "%".', v_loan.title;
        end if;
        if exists (
          select 1 from public.p2p_installments
          where loan_id = v_loan.id and paid_cents > 0
        ) then
          raise exception 'O empréstimo "%" já teve pagamento. Estorne o pagamento antes de tirar a compra dele.', v_loan.title;
        end if;
        select count(*) into v_installments from public.p2p_installments where loan_id = v_loan.id;
        if v_loan.status <> 'active' or v_installments <> 1 then
          raise exception 'O empréstimo "%" foi parcelado ou renegociado. Ajuste o valor dele à mão.', v_loan.title;
        end if;
        if v_loan.house_funding = 'cycle' and v_loan.funded_on is not null
           and public.house_date_is_closed(v_loan.house_id, v_loan.funded_on) then
          raise exception 'O empréstimo "%" saiu do Caixa de um ciclo já fechado. Reabra o ciclo no Fechamento para mudar o valor.', v_loan.title;
        end if;

        if v_loan.total_amount_cents <= v_line.amount_cents then
          -- O trigger de Caixinha devolve o que estava em aberto
          update public.p2p_loans set status = 'cancelled' where id = v_loan.id;
        elsif v_loan.house_funding = 'vault' then
          raise exception 'O empréstimo "%" saiu de uma Caixinha e só pode ser cancelado inteiro.', v_loan.title;
        else
          update public.p2p_loans
          set total_amount_cents = total_amount_cents - v_line.amount_cents
          where id = v_loan.id;
          update public.p2p_installments
          set amount_cents = amount_cents - v_line.amount_cents
          where loan_id = v_loan.id;
        end if;
      end if;
    end if;

    update public.import_lines
    set superseded_at = now(), superseded_by = auth.uid()
    where id = v_line.id;
    v_resolved := v_resolved + 1;
  end loop;

  return v_resolved;
end;
$$;

revoke execute on function public.resolve_invoice_divergences(uuid[]) from public, anon;
grant execute on function public.resolve_invoice_divergences(uuid[]) to authenticated;

notify pgrst, 'reload schema';
