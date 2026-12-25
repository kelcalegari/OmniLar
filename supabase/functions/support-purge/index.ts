// Função support-purge: apaga do Storage os prints de tela vencidos do
// suporte (migration 0129) e os comprovantes de casas excluídas.
//
// É chamada pelo agendador do banco (pg_cron + pg_net, uma vez por dia), sem
// corpo útil: ela mesma pede ao banco a lista do que apagar
// (support_claim_expired_attachments). Por isso roda sem JWT; o pior que uma
// chamada de fora consegue é antecipar uma limpeza que já ia acontecer.
import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.8';
import { purgeOrphanReceipts } from './receipts.ts';

const BUCKET = 'support-attachments';
const RECEIPTS_BUCKET = 'receipts';

serve(async () => {
  const db = createClient(Deno.env.get('SUPABASE_URL') || '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '', {
    auth: { persistSession: false },
  });

  let removed = 0;
  // Até 5 lotes por chamada; o que sobrar sai no dia seguinte
  for (let round = 0; round < 5; round++) {
    const { data, error } = await db.rpc('support_claim_expired_attachments', { p_limit: 500 });
    if (error) {
      console.error('support-purge: claim', error.message);
      return new Response(JSON.stringify({ ok: false, removed }), { status: 500 });
    }
    const paths = ((data ?? []) as unknown[]).map(String).filter(Boolean);
    if (paths.length === 0) break;
    for (let i = 0; i < paths.length; i += 100) {
      const { error: removeError } = await db.storage.from(BUCKET).remove(paths.slice(i, i + 100));
      if (removeError) console.error('support-purge: remove', removeError.message);
      else removed += Math.min(100, paths.length - i);
    }
    if (paths.length < 500) break;
  }

  let receipts = 0;
  try {
    receipts = await purgeOrphanReceipts(db.storage.from(RECEIPTS_BUCKET), async (houseIds) => {
      const { data, error } = await db.from('houses').select('id').in('id', houseIds);
      if (error) throw new Error(error.message);
      return new Set((data ?? []).map((h: { id: string }) => h.id));
    });
  } catch (e) {
    console.error('support-purge: receipts', (e as Error).message);
  }

  return new Response(JSON.stringify({ ok: true, removed, receipts }), { headers: { 'Content-Type': 'application/json' } });
});
