"""Compare complete v3.5 matrix outputs captured before and after the patch."""
import itertools
import json
import statistics
import sys
from pathlib import Path

def load(file):
    d=json.loads(Path(file).read_text())
    jobs=d['jobs']
    if not jobs or len(set(jobs))!=len(jobs) or d['issues']:
        sys.exit('Need complete unique benchmark jobs in '+file)
    expected=set(itertools.product(jobs,['native','memory'],['on','off'],[1,50,200],[5,10,25],['reads','validation']))
    groups={}
    for x in d['samples']:
        key=tuple(x[k] for k in ['job','mode','cache','rows','rules','phase'])
        if key not in expected: sys.exit('Unexpected or duplicate measurement in '+file)
        expected.remove(key)
        group=(x['phase'],x['mode'],x['cache'],x['rows'],x['rules'] if x['phase']=='validation' else 0)
        groups.setdefault(group,[]).append(x)
    if expected: sys.exit('Missing measurements in '+file)
    return groups

if __name__=='__main__':
    if len(sys.argv)!=3: sys.exit('Usage: python3 compare.py BASELINE/results.json NEW/results.json')
    old,new=map(load,sys.argv[1:])
    print('Medians, baseline -> new. Read samples pool the three identical workloads per batch size.')
    print(f'{"phase":11} {"provider":9} cache rows rules   CPU ms        elapsed ms      queries     heap delta bytes')
    for key in sorted(old):
        phase,mode,cache,n,r=key
        def pair(metric):
            a,b=(statistics.median(x[metric] for x in g[key]) for g in [old,new])
            return f'{a:g}->{b:g}'
        print(f'{phase:11} {mode:9} {cache:5} {n:4} {r or "-":>5}   {pair("cpu"):13} {pair("elapsed"):15} {pair("queries"):11} {pair("heap")}')
