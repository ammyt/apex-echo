"""One log per case, resumable JSON checkpoint. No third-party dependencies."""
import tempfile, zipfile
import argparse, importlib.util, json, re, statistics, sys, shutil
from pathlib import Path
ROOT=Path(__file__).resolve().parent
CLS='EchoValidationBenchmark'
SOURCE=ROOT/'metadata'/'classes'/(CLS+'.cls')
MARK='ECHO362 '
CASES=re.findall(r'@IsTest\s+static void (\w+)\(',SOURCE.read_text())
assert len(set(CASES))==42, "Unexpected benchmark case list"
def parse(log):
    found={}
    for line in log.splitlines():
        if MARK not in line: continue
        try:
            row=json.JSONDecoder().raw_decode(line.split(MARK,1)[1].strip())[0]
            key=row['key']
            if key in CASES and all(type(row[k]) is int for k in ('cpu','elapsed','queries','dml')):
                found[key]=row
        except (KeyError,ValueError,TypeError): pass
    return found

def build_package(destination, baseline=False):
    # Explicit archive layout, independent of project ignore rules.
    source=SOURCE.read_bytes()
    if baseline:
        src=re.sub(r' *// PROFILE BEGIN.*?// PROFILE END','',source.decode(),flags=re.S)
        src=re.sub(r'  @IsTest\s+static void \w+_(?:profile|basic)\(\)\s*\{[^}]*\}','',src)
        source=src.encode()
    manifest=ROOT/'metadata'/'package.xml'
    xml=manifest.read_bytes() if manifest.exists() else (
        '<Package xmlns="http://soap.sforce.com/2006/04/metadata">'
        f'<types><members>{CLS}</members><name>ApexClass</name></types>'
        '<version>65.0</version></Package>').encode()
    with zipfile.ZipFile(destination,'w',zipfile.ZIP_DEFLATED) as package:
        package.writestr('package.xml',xml)
        package.writestr('classes/'+SOURCE.name,source)
        package.write(str(SOURCE)+'-meta.xml','classes/'+SOURCE.name+'-meta.xml')

def ensure_installed(sf,deploy,baseline):
    if deploy:
        with tempfile.TemporaryDirectory() as tmp:
            archive=Path(tmp)/'benchmark.zip'
            build_package(archive,baseline)
            print('Deploying',CLS,'to',sf.target[-1],flush=True)
            result=sf.cli('project','deploy','start','--metadata-dir',str(archive),
                          '--single-package','--wait','30')
            if result.get('status')!='Succeeded':
                raise RuntimeError('Deployment did not succeed. '+str(result.get('id','')))
    else:
        matches=sf.query(f"SELECT Id FROM ApexClass WHERE Name='{CLS}' AND NamespacePrefix=null AND IsValid=true")
        if not matches:
            raise RuntimeError('Benchmark missing or invalid. Run again with --deploy.')

def collect(sf,key):
    job=sf.submit(key)
    result=sf.wait_for(job,1).get(key,{})
    if result.get('Outcome')!='Pass':
        raise RuntimeError(f"{job} {key} {result.get('Message') or 'Missing result'}")
    if not result.get('ApexLogId'): raise RuntimeError(job+' missing log ID')
    entries,issue=sf.fetch(result['ApexLogId'])
    if key not in entries: raise RuntimeError(job+' '+key+' '+(issue or 'missing marker'))
    return dict(job=job,**entries[key])

def summary(data):
    return {key:{k:statistics.median(r[k] for r in data if r['key']==key)
                 for k in row if k not in ('key','job')} for row in data for key in [row['key']]}

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('-o','--target-org',required=True)
    parser.add_argument('--runs',type=int,choices=range(1,11),default=1)
    parser.add_argument('--deploy',action='store_true',help='Deploy the single benchmark class before starting any traces')
    parser.add_argument('--all',action='store_true',help='Include all scenarios')
    parser.add_argument('--baseline',action='store_true',help='Run on an org with the 3.6.0 engine')
    parser.add_argument('--prepare-baseline',action='store_true',help='Generate a compatible benchmark only')
    parser.add_argument('--output',type=Path,default=Path('benchmark-results/validation362'))
    parser.add_argument('--compare',type=Path,help='Baseline results.json to compare')
    args=parser.parse_args()
    if args.prepare_baseline:
        dest=args.output/'baseline'/'classes'
        dest.mkdir(exist_ok=True,parents=True)
        src=re.sub(r' *// PROFILE BEGIN.*?// PROFILE END','',SOURCE.read_text(),flags=re.S)
        src=re.sub(r'  @IsTest\s+static void \w+_(?:profile|basic)\(\)\s*\{[^}]*\}','',src)
        (dest/SOURCE.name).write_text(src)
        shutil.copy(str(SOURCE)+'-meta.xml',dest)
        shutil.copy(ROOT/'metadata'/'package.xml',dest.parent)
        print(dest)
        return
    spec=importlib.util.spec_from_file_location('runner',ROOT.parent/'cache35'/'run.py')
    sf=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sf)
    sf.TEST=CLS
    sf.target=['--target-org',args.target_org]
    sf.parse_log=parse
    sf.MARK=MARK
    keys=[key for key in CASES if (args.all or '_parents_' in key) and (not args.baseline or key.endswith('_off'))]
    folder=args.output/('before' if args.baseline else 'after')
    folder.mkdir(exist_ok=True,parents=True)
    path=folder/'results.json'
    data=json.loads(path.read_text()) if path.exists() else dict(org=args.target_org,samples=[],issues=[])
    if data['org']!=args.target_org: sys.exit('Use a new --output folder for this org.')
    rows=data['samples']
    todo=[k for i in range(args.runs) for k in keys if sum(r['key']==k for r in rows)<=i]
    if todo or args.deploy:
        ensure_installed(sf,args.deploy,args.baseline)
    if todo:
        uid=json.loads(sf.cli('api','request','rest','/services/oauth2/userinfo',raw=True))['user_id']
        for key in todo:
            try:
                # A fresh short trace scope keeps long runs from expiring halfway.
                with sf.logging_scope(uid):
                    row=collect(sf,key)
                rows.append(row)
                print(row,flush=True)
                data['issues']=[]
            except Exception as exc:
                data['issues']=[key,str(exc)[:500]]
                raise
            finally:
                temp=path.with_suffix('.tmp')
                temp.write_text(json.dumps(data,indent=2))
                temp.replace(path)
    base=summary(json.loads(args.compare.read_text())['samples']) if args.compare else {}
    for key,med in sorted(summary(rows).items()):
        if key in base: med['cpuDeltaMs']=med['cpu']-base[key]['cpu']
        print(key,med)
    print(path)
if __name__=='__main__':
    try: main()
    except KeyboardInterrupt: sys.exit('Interrupted. Rerun the same command to resume.')
    except RuntimeError as exc: sys.exit(str(exc))
