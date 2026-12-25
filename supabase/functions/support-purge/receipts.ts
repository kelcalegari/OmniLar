/**
 * Comprovantes de casas que não existem mais. A exclusão da casa (ou da conta
 * do último morador) apaga as linhas, mas o banco não apaga arquivo do Storage:
 * a pasta `<id da casa>/` ficaria guardada para sempre no bucket.
 */

const PAGE = 100;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Pedaço do Storage que a limpeza usa. */
export interface ReceiptBucket {
  list(folder: string, options: { limit: number; offset: number }): Promise<{
    data: { name: string; id: string | null }[] | null;
    error: { message: string } | null;
  }>;
  remove(paths: string[]): Promise<{ error: { message: string } | null }>;
}

async function listAll(bucket: ReceiptBucket, folder: string): Promise<{ name: string; id: string | null }[]> {
  const entries: { name: string; id: string | null }[] = [];
  for (let offset = 0; ; offset += PAGE) {
    const { data, error } = await bucket.list(folder, { limit: PAGE, offset });
    if (error) throw new Error(error.message);
    entries.push(...(data ?? []));
    if ((data ?? []).length < PAGE) return entries;
  }
}

async function filesIn(bucket: ReceiptBucket, folder: string): Promise<string[]> {
  const files: string[] = [];
  for (const entry of await listAll(bucket, folder)) {
    const path = `${folder}/${entry.name}`;
    // Pasta vem sem id
    if (entry.id === null) files.push(...await filesIn(bucket, path));
    else files.push(path);
  }
  return files;
}

/**
 * Apaga as pastas de casas que não existem mais e devolve quantos arquivos
 * saíram. [existing] recebe os ids e devolve os que ainda existem; se ela
 * falhar, o erro sobe e nada é apagado.
 */
export async function purgeOrphanReceipts(
  bucket: ReceiptBucket,
  existing: (houseIds: string[]) => Promise<Set<string>>,
): Promise<number> {
  const houseIds = (await listAll(bucket, ''))
    .filter((e) => e.id === null && UUID.test(e.name))
    .map((e) => e.name);
  let removed = 0;
  for (let i = 0; i < houseIds.length; i += PAGE) {
    const batch = houseIds.slice(i, i + PAGE);
    const alive = await existing(batch);
    for (const houseId of batch.filter((id) => !alive.has(id))) {
      const files = await filesIn(bucket, houseId);
      for (let j = 0; j < files.length; j += PAGE) {
        const paths = files.slice(j, j + PAGE);
        const { error } = await bucket.remove(paths);
        if (error) throw new Error(error.message);
        removed += paths.length;
      }
    }
  }
  return removed;
}
