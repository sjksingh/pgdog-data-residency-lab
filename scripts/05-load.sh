#!/usr/bin/env bash
# Write load for all three regions at once through PgDog (driver-style prepared statements),
# then count directly on each database: every row must be in its own region.
source "$(dirname "$0")/lib.sh"
DUR="${1:-60}"; RATE="${2:-60}"; CLIENTS="${3:-6}"
banner "05 load: ${DUR}s, target ${RATE} tx/s, ${CLIENTS} clients, pgbench -M prepared"
for r in $REGIONS; do
  t=$(case $r in us) echo 11111111-0000-4000-8000-000000000002;; apac) echo 22222222-0000-4000-8000-000000000002;; eu) echo 33333333-0000-4000-8000-000000000002;; esac)
  printf '\\set q random(1, 5)\nINSERT INTO answers (region, tenant_id, question_id, output) VALUES ('"'%s'"', '"'%s'"', ('"'a0000000-0000-4000-8000-00000000000'"' || :q)::uuid, '"'r05 load'"');\n' "$r" "$t" \
    | $DC exec -T client sh -c "cat > /tmp/$r.sql"
done
$DC exec -T client pgbench -n -M prepared -c "$CLIENTS" -j 2 -T "$DUR" -R "$RATE" -P 15 -f /tmp/us.sql@1 -f /tmp/apac.sql@1 -f /tmp/eu.sql@1 2>&1 | grep -v '^$'
echo; echo "---- counted directly on each database ----"
for r in $REGIONS; do
  printf '  %-8s %s\n' "$r-db" "$(direct "$r" "SELECT 'rows=' || count(*) FILTER (WHERE output = 'r05 load') || '  foreign_region=' || count(*) FILTER (WHERE region <> '$r') || '  tenant_homed_elsewhere=' || count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM tenant_directory d WHERE d.tenant_id = answers.tenant_id AND d.region = '$r')) FROM answers")"
done
echo; echo "---- guard constraints (direct, eu-db) ----"
direct eu "SELECT conname || '  validated=' || convalidated || '  ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'answers'::regclass AND contype IN ('c','f') ORDER BY conname"
for r in $REGIONS; do direct "$r" "DELETE FROM answers WHERE output = 'r05 load'" >/dev/null; done; echo "  (cleaned up)"
