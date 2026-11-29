#!/usr/bin/env bash
# PgDog v0.1.66: a "forbidden" sharding-key UPDATE still deletes the row when the client
# commits. Same SQL against two PgDog instances:
#   pgdog-default  rewrite.shard_key = "error" (the default)  -> row lost on COMMIT
#   pgdog          rewrite.shard_key = "ignore" (our fix)      -> CHECK rejects, row kept
# Root cause: multi_step/update.rs move_row() runs DELETE ... RETURNING on the old shard
# before checking the rewrite mode, then returns the error without failing the transaction.
source "$(dirname "$0")/lib.sh"
banner "03 sharding-key UPDATE: default config vs fixed config"
T=$(tenant_of eu)
state() { for r in us eu; do printf '  %-3s marker rows=%s  n_tup_del=%s\n' "$r" "$(direct "$r" "SELECT count(*) FROM answers WHERE output LIKE 'r03%'")" "$(direct "$r" "SELECT n_tup_del FROM pg_stat_user_tables WHERE relname = 'answers'")"; done; }
attempt() {   # attempt <pgdog-instance> <COMMIT|ROLLBACK>
  via "INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '$T', '$Q1', 'r03 marker');" "$1" | sed 's/^/  /'
  sleep 1; echo "  before:"; state
  printf 'BEGIN;\nUPDATE answers SET region = '"'us'"' WHERE region = '"'eu'"' AND output = '"'r03 marker'"';\n%s;\n' "$2" | sed 's/^/  SQL> /'
  via "BEGIN;
UPDATE answers SET region = 'us' WHERE region = 'eu' AND output = 'r03 marker';
$2;" "$1" | sed 's/^/  OUT  /'
  sleep 1; echo "  after:"; state
  for r in us eu; do direct "$r" "DELETE FROM answers WHERE output LIKE 'r03%'" >/dev/null; done
}
echo; echo "### A. PgDog defaults (pgdog-default), ending with COMMIT   -> expect: row LOST"; attempt pgdog-default COMMIT
echo; echo "### B. PgDog defaults (pgdog-default), ending with ROLLBACK -> expect: row kept"; attempt pgdog-default ROLLBACK
echo; echo "### C. Fixed config (pgdog, shard_key = ignore), COMMIT    -> expect: CHECK error, COMMIT becomes ROLLBACK, row kept"; attempt pgdog COMMIT
