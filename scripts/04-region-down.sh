#!/usr/bin/env bash
# Stop the EU database. Do US and APAC keep working? Does EU fail closed (no reroute)?
# And what happens to reads of the shared (omnisharded) tables?
source "$(dirname "$0")/lib.sh"
banner "04 region down: stop eu-db"
trap '$DC start eu-db >/dev/null 2>&1' EXIT
probe() {
  local r o
  for r in $REGIONS; do
    o=$(PGCONNECT_TIMEOUT=5 timeout 20 bash -c "printf '%s\n' \"INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('$r', '$(tenant_of $r)', '$Q1', 'r04 probe') RETURNING 'write ok';\" | $DC exec -T client psql -X -At 2>&1" | head -2 | tr '\n' ' ')
    printf '  write %-4s  %s\n' "$r" "${o:-timeout}"
  done
  for i in 1 2 3 4 5 6; do printf '  shared read #%d (new connection): %s\n' "$i" "$(timeout 20 $DC exec -T client psql -X -At -c "SELECT 'questions=' || count(*) FROM questions" 2>&1 | head -1)"; done
}
echo; echo "---- all regions up ----"; probe
echo; echo "---- stopping eu-db ----"; $DC stop eu-db 2>&1 | tail -1; sleep 3
echo; echo "---- EU down ----"; probe
echo; echo "---- starting eu-db ----"; $DC start eu-db 2>&1 | tail -1
for i in $(seq 1 30); do direct eu "SELECT 1" >/dev/null 2>&1 && break; sleep 1; done; sleep 5
echo; echo "---- EU back ----"; probe
echo; echo "---- where did the probe rows land? (direct) ----"
for r in $REGIONS; do printf '  %-8s %s\n' "$r-db" "$(direct "$r" "SELECT coalesce(string_agg(DISTINCT region, ','), 'none') || ' rows=' || count(*) FROM answers WHERE output = 'r04 probe'")"; direct "$r" "DELETE FROM answers WHERE output = 'r04 probe'" >/dev/null; done
echo "  (cleaned up)"
