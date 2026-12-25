import { assertEquals } from 'https://deno.land/std@0.168.0/testing/asserts.ts';
import { fixReadingYears } from './dates.ts';

const reading = (due: string | null, dates: string[], end: string | null = null, start: string | null = null) => ({
  lines: dates.map((date) => ({ date })),
  due_date: due,
  period_start: start,
  period_end: end,
});
const datesOf = (r: { lines: { date: string }[] }) => r.lines.map((l) => l.date);

Deno.test('fatura de dezembro lida em janeiro volta para o ano anterior', () => {
  const r = fixReadingYears(reading('2027-01-10', ['2027-12-20', '2027-01-02']), '2027-01-05');
  assertEquals(datesOf(r), ['2026-12-20', '2027-01-02']);
  assertEquals(r.due_date, '2027-01-10');
});

Deno.test('vencimento de dezembro lido em janeiro também volta', () => {
  const r = fixReadingYears(reading('2027-12-10', ['2027-11-20', '2027-12-01']), '2027-01-05');
  assertEquals(r.due_date, '2026-12-10');
  assertEquals(datesOf(r), ['2026-11-20', '2026-12-01']);
});

Deno.test('fatura de janeiro lida em dezembro avança só o vencimento', () => {
  const r = fixReadingYears(reading('2026-01-05', ['2026-12-10', '2026-12-20']), '2026-12-28');
  assertEquals(r.due_date, '2027-01-05');
  assertEquals(datesOf(r), ['2026-12-10', '2026-12-20']);
});

Deno.test('datas certas e fatura antiga ficam como estão', () => {
  const ok = reading('2026-06-10', ['2026-05-12', '2025-11-03'], '2026-06-02', '2026-05-03');
  assertEquals(fixReadingYears(ok, '2026-12-28'), ok);
});

Deno.test('extrato sem vencimento usa o fim do período ou hoje', () => {
  const r = fixReadingYears(reading(null, ['2027-12-20'], '2027-12-31', '2027-12-01'), '2027-01-05');
  assertEquals([r.period_start, r.period_end, ...datesOf(r)], ['2026-12-01', '2026-12-31', '2026-12-20']);
  assertEquals(datesOf(fixReadingYears(reading(null, ['2027-12-20', '2027-01-03']), '2027-01-05')), ['2026-12-20', '2027-01-03']);
});

Deno.test('29 de fevereiro cai no último dia do mês', () => {
  assertEquals(datesOf(fixReadingYears(reading('2028-01-10', ['2028-02-29']), '2028-01-05')), ['2027-02-28']);
});
