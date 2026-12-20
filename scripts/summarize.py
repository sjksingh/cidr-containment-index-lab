# Medians from raw lab output only. usage: python3 summarize.py results/cidr-pg18-10000000
import re, sys, glob, statistics as st
d = sys.argv[1]
t = lambda f: [float(x) for x in re.findall(r'Time: ([\d.]+) ms', open(f).read())]
print(open(f'{d}/env.txt').read().strip()); print(open(f'{d}/data.txt').read().strip())
shapes = ['gist_sorted', 'gist_shuffled', 'range', 'inet_gist', 'inet_spgist', 'btree']; med = {}
for s in shapes:
    runs = sorted(glob.glob(f'{d}/{s}-[0-9].out'))
    if not runs: continue
    b = [t(f)[3] / 1000 for f in runs]; med[s] = st.median(b)
    sz = re.search(r'^\s*(\d+) \|\s*(\d+) \|\s*(\d+)\s*$', open(runs[0]).read(), re.M).groups()
    print(f'{s:14s} n={len(b)} build median {med[s]:7.1f} s  range {min(b):.1f}-{max(b):.1f}  rows={sz[0]} index_MB={int(sz[2])/2**20:.0f}  vs gist_sorted {med["gist_sorted"]/med[s]:.1f}x')
for s in shapes:
    f = f'{d}/query-{s}.out'
    try: txt = open(f).read()
    except FileNotFoundError: continue
    ms = t(f)[-10:]; counts = re.findall(r'^\s+(\d+)$', txt.split('== results')[1].split('== timings')[0], re.M)
    plans = sorted(set(re.findall(r'((?:Index Only Scan|Index Scan|Bitmap Index Scan|Seq Scan|Parallel Seq Scan)(?: using \S+)? on (?:t|ti)\b)', txt)))
    fp = re.findall(r'^ ([0-9a-f]{32})$', txt, re.M)
    print(f'query {s:14s} counts={counts} fingerprint={fp[0][:12] if fp else None} join(1000 IPs) {st.median(ms[0:5]):8.2f} ms  one IP {st.median(ms[5:10]):6.3f} ms  plans={plans}')
