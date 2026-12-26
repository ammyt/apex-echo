"""Refresh the offline source browser and both Salesforce DX downloads."""
import argparse
import base64
import io
import json
from pathlib import Path
import re
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / 'docs/index.html'


def collect(folder, extensions):
    return [p.relative_to(ROOT).as_posix() for p in sorted((ROOT / folder).rglob('*'))
            if p.is_file() and p.suffix in extensions and not p.is_symlink()
            and not any(x.startswith('.') or x.startswith('__') for x in p.relative_to(ROOT).parts)]


def project(full):
    suffixes = {'.cls', '.trigger', '.xml', '.js', '.css', '.html'}
    names = ['.forceignore', 'README.md', 'CHANGELOG.md', 'manifest/package.xml',
             'docs/api.md', 'docs/personas.md', 'scripts/apex/echo-health.apex'] + collect('force-app', suffixes)
    dx = (ROOT / 'sfdx-project.json').read_bytes()
    if full:
        names += ['manifest/account-intake.xml', 'scripts/validate-390.sh']
        names += collect('examples/account-intake', suffixes | {'.md'})
        names += collect('experiments/sharing370/src', suffixes)
        names += collect('experiments/personas390/src', suffixes)
        for folder in ('cache35', 'cache36', 'validation362'):
            path = 'benchmarks/' + folder
            names += collect(path + '/metadata', {'.cls', '.xml'})
            names += [path + '/' + f for f in ('README.md', 'run.py', 'compare.py', 'test_runner.py')
                      if (ROOT / path / f).is_file()]
    else:
        config = json.loads(dx)
        config['packageDirectories'] = [d for d in config['packageDirectories'] if d['path'] == 'force-app']
        dx = (json.dumps(config, indent=2) + '\n').encode()
    return {'sfdx-project.json': dx, **{name: (ROOT / name).read_bytes() for name in names}}


def encode(entries):
    data = io.BytesIO()
    with zipfile.ZipFile(data, 'w') as archive:
        for name, payload in sorted(entries.items()):
            info = zipfile.ZipInfo(name)
            info.external_attr = (0o100755 if name.endswith('.sh') else 0o100644) << 16
            archive.writestr(info, payload, zipfile.ZIP_DEFLATED)
    return base64.b64encode(data.getvalue()).decode()


def js(value):
    return json.dumps(value, separators=(',', ':')).replace('<', r'\u003c')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', default='3.9.0')
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    html = SITE.read_text()
    if not re.fullmatch(r'\d+\.\d+\.\d+', args.version) or f'class="ver">v{args.version}<' not in html:
        raise SystemExit('Check the release version in the page header and --version.')
    full = project(True)
    files, groups = {}, {}
    for name, data in full.items():
        if not name.startswith(('force-app/', 'examples/')) or name.endswith(('.cls-meta.xml', '.trigger-meta.xml', '.js-meta.xml', '.md')):
            continue
        key = Path(name).name
        if key in files:
            raise SystemExit('Duplicate source filename ' + key)
        files[key] = data.decode()
        group = ('Account demo' if name.startswith('examples/') else
                 'Echo · Tests' if key.endswith('Test.cls') else
                 'Echo · Apex' if key.endswith('.cls') else
                 'Echo · Lightning' if '/lwc/' in name else 'Echo · Metadata')
        groups.setdefault(group, []).append(key)
    start = html.index(',files={') + len(',files=')
    end = html.index(';\n', start)
    html = html[:start] + js(files) + html[end:]
    start = html.index('const groups={') + len('const groups=')
    end = html.index(';\n', start)
    html = html[:start] + js(dict(sorted(groups.items(), key=lambda item: (item[0]=='Account demo',item[0])))) + html[end:]
    for button, label, entries in [('zip','full',full), ('coreZip','framework',project(False))]:
        start = html.index("atob('UEs", html.index(f"all('.{button}').forEach")) + 6
        end = html.index("')", start)
        if args.check:
            with zipfile.ZipFile(io.BytesIO(base64.b64decode(html[start:end]))) as archive:
                if sorted(archive.namelist()) != sorted(entries) or any(archive.read(k) != v for k,v in entries.items()):
                    raise SystemExit('Stale download: ' + label)
        else:
            html = html[:start] + encode(entries) + html[end:]
        html, count = re.subn(rf'apex-echo-{label}-[0-9.]+\.zip', f'apex-echo-{label}-{args.version}.zip', html)
        assert count == 1
        print(label, len(entries), 'files')
    if args.check:
        if html != SITE.read_text():
            raise SystemExit('Stale source browser or versioned filename')
    else:
        SITE.write_text(html)
    print(len(files), 'source files')


if __name__ == '__main__':
    main()
