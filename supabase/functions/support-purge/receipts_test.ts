import { assertEquals, assertRejects } from 'https://deno.land/std@0.168.0/testing/asserts.ts';
import { purgeOrphanReceipts, type ReceiptBucket } from './receipts.ts';

const ALIVE = '11111111-1111-4111-8111-111111111111';
const GONE = '22222222-2222-4222-8222-222222222222';

function fakeBucket(files: string[]): ReceiptBucket & { files: string[] } {
  return {
    files,
    list(folder, { limit, offset }) {
      const prefix = folder ? `${folder}/` : '';
      const names = new Map<string, string | null>();
      for (const f of this.files.filter((f) => f.startsWith(prefix))) {
        const [name, ...rest] = f.slice(prefix.length).split('/');
        names.set(name, rest.length > 0 ? null : f);
      }
      const data = [...names].map(([name, id]) => ({ name, id })).slice(offset, offset + limit);
      return Promise.resolve({ data, error: null });
    },
    remove(paths) {
      this.files = this.files.filter((f) => !paths.includes(f));
      return Promise.resolve({ error: null });
    },
  };
}

Deno.test('apaga só os comprovantes de casa que não existe mais', async () => {
  const many = Array.from({ length: 150 }, (_, i) => `${GONE}/despesa/${i}.jpg`);
  const bucket = fakeBucket([`${ALIVE}/despesa/a.jpg`, `${GONE}/solto.pdf`, 'outra-pasta/x.jpg', ...many]);
  const removed = await purgeOrphanReceipts(bucket, (ids) => Promise.resolve(new Set(ids.filter((id) => id === ALIVE))));
  assertEquals(removed, 151);
  assertEquals(bucket.files, [`${ALIVE}/despesa/a.jpg`, 'outra-pasta/x.jpg']);
});

Deno.test('sem conseguir consultar as casas, não apaga nada', async () => {
  const bucket = fakeBucket([`${GONE}/a.jpg`]);
  await assertRejects(() => purgeOrphanReceipts(bucket, () => Promise.reject(new Error('sem banco'))));
  assertEquals(bucket.files, [`${GONE}/a.jpg`]);
});
