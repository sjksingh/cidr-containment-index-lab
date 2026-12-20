-- "Which CIDRs contain this IP?" for 1,000 probe IPs (500 inside known blocks, 500 arbitrary), per index shape.
-- usage: psql -v shape=gist|range|inet|btree -f query_bench.sql   (after that shape's index exists; inet uses table ti)
\set ON_ERROR_STOP on
\pset pager off
\timing off
DROP TABLE IF EXISTS p;
CREATE TABLE p AS
  SELECT ipn, (((ipn >> 24) & 255) || '.' || ((ipn >> 16) & 255) || '.' || ((ipn >> 8) & 255) || '.' || (ipn & 255)) AS txt
  FROM (SELECT * FROM (SELECT lo + (1::bigint << (32 - p)) / 2 AS ipn FROM pool WHERE p < 32 ORDER BY j LIMIT 500) inside
        UNION ALL
        SELECT (k * 2654435761 + 12345) % 4294967296 FROM generate_series(1::bigint, 500) k) a;
ALTER TABLE p ADD COLUMN ip ip4, ADD COLUMN ipi inet;
UPDATE p SET ip = txt::ip4, ipi = txt::inet;
ANALYZE p; ANALYZE t; ANALYZE ti;
SELECT txt AS one_ip FROM p ORDER BY ipn LIMIT 1 OFFSET 250 \gset
\echo == shape :shape
SELECT :'shape' = 'gist' AS is_gist, :'shape' = 'range' AS is_range, :'shape' = 'inet' AS is_inet \gset
\if :is_gist
  \set tbl 't'
  \set cond 'iprange(t.cidr) && iprange(p.ip)'
\elif :is_range
  \set tbl 't'
  \set cond 'int8range(lower(t.cidr)::bigint, upper(t.cidr)::bigint, ''[]'') @> p.ipn'
\elif :is_inet
  \set tbl 'ti'
  \set cond 't.cidr >>= p.ipi'
\else
  -- bounded B-tree: an aligned block of /20 or smaller that contains x starts at or after x's /20 boundary (see tables.sql)
  \set tbl 't'
  \set cond 'lower(t.cidr)::bigint BETWEEN (p.ipn >> 12) << 12 AND p.ipn AND upper(t.cidr)::bigint >= p.ipn'
\endif
\set q 'SELECT count(*) FROM p JOIN ' :tbl ' t ON ' :cond
\set g 'SELECT count(*) FROM (SELECT * FROM p WHERE txt = ' :'one_ip' ') p JOIN ' :tbl ' t ON ' :cond
-- row identity: hash of every matched (probe, row) pair, identical across index types if they return the same rows
\set f 'SELECT md5(string_agg(p.ipn || '':'' || t.owner_id || '':'' || t.domain || '':'' || t.first_seen, '','' ORDER BY p.ipn, t.owner_id, t.domain, t.first_seen)) AS fingerprint FROM p JOIN ' :tbl ' t ON ' :cond
\echo == plans
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF) :q;
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF) :g;
\echo == results (row counts and fingerprint must match across shapes)
:q; :g; :f;
\echo == timings: 1 warm-up + 5 timed each
\o /dev/null
:q; :g;
\o
\timing on
:q; :q; :q; :q; :q;
:g; :g; :g; :g; :g;
