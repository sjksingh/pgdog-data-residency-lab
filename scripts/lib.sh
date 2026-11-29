# Shared helpers. Source from the scripts in this folder; run from the repo root.
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
DC="docker compose"
REGIONS="us apac eu"

# Run SQL through a PgDog instance (default: the fixed one). SQL comes on stdin, so
# multi-statement scripts, \bind and COPY data all work.
via() {       # via "<sql>" [pgdog|pgdog-default]
  printf '%s\n' "$1" | $DC exec -T -e PGHOST="${2:-pgdog}" client psql -X -q -v ON_ERROR_STOP=0 2>&1
}
# Run SQL directly on one region's database, bypassing PgDog (as the app role).
direct() {    # direct <us|apac|eu> "<sql>"
  $DC exec -T "$1-db" psql -X -At -U residency_app -d assess_lab -c "$2" 2>&1
}
# Turn database IPs in output into "IP (eu db)" so each result names its region.
label_ips() {
  local out="$1" r ip
  for r in $REGIONS; do
    ip=$($DC exec -T client getent hosts "$r-db" | awk '{print $1}')
    [ -n "$ip" ] && out=${out//$ip/$ip ($r db)}
  done
  printf '%s\n' "$out"
}
case_() {     # case_ <id> "<title>" "<expected>" "<sql>" [pgdog-instance]
  echo; echo "### $1  $2"; echo "expect: $3"
  printf '%s\n' "$4" | sed 's/^/  SQL> /'
  label_ips "$(via "$4" "${5:-pgdog}")" | sed 's/^/  OUT  /'
}
tenant_of() { case "$1" in us) echo 11111111-0000-4000-8000-000000000001;; apac) echo 22222222-0000-4000-8000-000000000001;; eu) echo 33333333-0000-4000-8000-000000000001;; esac; }
Q1="a0000000-0000-4000-8000-000000000001"
Q2="a0000000-0000-4000-8000-000000000002"
banner() { echo "== $1"; date -u +"   run at %Y-%m-%dT%H:%M:%SZ"; echo "   PgDog $($DC config --images 2>/dev/null | grep pgdog | head -1 | cut -d: -f2), PostgreSQL $(direct us 'SHOW server_version')"; }
