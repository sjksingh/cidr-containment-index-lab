#!/bin/bash
# Range-shaped (CIDR) data: GiST vs int8range vs inet GiST/SP-GiST vs a bounded B-tree. One throwaway container.
# usage: ./run_all.sh [rows=10000000] [pg major=18] [rounds=3]      output: results/cidr-pg<V>-<rows>/
set -euo pipefail
N=${1:-10000000}; V=${2:-18}; R=${3:-3}; C=gist-lab; OUT=results/cidr-pg$V-$N; mkdir -p "$OUT"
log() { echo "$(date -u +%FT%TZ) $*" | tee -a "$OUT/run.log"; }
q()   { docker exec -i "$C" psql -U postgres -X -v ON_ERROR_STOP=1 "$@"; }

log "start container postgres:$V-bookworm, rows=$N"
docker run --init -d --name "$C" --cpus 3 --memory 12g --shm-size 1g -e POSTGRES_PASSWORD=lab \
  "postgres:$V-bookworm" -c shared_buffers=3GB -c effective_cache_size=9GB -c maintenance_work_mem=256MB \
  -c work_mem=16MB -c max_parallel_maintenance_workers=2 -c max_wal_size=32GB -c checkpoint_timeout=30min \
  -c autovacuum=off >/dev/null
docker exec "$C" bash -c "apt-get update -qq && apt-get install -y -qq postgresql-$V-ip4r >/dev/null"
until docker exec "$C" pg_isready -U postgres -q; do sleep 1; done; sleep 2
for f in gen.sql tables.sql query_bench.sql; do docker cp "$f" "$C:/$f"; done
q -Atc "select version()" > "$OUT/env.txt"
docker exec "$C" bash -c 'dpkg-query -W "postgresql-*-ip4r"; echo cpus_visible=$(nproc)' >> "$OUT/env.txt"

log "generate $N rows"
q -c "CREATE EXTENSION IF NOT EXISTS ip4r" >/dev/null
q -v n="$N" -v sorted=/tmp/sorted.csv -v shuffled=/tmp/shuffled.csv -f /gen.sql >/dev/null
docker exec "$C" bash -c 'md5sum /tmp/sorted.csv /tmp/shuffled.csv; stat -c "%n %s bytes" /tmp/sorted.csv /tmp/shuffled.csv' > "$OUT/data.txt"
q -Atc "SELECT p, count(*) FROM pool GROUP BY p ORDER BY p" > "$OUT/pool_prefix_mix.txt"

build() {  # label run table csv index_sql
  local f="$OUT/$1-$2.out"
  q -f /tables.sql >/dev/null 2>&1
  q -c "\\timing on" -c "COPY $3 (owner_id, domain, cidr, first_seen, size_class) FROM '$4' (FORMAT csv, HEADER true)" \
    -c "VACUUM (ANALYZE) $3" -c "CHECKPOINT" -c "$5" -c "CHECKPOINT" \
    -c "SELECT count(*) AS rows, pg_relation_size('$3') AS table_bytes, pg_indexes_size('$3') AS index_bytes FROM $3" > "$f"
  log "$1-$2 $(grep Time: "$f" | sed -n 4p)"
}
GIST='CREATE INDEX t_gist ON t USING gist (iprange(cidr));'
RANGE="CREATE INDEX t_rng ON t USING gist (int8range(lower(cidr)::bigint, upper(cidr)::bigint, '[]'));"
INET_GIST='CREATE INDEX ti_gist ON ti USING gist (cidr inet_ops);'
INET_SPGIST='CREATE INDEX ti_spgist ON ti USING spgist (cidr);'
BTREE='CREATE INDEX t_bt ON t USING btree ((lower(cidr)::bigint), (upper(cidr)::bigint));'

for r in $(seq 1 "$R"); do
  last=$([ "$r" = "$R" ] && echo 1 || echo 0)
  build gist_sorted   "$r" t  /tmp/sorted.csv   "$GIST";        [ $last = 1 ] && q -v shape=gist  -f /query_bench.sql > "$OUT/query-gist_sorted.out"
  build gist_shuffled "$r" t  /tmp/shuffled.csv "$GIST";        [ $last = 1 ] && q -v shape=gist  -f /query_bench.sql > "$OUT/query-gist_shuffled.out"
  build range         "$r" t  /tmp/sorted.csv   "$RANGE";       [ $last = 1 ] && q -v shape=range -f /query_bench.sql > "$OUT/query-range.out"
  build inet_gist     "$r" ti /tmp/sorted.csv   "$INET_GIST";   [ $last = 1 ] && q -v shape=inet  -f /query_bench.sql > "$OUT/query-inet_gist.out"
  build inet_spgist   "$r" ti /tmp/sorted.csv   "$INET_SPGIST"; [ $last = 1 ] && q -v shape=inet  -f /query_bench.sql > "$OUT/query-inet_spgist.out"
  build btree         "$r" t  /tmp/sorted.csv   "$BTREE";       [ $last = 1 ] && q -v shape=btree -f /query_bench.sql > "$OUT/query-btree.out"
done
log "done"
