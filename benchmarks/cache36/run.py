"""Measure primary-key and relationship reads with the existing Salesforce CLI login."""
import argparse
import csv
import importlib.util
import itertools
import json
from pathlib import Path
import statistics
import sys

HERE=Path(__file__).resolve().parent
MARK='LOOKUP36_RESULT '
CASES={'_'.join(parts) for parts in itertools.product(('memory','native'),('on','off'),('id','lookup'))}
FIELDS=['mode','cache','path','cpu','elapsed','queries','heap','hits','indexBuilds','scannedRows','returnedRows']

def parse(log):
    payloads={}
    for line in log.splitlines():
        if MARK not in line: continue
        try:
            row=json.JSONDecoder().raw_decode(line.split(MARK,1)[1].strip())[0]
            key='_'.join(row[k] for k in FIELDS[:3])
            if key in CASES and all(isinstance(row[k],int) for k in FIELDS[3:8]):
                payloads[key]={k:row.get(k) for k in FIELDS}
        except (KeyError,ValueError,TypeError):
            continue
    return payloads

def runner(org):
    src=HERE.parent/'cache35'/'run.py'
    if not src.exists(): raise RuntimeError('Install the original v3.5 benchmark runner first.')
    spec=importlib.util.spec_from_file_location('cache35_runner',src)
    sf=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sf)
    sf.TEST='CacheLookupBenchmark'
    sf.target=['--target-org',org] if org else []
    sf.parse_log=parse
    sf.MARK=MARK
    return sf

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('-o','--target-org')
    parser.add_argument('--runs',type=int,choices=range(1,11),default=1)
    parser.add_argument('--user-id')
    parser.add_argument('--output',type=Path,default=Path('benchmark-results/lookup36'))
    args=parser.parse_args()
    sf=runner(args.target_org)
    if not hasattr(sf,'probe'):
        raise RuntimeError('Apply benchmark-log-fix.patch to the v3.5 runner first.')
    uid=args.user_id or json.loads(sf.cli('api','request','rest','/services/oauth2/userinfo',raw=True))['user_id']
    sf.check_id(uid,'005')
    flags=sf.query(f"SELECT ExpirationDate,DebugLevel.ApexCode FROM TraceFlag WHERE TracedEntityId='{uid}' AND LogType='DEVELOPER_LOG' AND ExpirationDate > {sf.stamp()}")
    if flags: print('Developer Console trace detected. Check for excessive logging:',flags,file=sys.stderr)
    args.output.mkdir(parents=True,exist_ok=True)
    records=[]; jobs=[]; issues=[]
    with sf.logging_scope(uid):
        for _ in range(args.runs):
            job=sf.submit()
            if job in jobs: raise RuntimeError('Duplicate test job ID')
            jobs.append(job)
            results=sf.wait_for(job,len(CASES))
            logs={}
            for key in sorted(CASES):
                t=results.get(key,{})
                log_id=t.get('ApexLogId')
                if t.get('Outcome')!='Pass' or not log_id:
                    issues.append([job,key,t.get('Message') or 'Missing test or log ID'])
                    continue
                if log_id not in logs: logs[log_id]=sf.fetch(log_id)
                payloads,problem=logs[log_id]
                if key not in payloads:
                    issues.append([job,key,problem or 'No marker for this method in shared log'])
                    continue
                records.append(dict(job=job,**payloads[key]))
            (args.output/'results.json').write_text(json.dumps(dict(jobs=jobs,samples=records,issues=issues),indent=2))
            if issues:
                print('Incomplete round:',issues[0],file=sys.stderr)
                break
    with (args.output/'samples.csv').open('w',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=['job',*FIELDS])
        writer.writeheader()
        writer.writerows(records)
    print('Medians in ms. Heap is a signed byte delta. A dash means not applicable.')
    print(' '.join(f'{k:>12}' for k in FIELDS))
    for key in sorted(CASES):
        group=[x for x in records if '_'.join(x[k] for k in FIELDS[:3])==key]
        if not group: continue
        med=[statistics.median(x[k] for x in group) if group[0][k] is not None else '-' for k in FIELDS[3:]]
        print(' '.join(f'{v:>12}' for v in [*key.split('_'),*med]))
    print(len(records),'of',len(CASES)*args.runs,'measured.',args.output)
    return 2 if issues else 0

if __name__=='__main__':
    try: sys.exit(main())
    except (OSError,ValueError,KeyError,RuntimeError) as exc: sys.exit(str(exc)[:500])
