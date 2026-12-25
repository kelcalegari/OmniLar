/**
 * Ano dos lançamentos de fatura e extrato. A fatura costuma mostrar só dia e
 * mês, e a IA completa com o ano corrente: a compra de 20/12 lida em janeiro
 * saía um ano à frente. Aqui a data é conferida com o vencimento e com hoje.
 */

const DAY_MS = 86_400_000;

/** Vencimento de fatura aberta fica a no máximo uns dois meses de hoje. */
const MAX_DUE_AHEAD_DAYS = 62;

function shiftYears(iso: string, years: number): string {
  const [y, m, d] = iso.split('-').map(Number);
  const lastDay = new Date(Date.UTC(y + years, m, 0)).getUTCDate();
  return `${String(y + years).padStart(4, '0')}-${String(m).padStart(2, '0')}-${String(Math.min(d, lastDay)).padStart(2, '0')}`;
}

function addDays(iso: string, days: number): string {
  return new Date(Date.parse(iso) + days * DAY_MS).toISOString().slice(0, 10);
}

/** O mesmo dia e mês no último ano que não passa de [limit]. */
export function notAfter(iso: string, limit: string): string {
  let date = iso;
  for (let i = 0; i < 5 && date > limit; i++) date = shiftYears(date, -1);
  return date;
}

interface DatedReading {
  lines: { date: string }[];
  due_date: string | null;
  period_start: string | null;
  period_end: string | null;
}

/** Corrige o ano do cabeçalho e das linhas. [today] é a data de hoje (YYYY-MM-DD). */
export function fixReadingYears<T extends DatedReading>(reading: T, today: string): T {
  const dueLimit = addDays(today, MAX_DUE_AHEAD_DAYS);
  let due = reading.due_date ? notAfter(reading.due_date, dueLimit) : null;

  // Fatura de janeiro lida em dezembro: o vencimento é que ficou um ano atrás,
  // e a maioria das compras aparece depois dele
  if (due) {
    const later = reading.lines.filter((l) => l.date > due!).length;
    const next = shiftYears(due, 1);
    if (later * 2 > reading.lines.length && next <= dueLimit) due = next;
  }

  const periodLimit = due ?? dueLimit;
  const periodEnd = reading.period_end ? notAfter(reading.period_end, periodLimit) : null;
  const lineLimit = due ?? periodEnd ?? today;
  return {
    ...reading,
    due_date: due,
    period_start: reading.period_start ? notAfter(reading.period_start, periodEnd ?? periodLimit) : null,
    period_end: periodEnd,
    lines: reading.lines.map((l) => ({ ...l, date: notAfter(l.date, lineLimit) })),
  };
}
