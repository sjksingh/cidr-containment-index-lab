# cidr-containment-index-lab

Companion lab for the Medium post **["Which CIDR Contains This IP?" I Measured Five Postgres Indexes. The Built-in GiST Was 71× Slower](https://medium.com/@sjksingh/which-cidr-contains-this-ip-i-measured-five-postgres-indexes-the-built-in-gist-was-71-slower-fe1898e61ef8)** (Part 2 of a GiST series; [Part 1](https://medium.com/@sjksingh/our-nightly-gist-index-step-took-3-5-hours-heres-what-each-fix-actually-buys-3b4195be3b6a)).

It races five indexes on the same CIDR-shaped rows and the same question, "which blocks contain this IP?":
`ip4r` GiST (rows in address order, and shuffled), `int8range` GiST, `inet` GiST, `inet` SP-GiST, and a B-tree on (start, end) that is only correct because a `CHECK` enforces aligned CIDR blocks of /20 or smaller.

![Short answer](images/tbl-1.png)

## Run it
Needs Docker and about 6 GB of free disk at 10M rows. The script starts one throwaway container named `gist-lab` (`--init`, 3 CPUs, 12 GB).

```
cd scripts
./run_all.sh 10000000 18 3    # ~35 min: 6 builds x 3 runs + query bench
docker rm -f gist-lab
python3 summarize.py results/cidr-pg18-10000000
```

Your runs write to `scripts/results/`; ours are in `results/` (`python3 scripts/summarize.py results/cidr-pg18-10000000`).
Every index must return the same rows: same counts (ours: 17,160 and 2 at 10M rows; 3,889 and 1 at 2M) and the same row fingerprint (ours: `cc9daebb58f0…` at 10M, `84c8be52a4ac…` at 2M). Your seconds will differ; the ratios are the point.

## Files
- `scripts/gen.sql` deterministic generator: measured prefix mix (/20-/32), nested blocks, repeated blocks; writes the same rows in address order and shuffled
- `scripts/tables.sql` `ip4r` and `inet` tables, both with a `CHECK` for aligned CIDR blocks of /20 or smaller
- `scripts/query_bench.sql` the containment query per index, plans with buffers, a row fingerprint, 5 timed runs
- `scripts/run_all.sh`, `scripts/summarize.py`
- `results/` raw psql output of every run, `images/` the post's tables

Tested December 2026 on PostgreSQL 18.7 and ip4r 2.4.3. Views are my own.
