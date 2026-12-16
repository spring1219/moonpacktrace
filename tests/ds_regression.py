"""Offline CLI regression matrix for the six DS-01 findings (Python 3.9+)."""
import argparse
import copy
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import time
import warnings
import zipfile


def run_suite(cli, root):
    rows = []

    def run(name, expected, *args, env=None):
        start = time.monotonic()
        p = subprocess.run([cli, *args], cwd=root, capture_output=True, text=True,
                           errors="replace", timeout=90, env=env)
        elapsed = round(1000 * (time.monotonic() - start))
        row = dict(case=name, expected=expected, actual=p.returncode, ms=elapsed,
                   passed=p.returncode == expected, argv=args, stdout=p.stdout, stderr=p.stderr)
        rows.append(row)
        print(name, p.returncode, "expected", expected, elapsed, "ms", flush=True)
        return row

    lib, client = root / "lib", root / "client"
    lib.mkdir()
    client.mkdir()
    (lib / "moon.mod").write_text('name = "demo/mini"\nversion = "0.1.0"\n')
    (lib / "moon.pkg").write_text('options()\n')
    (lib / "lib.mbt").write_text('pub fn answer() -> Int { helper() + 1 }\n')
    (lib / "helper.mbt").write_text('fn helper() -> Int { 41 }\n')
    (client / "moon.mod").write_text(
        'name = "demo/app"\nversion = "0.1.0"\nimport { "demo/mini@0.1.0" }\n')
    (client / "moon.pkg").write_text('import { "demo/mini" }\npkgtype(kind: "executable")\n')
    (client / "main.mbt").write_text('fn main { if @mini.answer() != 42 { abort("wrong") } }\n')

    def archive(name, extra=None, missing=False):
        with zipfile.ZipFile(root / name, 'w') as z:
            for path in sorted(lib.iterdir()):
                if not missing or path.name != 'helper.mbt':
                    z.writestr(path.name, path.read_bytes())
            if extra:
                with warnings.catch_warnings():
                    warnings.filterwarnings('ignore', 'Duplicate name')
                    z.writestr(extra, b'other')

    archive('healthy.zip')
    archive('missing.zip', missing=True)
    common = ['--tree', 'lib', '--consumer', 'client', '--upstream', 'offline']
    moon_run = 'moon run . --target {target}'

    def diagnose(name, expected, target='wasm-gc', archive='healthy.zip',
                 cmd=moon_run, repeat=1, env=None, extra=()):
        row = run(name, expected, 'diagnose', *common, '--zip', archive, '--out', name,
                  '--target', target, '--consumer-cmd', cmd, '--repeat', str(repeat), *extra, env=env)
        path = root / name / 'report.json'
        if path.exists():
            row['report'] = json.loads(path.read_bytes())
        return row

    run('version', 0, '--version')
    diagnose('healthy-js', 10, 'js')
    no_node = os.environ.copy()
    paths = [str(Path(shutil.which('moon')).parent)]
    if os.name == 'nt':
        paths += [os.path.join(os.environ['SystemRoot'], 'System32'), os.environ['SystemRoot']]
    else:
        paths += [p for p in ('/usr/bin', '/bin') if not (Path(p) / 'node').exists()]
    no_node['PATH'] = os.pathsep.join(paths)
    if shutil.which('node', path=no_node['PATH']):
        raise RuntimeError('Use a separate moon bin directory without Node.js for F-01')
    for repeat in (1, 2):
        row = diagnose('no-node-' + str(repeat), 2, 'js', repeat=repeat, env=no_node)
        target = row.get('report', {}).get('targets', [{}])[0]
        row['passed'] &= (target.get('status') == 'INFRA_ERROR' and 'Node.js' in target.get('detail', '')
                          and 'trial_1' not in json.dumps(target.get('trial_log')))
    diagnose('compile-only', 10, 'js', cmd='moon check --target {target}', env=no_node)

    test_file = client / 'main_test.mbt'
    test_file.write_text('test "answer" { assert_eq(@mini.answer(), 42) }\n')
    test_cmd = 'moon test --target {target}'
    diagnose('node-test-control', 10, 'js', cmd=test_cmd)
    row = diagnose('no-node-test', 2, 'js', cmd=test_cmd, repeat=2, env=no_node)
    target = row.get('report', {}).get('targets', [{}])[0]
    row['passed'] &= target.get('status') == 'INFRA_ERROR' and 'Node.js' in target.get('detail', '')
    run('no-node-gate', 2, 'check-pack', *common, '--target', 'js', '--consumer-cmd',
        test_cmd, '--out', 'no-node-gate', env=no_node)
    test_file.unlink()

    link = zipfile.ZipInfo('alias')
    link.create_system = 3
    link.external_attr = (stat.S_IFLNK | 0o777) << 16
    for label, item in [('duplicate', 'lib.mbt'), ('case', 'LIB.mbt'), ('link', link)]:
        name = label + '.zip'
        archive(name, item)
        run('diff-' + label, 15, 'diff', '--tree', 'lib', '--zip', name, '--json')
    for label, a, b, expected in [('latin', 'Ä', 'ä', 15), ('umlaut', 'Ö', 'ö', 15),
                                 ('sigma', 'Σ', 'σ', 15), ('distinct', '月', '日', 0)]:
        name = label + '.zip'
        archive(name, a + '.txt')
        with zipfile.ZipFile(root / name, 'a') as z:
            z.writestr(b + '.txt', b'other')
        run('diff-' + label, expected, 'diff', '--tree', 'lib', '--zip', name, '--json')
    diagnose('unicode-zip', 15, archive='sigma.zip')
    diagnose('duplicate-zip', 15, archive='duplicate.zip')

    base = diagnose('recover', 0, archive='missing.zip', extra=['--strategy', 'adaptive'])
    report = base['report']
    checks = report['targets'][0]['removal_checks']
    assert checks and checks[0]['path'] == 'helper.mbt'
    passing = next(i for i, trial in enumerate(report['targets'][0]['trial_log']) if trial['passed'])
    assert passing != checks[0]['trial_index']
    for label, value in [('valid', checks), ('deleted', None), ('empty', []),
                         ('duplicate', checks + checks), ('bad-index', [dict(checks[0], trial_index=999)]),
                         ('passing', [dict(checks[0], trial_index=passing)]),
                         ('wrong-change', [dict(checks[0], change='replace')]),
                         ('wrong-path', [dict(checks[0], path='other.mbt')]),
                         ('wrong-exit', [dict(checks[0], exit_code=0)])]:
        edited = copy.deepcopy(report)
        t = edited['targets'][0]
        if value is None:
            del t['removal_checks']
        else:
            t['removal_checks'] = value
        assert (edited == report) == (label == 'valid')
        (root / 'edit.json').write_text(json.dumps(edited))
        row = run('replay-' + label, 0 if label == 'valid' else 2,
                  'replay', '--report', 'edit.json', '--upstream', 'offline')
        if label != 'valid':
            row['passed'] &= 'removal_checks' in row['stdout'] + row['stderr']

    marker = root / 'late.txt'
    (client / 'sleep.mjs').write_text(
        'import {writeFileSync} from "node:fs";\n'
        'process.on("SIGTERM", () => {});\n'
        'setTimeout(() => writeFileSync(' + json.dumps(str(marker)) + ', "late"), 3000);\n'
        'setTimeout(() => process.exit(0), 6000);\n')
    row = diagnose('timeout', 2, cmd='node sleep.mjs {target}', extra=['--timeout-ms', '200'])
    time.sleep(max(0, 3.6 - row['ms'] / 1000))
    row['late_write'] = marker.exists()
    row['passed'] &= (not marker.exists() and row['ms'] < 3000
                      and 'timeout' in json.dumps(row.get('report', {})).lower())
    (client / 'sleep.mjs').unlink()

    with zipfile.ZipFile(root / 'unsafe.zip', 'w') as z:
        z.writestr('../invalid.mbt', 'invalid')
    diagnose('unsafe-no-manifest', 15, archive='unsafe.zip')
    outside = root / 'outside'
    outside.mkdir()
    alias = client / 'alias'
    if os.name == 'nt':
        subprocess.run(['cmd.exe', '/d', '/c', 'mklink', '/J', str(alias), str(outside)], check=True)
    else:
        alias.symlink_to(outside, target_is_directory=True)
    try:
        diagnose('consumer-escape', 15)
        run('gate-escape', 15, 'check-pack', *common, '--target', 'js', '--out', 'gate')
        run('replay-escape', 15, 'replay', '--report', 'recover/report.json', '--upstream', 'offline')
    finally:
        alias.rmdir() if os.name == 'nt' else alias.unlink()
    diagnose('wasm', 0, 'wasm', archive='missing.zip')
    run('gate-wasm', 2, 'check-pack', *common, '--target', 'wasm', '--out', 'gate-wasm')
    return rows


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('cli', type=Path)
    parser.add_argument('--log', type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='mpt-ds-') as temp:
        results = run_suite(args.cli.resolve(), Path(temp))
    if args.log:
        args.log.write_text(json.dumps(results, indent=2), encoding='utf-8')
    failed = [row['case'] for row in results if not row['passed']]
    if failed:
        raise SystemExit('Unexpected results: ' + ', '.join(failed))
    print('DS-01 regression checks passed:', len(results))
