#!/usr/bin/env bash
# The data model end to end: directory lookup -> write -> local join, the foreign keys
# that make the directory authoritative, and identical shared copies on every database.
source "$(dirname "$0")/lib.sh"
banner "02 data model: sharded answers, omnisharded questions + tenant_directory"
EU=$(tenant_of eu); US=$(tenant_of us)

case_ D1  "read the shared catalogue, no key"     "allowed, one database answers" "SELECT inet_server_addr() AS served_by, count(*) AS questions FROM questions;"
case_ D2  "sticky: three reads, one connection"    "same database each time" "SELECT inet_server_addr() AS served_by FROM questions LIMIT 1;
SELECT inet_server_addr() AS served_by FROM questions LIMIT 1;
SELECT inet_server_addr() AS served_by FROM questions LIMIT 1;"
case_ D3  "where does this tenant live?"           "eu" "SELECT tenant_id, region, inet_server_addr() AS served_by FROM tenant_directory WHERE tenant_id = '$EU';"
case_ D4  "write with the region the directory returned" "eu db" "INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '$EU', '$Q2', 'r02: yes, AES-256 at rest') RETURNING inet_server_addr() AS served_by;"
case_ D5  "join answers with questions, key present" "eu db, join runs locally" "SELECT a.region, q.code, q.prompt, a.output, inet_server_addr() AS served_by FROM answers a JOIN questions q ON q.id = a.question_id WHERE a.region = 'eu' AND a.output LIKE 'r02%';"
case_ D6  "join without the key"                    "refused" "SELECT count(*) FROM answers a JOIN questions q ON q.id = a.question_id;"
case_ D7  "write to the shared catalogue"           "refused (would fan out to every region)" "INSERT INTO questions (id, code, category, prompt) VALUES ('a0000000-0000-4000-8000-0000000000ff', 'TST-99', 'Test', 'r02');"
case_ D8  "US tenant's answer sent as region eu"    "refused by the directory foreign key" "INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '$US', '$Q1', 'r02 wrong home');"
case_ D9  "tenant not in the directory"             "refused by the directory foreign key" "INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '99999999-0000-4000-8000-000000000001', '$Q1', 'r02 unknown tenant');"
case_ D10 "question not in the catalogue"           "refused by the questions foreign key" "INSERT INTO answers (region, tenant_id, question_id, output) VALUES ('eu', '$EU', 'a0000000-0000-4000-8000-0000000000ee', 'r02 unknown question');"

echo; echo "### D11  shared copies identical on every database (direct)"
for r in $REGIONS; do
  printf '  %-8s %s  %s\n' "$r-db" \
    "$(direct "$r" "SELECT 'questions=' || count(*) || ' md5=' || md5(string_agg(id::text || code || prompt, ',' ORDER BY id)) FROM questions")" \
    "$(direct "$r" "SELECT 'tenants=' || count(*) || ' md5=' || md5(string_agg(tenant_id::text || region, ',' ORDER BY tenant_id)) FROM tenant_directory")"
done
via "DELETE FROM answers WHERE region = 'eu' AND output LIKE 'r02%';" >/dev/null; echo "  (cleaned up)"
