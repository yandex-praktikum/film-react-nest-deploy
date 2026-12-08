#!/usr/bin/env bash
set -euo pipefail

psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
  --single-transaction \
  --file=/film/sql/prac.init.sql \
  --file=/film/sql/prac.films.sql \
  --file=/film/sql/prac.shedules.sql
