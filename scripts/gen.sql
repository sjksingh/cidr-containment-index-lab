-- Deterministic mock CIDR rows shaped like a measured production table:
-- ~83% of distinct blocks are single IPs (/32), the rest /20-/31 (a blend of measured samples), ~2% nested, hot blocks repeated ~100x,
-- largest block /20. No random(): identical output on any PostgreSQL.
-- usage: psql -v n=10000000 -v sorted=/tmp/sorted.csv -v shuffled=/tmp/shuffled.csv -f gen.sql
\set ON_ERROR_STOP on
SELECT (:n * 9 / 10)::bigint AS m \gset
DROP TABLE IF EXISTS pool;
CREATE UNLOGGED TABLE pool AS
WITH a AS (
  SELECT j, (j * 2654435761) % 4294967296 AS h,
         CASE WHEN b < 117 THEN 20 WHEN b < 121 THEN 21 WHEN b < 127 THEN 22 WHEN b < 137 THEN 23
              WHEN b < 157 THEN 24 WHEN b < 171 THEN 25 WHEN b < 194 THEN 26 WHEN b < 236 THEN 27
              WHEN b < 316 THEN 28 WHEN b < 533 THEN 29 WHEN b < 822 THEN 30 WHEN b < 1821 THEN 31 ELSE 32 END AS p
  FROM (SELECT j, (j * 40503) % 10000 AS b FROM generate_series(1::bigint, :m::bigint) j) s
), b AS (
  SELECT j, h, p, (h >> (32 - p)) << (32 - p) AS base,
         lag(p) OVER w AS pp, lag((h >> (32 - p)) << (32 - p)) OVER w AS pbase
  FROM a WINDOW w AS (ORDER BY j)
)
SELECT j,
       CASE WHEN j % 10 = 0 AND pp < 32 THEN 32 ELSE p END AS p,                                   -- every 10th entry after a block:
       CASE WHEN j % 10 = 0 AND pp < 32 THEN pbase + (h % (1::bigint << (32 - pp))) ELSE base END AS lo  -- a /32 nested inside it
FROM b;
CREATE UNIQUE INDEX ON pool (j);
\set rows 'SELECT md5(''owner'' || (i % 50000))::uuid AS owner_id, ''host'' || (i % 200000) || ''.example'' AS domain, ((lo >> 24) & 255) || ''.'' || ((lo >> 16) & 255) || ''.'' || ((lo >> 8) & 255) || ''.'' || (lo & 255) || ''/'' || p AS cidr, date ''2026-01-01'' + (i % 300)::int AS first_seen, (ARRAY[''small'',''medium'',''large''])[1 + (i % 3)::int] AS size_class, lo, p, i FROM generate_series(1::bigint, ' :n '::bigint) i JOIN pool ON pool.j = CASE WHEN i % 100 = 0 THEN 1 + (i / 100) % 1000 ELSE 1 + (i * 2246822519) % ' :m ' END'
COPY (SELECT owner_id, domain, cidr, first_seen, size_class FROM (:rows) r ORDER BY lo, p, i)
  TO :'sorted' WITH (FORMAT csv, HEADER true);                                              -- production order: by address
COPY (SELECT owner_id, domain, cidr, first_seen, size_class FROM (:rows) r ORDER BY (i * 2654435761) % 4294967296)
  TO :'shuffled' WITH (FORMAT csv, HEADER true);                                            -- same rows, random order
