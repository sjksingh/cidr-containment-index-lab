-- t: ip4r column, as in production. ti: the same rows as inet.
-- The bounded B-tree query is only correct if every block is a CIDR block (power-of-two size, aligned) of /20 or smaller:
-- then a block containing x lies inside x's /20 and starts at or after (x >> 12) << 12. Both tables enforce exactly that.
\set ON_ERROR_STOP on
CREATE EXTENSION IF NOT EXISTS ip4r;
DROP TABLE IF EXISTS t; DROP TABLE IF EXISTS ti;
CREATE TABLE t  (owner_id uuid, domain text, cidr ip4r, first_seen date, size_class text,
                 CONSTRAINT cidr_aligned_at_most_20 CHECK (
                   upper(cidr)::bigint - lower(cidr)::bigint < 4096                                              -- at most /20
                   AND ((upper(cidr)::bigint - lower(cidr)::bigint + 1) & (upper(cidr)::bigint - lower(cidr)::bigint)) = 0  -- size is a power of two
                   AND (lower(cidr)::bigint & (upper(cidr)::bigint - lower(cidr)::bigint)) = 0));                -- start is aligned to size
CREATE TABLE ti (owner_id uuid, domain text, cidr inet, first_seen date, size_class text,
                 CONSTRAINT cidr_at_most_20 CHECK (masklen(cidr) >= 20 AND cidr = network(cidr)));               -- inet: a network, /20 or smaller
