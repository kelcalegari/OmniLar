#!/usr/bin/env bash
# Aplica todas as migrations num banco vazio e roda os testes de permissão.
# Usa as variáveis PGHOST, PGPORT, PGUSER e PGPASSWORD; recria o banco omni_test.
set -euo pipefail
cd "$(dirname "$0")/.."
DB=omni_test
psql -v ON_ERROR_STOP=1 -q -d postgres -c "drop database if exists $DB" -c "create database $DB"
run() { psql -v ON_ERROR_STOP=1 -q -d "$DB" "$@" >/dev/null; }
export PGOPTIONS='-c client_min_messages=warning'
run -f tests/00_supabase_minimo.sql
for f in migrations/*.sql; do
  # pg_net e pg_cron só existem no Supabase: o arquivo 00 traz versões de mentira
  sed -E '/^create extension.*(pg_net|pg_cron)/Id' "$f" | run --single-transaction -f - || { echo "Falhou: $f"; exit 1; }
done
echo "Migrations aplicadas: $(ls migrations/*.sql | wc -l)"
psql -v ON_ERROR_STOP=1 -q -At -d "$DB" -f tests/10_seguranca.sql
