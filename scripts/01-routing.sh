#!/usr/bin/env bash
# Which SQL shapes PgDog routes to exactly one region, which it refuses, and which slip
# past it to the database guards. inet_server_addr() names the database that answered.
source "$(dirname "$0")/lib.sh"
banner "01 routing: query shapes through PgDog"
EU=$(tenant_of eu); US=$(tenant_of us); AP=$(tenant_of apac)
S="inet_server_addr() AS served_by, count(*) AS rows"
via "INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '$EU', '$Q1', 'r01 seed');" >/dev/null

echo; echo "---- routed to exactly one region ----"
case_ S01 "literal key"                        "eu db"   "SELECT $S FROM answers WHERE region = 'eu';"
case_ S02 "bind parameter (extended protocol)" "eu db"   "SELECT $S FROM answers WHERE region = \$1 \\bind eu \\g"
case_ S04 "IN with one value"                  "eu db"   "SELECT $S FROM answers WHERE region IN ('eu');"
case_ S05 "key inside a CTE"                   "eu db"   "WITH x AS (SELECT * FROM answers WHERE region = 'eu') SELECT $S FROM x;"
case_ S06 "key inside a FROM subquery"         "eu db"   "SELECT $S FROM (SELECT * FROM answers WHERE region = 'eu') s;"
case_ S07 "key plus other filters"             "eu db"   "SELECT $S FROM answers WHERE tenant_id = '$EU' AND region = 'eu';"
case_ S11 "INSERT ... RETURNING"               "eu db"   "INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '$EU', '$Q1', 'r01 s11') RETURNING inet_server_addr() AS served_by;"
case_ S12 "INSERT with bind parameters"        "apac db" "INSERT INTO answers (region, tenant_id, question_id, output) VALUES (\$1, '$AP', '$Q1', 'r01 s12') RETURNING inet_server_addr() AS served_by \\bind apac \\g"
case_ S14 "DELETE with key"                    "eu db"   "DELETE FROM answers WHERE region = 'eu' AND output = 'r01 s11' RETURNING inet_server_addr() AS served_by;"
case_ S20 "sharding-key comment, no WHERE"     "eu db"   "/* pgdog_sharding_key: eu */ SELECT $S FROM answers;"

echo; echo "---- refused before any database sees it ----"
case_ T2  "unknown region 'mars'"              "refused" "INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('mars', '$EU', '$Q1', 'x');"
case_ T3  "read with no region"                "refused" "SELECT count(*) FROM answers;"
case_ T5  "update with no region"              "refused" "UPDATE answers SET output = 'x' WHERE tenant_id = '$EU';"
case_ T6  "one INSERT, two regions"            "refused" "INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('us', '$US', '$Q1', 'x'), ('eu', '$EU', '$Q1', 'x');"
case_ T8  "DDL through PgDog"                  "refused" "CREATE TABLE should_fail (id int);"
case_ S08 "OR across two regions"              "refused" "SELECT $S FROM answers WHERE region = 'eu' OR region = 'us';"
case_ S09 "function on the key"                "refused" "SELECT $S FROM answers WHERE region = lower('EU');"
case_ S10 "wrong case 'EU'"                    "refused" "SELECT $S FROM answers WHERE region = 'EU';"
case_ S15 "COPY into one region"               "refused" "COPY answers (region, tenant_id, question_id, output) FROM STDIN WITH (FORMAT csv);
eu,$EU,$Q1,r01 copy
\\."
case_ S03 "SQL PREPARE / EXECUTE"              "refused unless prepared_statements = full" "PREPARE q(text) AS SELECT $S FROM answers WHERE region = \$1;
EXECUTE q('eu');"

echo; echo "---- slipped past PgDog, stopped by the database ----"
case_ S16 "INSERT with no region column"       "NOT NULL" "INSERT INTO answers (tenant_id, question_id, output) VALUES ('$EU', '$Q1', 'r01 keyless');"
case_ S17 "comment override to shard 0, eu row" "CHECK on us db" "/* pgdog_shard: 0 */ INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '$EU', '$Q1', 'r01 s17');"
case_ S18 "SET pgdog.shard = 0, eu row"        "CHECK on us db" "SET pgdog.shard TO 0;
INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '$EU', '$Q1', 'r01 s18');"
case_ S19 "comment override read, no key"      "eu db (reads are not blocked)" "/* pgdog_shard: 2 */ SELECT $S FROM answers;"
case_ S21 "one transaction, two regions"       "accepted (no two-phase commit)" "BEGIN;
INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('us', '$US', '$Q1', 'r01 tx us');
INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '$EU', '$Q1', 'r01 tx eu');
COMMIT;"

echo; echo "---- placement, counted directly on each database ----"
for r in $REGIONS; do printf '  %-8s %s\n' "$r-db" "$(direct "$r" "SELECT coalesce(string_agg(region || ':' || output, ' | ' ORDER BY output), 'none') FROM answers WHERE output LIKE 'r01%'")"; done
for r in $REGIONS; do direct "$r" "DELETE FROM answers WHERE output LIKE 'r01%'" >/dev/null; done
echo "  (cleaned up)"
