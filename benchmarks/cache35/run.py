"""Run the optional cache benchmark via a logged-in Salesforce CLI. Python 3.9+."""
import argparse, csv, itertools, json, os, re, secrets, statistics, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, nullcontext
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
TEST = 'AutomationCacheBenchmark'
MARK = 'CACHE35_RESULT '
CASES = {f'{m}_{c}_n{n}_r{r}':(m,c,n,r) for m,c,n,r in itertools.product(
    ['native','memory'], ['off','on'], [1,50,200], [5,10,25])}
METRICS = ['queries','queryRows','dml','dmlRows','cpu','elapsed','heap','hits','fetches']
PHASES = ['reads','validation']

def cli(*cmd, raw=False):
    args = ['sf', *cmd, *target] + ([] if raw else ['--json'])
    p = subprocess.run(args,capture_output=True,text=True,timeout=300,
        env={**os.environ,'SF_DISABLE_AUTOUPDATE':'true','NO_COLOR':'1'})
    if raw:
        if p.returncode: raise RuntimeError(p.stderr.strip()[:400] or 'CLI request failed')
        return p.stdout
    try: obj = json.loads(p.stdout)
    except ValueError: raise RuntimeError(p.stderr.strip()[:400] or 'Expected Salesforce CLI JSON') from None
    if p.returncode or obj.get('status',0):
        raise RuntimeError(obj.get('message','Salesforce CLI returned an error'))
    return obj['result']

def query(text):
    flags=[] if ' FROM ApexTestResult ' in text else ['--use-tooling-api']
    return cli('data','query',*flags,'--query',text)['records']

def create(kind,values):
    return cli('data','create','record','--use-tooling-api','--sobject',kind,'--values',values)['id']

def check_id(value,prefix):
    if not re.fullmatch(prefix+'[a-zA-Z0-9]{12}(?:[a-zA-Z0-9]{3})?',value or ''):
        raise RuntimeError('Invalid or missing Salesforce ID for '+prefix)
    return value

def stamp(minutes=0):
    return (datetime.now(timezone.utc)+timedelta(minutes=minutes)).strftime('%Y-%m-%dT%H:%M:%SZ')

@contextmanager
def logging_scope(user):
    if not user:
        try:
            profile=json.loads(cli('api','request','rest','/services/oauth2/userinfo',raw=True))
            user=profile['user_id']
        except (RuntimeError,KeyError,ValueError):
            raise RuntimeError('Cannot resolve current user. Retry with --user-id and your Salesforce user ID (005...).') from None
    check_id(user,'005')
    flags=query(f"SELECT Id,ExpirationDate,DebugLevel.ApexCode FROM TraceFlag WHERE TracedEntityId='{user}' AND LogType='USER_DEBUG' AND StartDate <= {stamp()} AND ExpirationDate > {stamp()}")
    if flags:
        if str((flags[0].get('DebugLevel') or {}).get('ApexCode')).upper()=='NONE':
            raise RuntimeError('Existing USER_DEBUG trace has ApexCode NONE. Wait for it to expire before running.')
        print('Reusing the existing trace unchanged. Expiry',flags[0]['ExpirationDate'])
        print('Existing ApexCode level:',(flags[0].get('DebugLevel') or {}).get('ApexCode'))
        yield
        return
    owned=[]
    try:
        name='CacheBench'+secrets.token_hex(5)
        level=create('DebugLevel',f'DeveloperName={name} MasterLabel={name} ApexCode=DEBUG ApexProfiling=NONE Callout=NONE Database=NONE System=NONE Validation=NONE Visualforce=NONE Workflow=NONE')
        owned.append(('DebugLevel',level))
        flag=create('TraceFlag',f'TracedEntityId={user} DebugLevelId={level} LogType=USER_DEBUG StartDate={stamp(-1)} ExpirationDate={stamp(30)}')
        owned.append(('TraceFlag',flag))
        print('Temporary trace created for this user (ApexCode DEBUG).',flush=True)
        time.sleep(3)
        yield
    finally:
        for kind,ident in reversed(owned):
            try: cli('data','delete','record','--use-tooling-api','--sobject',kind,'--record-id',ident)
            except Exception as exc: print(f'Cleanup warning for {kind} {ident}: {exc}',file=sys.stderr)

def submit(method=None):
    selection=['--tests',TEST+'.'+method] if method else ['--class-names',TEST]
    obj=cli('apex','run','test',*selection)
    return check_id(obj.get('testRunId') or obj.get('summary',{}).get('testRunId'),'707')

def wait_for(job,expected=36):
    print('Run',job,flush=True)
    for i in range(120):
        state=cli('data','query','--query',f"SELECT Status FROM AsyncApexJob WHERE Id='{job}'")['records'][0]['Status']
        if state in ('Completed','Failed','Aborted'): break
        time.sleep(4)
    else: raise RuntimeError('Still running. Recover with --job '+job)
    statement=f"SELECT MethodName,Outcome,Message,RunTime,ApexLogId FROM ApexTestResult WHERE AsyncApexJobId='{job}' AND ApexClass.Name='{TEST}'"
    results={}
    for delay in (0,2,5,10):
        if delay: time.sleep(delay)
        for t in query(statement):
            results[t['MethodName']]=t
        if len(results)>=expected and all(t['Outcome']!='Pass' or t.get('ApexLogId') for t in results.values()):
            break
        if delay==2:
            try:
                for t in cli('data','query','--use-tooling-api','--query',statement)['records']:
                    name=t['MethodName']
                    if name not in results or t.get('ApexLogId'): results[name]=t
            except RuntimeError as exc:
                print('Tooling result lookup failed:',str(exc)[:160],file=sys.stderr)
            if len(results)>=expected and all(t['Outcome']!='Pass' or t.get('ApexLogId') for t in results.values()):
                break
    return results

def parse_log(log):
    out={}
    for line in log.splitlines():
        if MARK not in line: continue
        try:
            d=json.JSONDecoder().raw_decode(line.split(MARK,1)[1].strip())[0]
            key="{}_{}_n{}_r{}".format(d['mode'],'on' if d['cache'] else 'off',d['rows'],d['rules'])
            if key in CASES and all(isinstance(d[p][k],int) for p in PHASES for k in METRICS):
                out[key]=d
        except (ValueError,TypeError,KeyError): continue
    return out

def fetch(ident):
    check_id(ident,'07L')
    errors=[]
    for cmd in [('apex','get','log','--log-id',ident),
                ('api','request','rest',f'/services/data/v65.0/tooling/sobjects/ApexLog/{ident}/Body')]:
        try:
            log=cli(*cmd,raw=True)
            found=parse_log(log)
            if found: return found,''
            if not log.strip(): msg='empty response'
            elif 'MAXIMUM DEBUG LOG SIZE' in log: msg='truncated log'
            elif MARK in log: msg='invalid CACHE35_RESULT payload'
            else: msg='no CACHE35_RESULT marker'
            errors.append(msg)
        except (OSError,RuntimeError,subprocess.TimeoutExpired) as exc:
            errors.append('download failed: '+str(exc)[:160])
    return {},ident+' / CLI: '+errors[0]+' / REST: '+errors[1]

def collect(job,results,cases=CASES):
    logs=sorted({t['ApexLogId'] for t in results.values() if t.get('ApexLogId') and t['Outcome']=='Pass'})
    passes=sum(t['Outcome']=='Pass' for t in results.values())
    print(f'{len(results)} test results, {passes} passed, {len(logs)} attached logs',flush=True)
    with ThreadPoolExecutor(max_workers=3) as pool:
        payloads=dict(zip(logs,pool.map(fetch,logs)))
    samples=[]; issues=[]
    for key,(mode,cache,n,r) in cases.items():
        t=results.get(key,{})
        found,problem=payloads.get(t.get('ApexLogId'),({},'No ApexLogId on passed test'))
        d=found.get(key)
        if t.get('Outcome')!='Pass' or not d:
            if not t: reason='Missing test result'
            elif t.get('Outcome')!='Pass': reason=str(t.get('Outcome'))+' / '+(t.get('Message') or 'no message')
            else: reason=problem or ('Log '+t['ApexLogId']+' has metrics for another method')
            issues.append([job,key,reason])
            continue
        for phase in PHASES:
            samples.append(dict(job=job,mode=mode,cache=cache,rows=n,rules=r,phase=phase,
                testMs=t.get('RunTime'),**{k:d[phase][k] for k in METRICS}))
    if issues:
        print(f'{len(issues)} incomplete cases. First issue: {issues[0][1]} / {issues[0][2]}',file=sys.stderr)
    return samples,issues

def probe():
    method='memory_on_n1_r5'
    for attempt in range(2):
        print('Checking logging with one isolated test. This is excluded from measurements.',flush=True)
        job=submit(method)
        results=wait_for(job,1)
        samples,issues=collect(job,results,{method:CASES[method]})
        if samples: return
        if results.get(method,{}).get('Outcome')!='Pass': break
        if not attempt: time.sleep(5)
    raise RuntimeError('Logging check failed: '+issues[0][2]+
        '. Check the CLI user, available debug log storage and active trace levels. No full round submitted.')

def report(folder,samples,issues,jobs):
    folder.mkdir(parents=True,exist_ok=True)
    data=dict(jobs=jobs,samples=samples,issues=issues)
    (folder/'results.json').write_text(json.dumps(data,indent=2),encoding='utf-8')
    with (folder/'samples.csv').open('w',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=['job','mode','cache','rows','rules','phase','testMs',*METRICS])
        writer.writeheader()
        writer.writerows(samples)
    groups={}
    for s in samples:
        key=(s['mode'],s['rows'],s['rules'],s['phase'],s['cache'])
        groups.setdefault(key,[]).append(s)
    summary=[]
    for key,group in groups.items():
        summary.append(dict(zip(['mode','rows','rules','phase','cache'],key),
            count=len(group),testMs=statistics.median(s["testMs"] for s in group) if all(isinstance(s["testMs"],int) for s in group) else None,**{k:statistics.median(s[k] for s in group) for k in METRICS}))
    template=(HERE/'report.html').read_text(encoding='utf-8')
    safe=json.dumps(dict(results=summary,issues=issues,jobs=jobs)).replace('<',r'\u003c')
    (folder/'report.html').write_text(template.replace('/*RESULTS*/',safe),encoding='utf-8')
    print(f'{len(samples)//2}/{36*len(jobs)} cases measured. {folder.resolve()}/report.html',flush=True)

def main():
    global target
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('-o','--target-org')
    p.add_argument('--user-id',help='Current CLI user ID if userinfo is unavailable')
    p.add_argument('--runs',type=int,choices=range(1,11),default=1)
    p.add_argument('--job',action='append',help='Recover a previous 707 test job without rerunning')
    p.add_argument('--output',type=Path)
    args=p.parse_args()
    target=['--target-org',args.target_org] if args.target_org else []
    folder=args.output or Path('benchmark-results')/datetime.now().strftime('%Y%m%d-%H%M%S')
    rows=[]; issues=[]; jobs=[]
    # Keep one trace alive through the downloads. Recovery never creates a trace or runs Apex.
    with nullcontext() if args.job else logging_scope(args.user_id):
        if not args.job: probe()
        for i in range(len(args.job) if args.job else args.runs):
            job=check_id(args.job[i],'707') if args.job else submit()
            if job in jobs: raise RuntimeError('Duplicate job '+job)
            results=wait_for(job)
            folder.mkdir(parents=True,exist_ok=True)
            diagnostics={key:{k:t.get(k) for k in ('Outcome','RunTime','ApexLogId')} for key,t in results.items()}
            (folder/(job+'-diagnostics.json')).write_text(json.dumps(diagnostics,indent=2),encoding='utf-8')
            jobs.append(job)
            samples,errors=collect(job,results)
            rows+=samples
            issues+=errors
            report(folder,rows,issues,jobs)
            if not samples and not args.job:
                print('No metrics. Skipping further full runs. See the diagnostics file.',file=sys.stderr)
                break
    return 2 if issues else 0

if __name__=='__main__':
    try: sys.exit(main())
    except (RuntimeError,KeyError,ValueError,OSError,subprocess.TimeoutExpired) as exc:
        sys.exit('Benchmark stopped. '+str(exc)[:500])
