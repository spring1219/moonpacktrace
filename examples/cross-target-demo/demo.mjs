import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { cpSync, existsSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { basename, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const example = fileURLToPath(new URL('.', import.meta.url))
const executable = resolve(process.argv[2] ?? '_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe')
const root = mkdtempSync(join(tmpdir(), 'moonpacktrace demo '))
// Keep the shipped source complete. Activate the omission rules only
// inside the disposable copy used to reproduce the packaging defect.
const tree = join(root, 'source library')
cpSync(join(example, 'library'), tree, { recursive: true })
cpSync(join(example, 'omitted-ranges.moonignore'), join(tree, '.moonignore'))
const brokenZip = join(example, 'omitted-ranges.zip')
const consumer = join(example, 'consumer')
const consumerOptions = [
  '--consumer', consumer, '--target', 'wasm-gc,native,js',
  '--consumer-cmd', 'moon run . --target {target}',
  '--repeat', '2', '--upstream', 'offline',
]

function run(args, expected = 0, cwd = root, env = process.env) {
  const result = spawnSync(executable, args, { cwd, env, encoding: 'utf8' })
  if (result.error) throw result.error
  if (result.status !== expected) {
    throw new Error(`${args[0]}: expected exit ${expected}, got ${result.status}\n${result.stdout}${result.stderr}`)
  }
  return result.stdout
}

function loadJson(path) {
  return JSON.parse(readFileSync(path, 'utf8'))
}

function addIgnoredDecoys(library, ignoreRules = '') {
  for (let index = 1; index <= 6; index++) {
    writeFileSync(join(library, `a_decoy_${index}.txt`), 'irrelevant to the consumer\n')
  }
  writeFileSync(join(library, '.moonignore'), `${ignoreRules}a_decoy_*.txt\n`)
}

const help = run(['--help'])
assert.match(help, /check-pack also runs moon package/)
assert.match(help, /PACK_VERIFIED/)
assert.match(help, /replay +--report[^]*--timeout-ms/)
const invalidOut = join(root, 'invalid arguments')
const base = ['--tree', tree, '--consumer', consumer, '--out', invalidOut]
for (const command of [['check-pack'], ['diagnose', '--zip', brokenZip]]) {
  for (const targets of ['js,', ',js', 'js,,native', 'js,  ', '', '  ']) {
    const flags = targets.trim() ? [] : ['--target', 'js']
    assert.match(run([...command, ...base, ...flags, '--target', targets], 2), /empty --target/)
  }
  assert.match(run([...command, ...base, '--target', 'js', '--consumer-cmd', 'moon run . --target native', '--consumer-cmd', 'moon test --target js'], 2), /duplicate option --consumer-cmd/)
}
assert.match(run(['replay', '--report', 'a', '--report', 'b'], 2), /duplicate option --report/)
assert.match(run(['diff', '--zip', 'a', '--zip', 'b'], 2), /duplicate option --zip/)
assert(!existsSync(invalidOut))

const diff = JSON.parse(run(['diff', '--zip', brokenZip, '--tree', tree, '--json']))
assert(diff.missing_candidates.includes('range_wasm.mbt'))
assert(diff.missing_candidates.includes('range_native.mbt'))
assert(diff.packaging_clues.some(clue =>
  clue.path === 'range_wasm.mbt' && clue.source_file === '.moonignore' && clue.line === 1))
assert(diff.remediation_hints.some(hint =>
  hint.path === 'range_native.mbt' && hint.action === 'review_ignore_rule' && hint.line === 2))
console.log('diff: found both omissions')

// Only wasm-gc and native fail against the historical ZIP, so diagnose exits 10.
const diagnosed = join(root, 'diagnosed')
const diagnosisOutput = run(['diagnose', '--zip', brokenZip, '--tree', tree, ...consumerOptions, '--out', diagnosed], 10)
assert.doesNotMatch(diagnosisOutput, /^::(?:warning|error)/m)
const diagnostic = loadJson(join(diagnosed, 'report.json'))
assert.deepEqual(diagnostic.targets.map(t => t.status), [
  'RECOVERED', 'RECOVERED', 'ORIGINAL_ALREADY_PASSES',
])
assert.deepEqual(diagnostic.targets.slice(0, 2).map(t => t.recovered_files), [
  ['range_wasm.mbt'], ['range_native.mbt'],
])
assert(diagnostic.targets.slice(0, 2).every(t => t.rollback_verified))
assert.deepEqual(diagnostic.replay_argv.slice(0, 3), ['moonpacktrace', 'replay', '--report'])
assert.equal(resolve(diagnostic.replay_argv[3]), join(diagnosed, 'report.json'))
assert.match(run([...diagnostic.replay_argv.slice(1), '--upstream', 'offline']), /REPLAY PASS/)
console.log('diagnose/replay: each failing backend recovered its own file; JS passed on the original ZIP')

const before = readdirSync(tree).sort()
const mismatched = join(root, 'mismatched gate')
assert.match(run([
  'check-pack', '--tree', tree, '--consumer', consumer, '--target', 'wasm-gc',
  '--consumer-cmd', 'moon run . --target js', '--out', mismatched, '--github-annotations',
], 2), /^::error::.*differs from consumer command target/m)
assert(!existsSync(mismatched))
const defective = join(root, 'defective library')
cpSync(tree, defective, { recursive: true })
addIgnoredDecoys(defective, readFileSync(join(defective, '.moonignore'), 'utf8'))
const blocked = join(root, 'blocked gate')
const blockedOutput = run([
  'check-pack', '--tree', defective, ...consumerOptions, '--strategy', 'adaptive',
  '--github-annotations', '--out', blocked,
], 20, root, { ...process.env, GITHUB_WORKSPACE: root })
assert.match(blockedOutput, /^::error::.*PACK_DEFECT_DIAGNOSED/m)
assert.match(blockedOutput, /^::warning file=defective library\/\.moonignore,line=1::/m)
assert.match(blockedOutput, /^::warning file=defective library\/\.moonignore,line=2::/m)
const packed = join(blocked, 'packed.zip')
const blockedReport = loadJson(join(blocked, 'report.json'))
assert.equal(blockedReport.pack_status, 'PACK_DEFECT_DIAGNOSED')
assert.equal(blockedReport.pack_exit_code, 20)
assert.equal(blockedReport.search_strategy, 'adaptive')
for (const target of blockedReport.targets.slice(0, 2)) {
  assert.equal(target.trials_used, 1)
  assert.equal(target.removal_checks.length, 1)
  const [check] = target.removal_checks
  assert.equal(check.path, target.recovered_files[0])
  assert.equal(check.change, 'add')
  assert.equal(target.trial_log[check.trial_index].phase, 'rollback')
  assert.equal(target.trial_log[check.trial_index].passed, false)
}
assert.deepEqual(blockedReport.targets[2].removal_checks, [])
assert.equal(blockedReport.packaging_clues.filter(clue => clue.path.startsWith('a_decoy_')).length, 6)
assert.deepEqual(
  blockedReport.remediation_hints,
  diff.remediation_hints.filter(h => h.path === 'range_native.mbt' || h.path === 'range_wasm.mbt'),
)
assert.doesNotMatch(blockedOutput, /^::warning[^\n]*a_decoy_/m)
const markdownReport = readFileSync(join(blocked, 'report.md'), 'utf8')
assert.match(markdownReport, /Suggested Packaging Checks/)
assert.match(markdownReport, /\.moonignore:2/)
assert(blockedReport.targets.every(t => t.target_verification === 'verified'))
assert.match(blockedReport.consumer_tree_sha256, /^[0-9a-f]{64}$/)
assert.equal(blockedReport.original_zip_sha256, createHash('sha256').update(readFileSync(packed)).digest('hex'))
assert(blockedReport.targets.every(t => t.trial_log.every(trial => trial.target_zip_fetches > 0)))
assert.deepEqual(readdirSync(tree).sort(), before)

const backfills = report => report.targets[0].trial_log.filter(t => t.phase === 'full_backfill')
const firstProbe = report => report.targets[0].trial_log.find(t => t.phase === 'adaptive_focus')
const inconsistent = join(root, 'edited.json')
for (const [edit, reason] of [
  [r => { delete r.replay_context_sha256 }, /replay_context_sha256/],
  [r => { delete r.diagnosis_mode }, /diagnosis_mode/],
  [r => { r.diagnosis_mode = 'missing-or-drifted' }, /replay_context_sha256/],
  [r => { r.budget = 999999 }, /replay_context_sha256/],
  [r => { r.targets.pop() }, /replay_context_sha256/],
  [r => { r.targets.shift() }, /replay_context_sha256/],
  [r => { r.targets[0].repro_commands = [] }, /repro_commands/],
  [r => { r.targets[0].target_verification = 'unverified' }, /pack_status/],
  [r => { firstProbe(r).phase = 'adaptive_trim' }, /replay_context_sha256/],
  [r => { delete r.replay_argv }, /replay_context_sha256/],
  [r => { r.replay_argv = [] }, /replay_argv/],
  [r => { r.replay_argv = null }, /replay_argv/],
  [r => { r.zip_path = '' }, /input path/],
  [r => { r.tree_path = '' }, /input path/],
  [r => { r.consumer_path = '' }, /input path/],
  [r => { r.pack_status = 'PACK_VERIFIED'; r.pack_exit_code = 0 }, /pack_status/],
  [r => { delete r.pack_exit_code }, /pack_exit_code/],
  [r => { r.targets[0].exit_code = 11 }, /exit_code/],
  [r => { r.schema_version = '1.1' }, /schema_version/],
  [r => { r.schema_version = '1.0'; r.tool_version = '0.1.0' }, /schema_version/],
  [r => { firstProbe(r).added_files = ['outside.mbt'] }, /probe/],
  [r => { firstProbe(r).added_files = [] }, /probe/],
  [r => { firstProbe(r).added_files.push(firstProbe(r).added_files[0]) }, /probe/],
  [r => { firstProbe(r).zip_sha256 = '1'.repeat(64) }, /probe/],
  [r => { firstProbe(r).phase = 'ddmin_probe' }, /probe/],
  [r => { firstProbe(r).passed = false; firstProbe(r).exit_code = 1 }, /probe/],
  [r => { r.targets[0].removal_checks[0].trial_index = 999 }, /removal_checks/],
  [r => { r.targets[0].removal_checks[0].change = 'replace' }, /removal_checks/],
  [r => { r.targets[0].removal_checks = [] }, /removal_checks/],
  [r => { r.targets[2].removal_checks = r.targets[0].removal_checks }, /removal_checks/],
  [r => { r.targets[0].trials_used++ }, /trial_log/],
  [r => { r.targets[0].trial_log.find(t => t.phase === 'full_backfill').phase = 'other' }, /trial_log/],
  [r => { backfills(r)[0].added_files = [] }, /full_backfill/],
  [r => { backfills(r)[0].added_files.pop() }, /full_backfill/],
  [r => { backfills(r)[0].added_files[0] = backfills(r)[0].added_files[1] }, /full_backfill/],
  [r => { backfills(r)[0].zip_sha256 = r.original_zip_sha256 }, /full_backfill/],
  [r => { backfills(r)[1].zip_sha256 = '0'.repeat(64) }, /full_backfill/],
  [r => { for (const t of backfills(r)) t.zip_sha256 = '0'.repeat(64) }, /full_backfill/],
  [r => { r.targets[0].trial_log.at(-2).zip_sha256 = r.original_zip_sha256 }, /trial_log/],
  [r => { r.targets[2].trial_log[0].passed = false }, /ORIGINAL_ALREADY_PASSES/],
  [r => { r.targets[2].rollback_verified = true }, /recovery fields/],
  [r => { r.targets[0].rollback_verified = false }, /rollback_verified/],
  [r => { r.targets[0].recovered_files.push(r.targets[0].recovered_files[0]) }, /duplicate recovery path/],
  [r => { r.targets[0].trial_log = [] }, /trial_log/],
  [r => { r.targets[0].trial_log.at(-1).passed = true }, /trial_log/],
]) {
  const edited = structuredClone(blockedReport)
  edit(edited)
  writeFileSync(inconsistent, JSON.stringify(edited))
  assert.match(run(['replay', '--report', inconsistent, '--upstream', 'offline'], 2), reason)
}

const moved = join(root, 'relocated inputs')
cpSync(blocked, moved, { recursive: true })
cpSync(defective, join(moved, 'library'), { recursive: true })
cpSync(consumer, join(moved, 'consumer'), { recursive: true })
const replay = run([
  'replay', '--report', 'report.json', '--zip', 'packed.zip',
  '--tree', 'library', '--consumer', 'consumer', '--upstream', 'offline',
], 0, moved)
assert.match(replay, /REPLAY PASS/)
assert.match(replay, /consumer_binding: matched/)
assert.match(replay, /partial replay/)
if (process.env.MPT_REPLAY_EXPORT) {
  cpSync(moved, process.env.MPT_REPLAY_EXPORT, { recursive: true, force: false, errorOnExist: true })
}
console.log('check-pack: blocked the defective ZIP (20) and replayed it from relocated inputs')

const healthy = join(root, 'healthy library')
cpSync(tree, healthy, { recursive: true, filter: path => basename(path) !== '.moonignore' })
addIgnoredDecoys(healthy)
const verified = join(root, 'verified gate')
const healthyOutput = run([
  'check-pack', '--tree', healthy, ...consumerOptions, '--github-annotations', '--out', verified,
])
assert.doesNotMatch(healthyOutput, /^::(?:warning|error)/m)
const verifiedReport = loadJson(join(verified, 'report.json'))
assert.equal(verifiedReport.pack_status, 'PACK_VERIFIED')
assert.equal(verifiedReport.pack_exit_code, 0)
assert.equal(verifiedReport.replay_argv, undefined)
assert(verifiedReport.targets.every(t => t.repro_commands.length === 0))
assert.equal(verifiedReport.packaging_clues.filter(clue => clue.path.startsWith('a_decoy_')).length, 6)
assert.deepEqual(verifiedReport.remediation_hints, [])
assert.doesNotMatch(readFileSync(join(verified, 'report.md'), 'utf8'), /Suggested Packaging Checks/)
assert(verifiedReport.targets.every(t => t.status === 'ORIGINAL_ALREADY_PASSES'))
console.log(`check-pack: verified the repaired release on all three backends (0). Reports are in ${root}`)

const overflowOutput = join(root, 'overflow gate')
for (const [flag, value] of [
  ['--budget', '2147483648'],
  ['--budget', '4294967297'],
  ['--repeat', '4294967297'],
  ['--timeout-ms', '4294967297'],
]) {
  assert.match(run([
    'check-pack', '--tree', healthy, ...consumerOptions, flag, value, '--out', overflowOutput,
  ], 2), new RegExp(`integer out of range for ${flag}`))
}
assert(!existsSync(overflowOutput))
assert.match(run(['diagnose', '--budget', '0'], 2), /--budget must be > 0/)
assert.match(run(['diagnose', '--budget', '2147483647'], 2), /requires --zip/)

const duplicateOutput = join(root, 'duplicate target')
for (const targetFlags of [
  ['--target', 'wasm-gc,wasm-gc'],
  ['--target', 'wasm-gc', '--target', 'wasm-gc'],
]) {
  const args = [
    '--tree', healthy, '--consumer', consumer, ...targetFlags,
    '--consumer-cmd', 'moon run . --target {target}', '--out', duplicateOutput,
  ]
  assert.match(run(['check-pack', ...args], 2), /duplicate declared --target: wasm-gc/)
  assert.match(run(['diagnose', '--zip', brokenZip, ...args], 2), /duplicate declared --target: wasm-gc/)
}
assert(!existsSync(duplicateOutput))

const dryRunOutput = join(root, 'dry run gate')
assert.match(run([
  'check-pack', '--tree', defective, '--consumer', consumer, '--target', 'wasm-gc',
  '--consumer-cmd', 'moon test --target {target} --dry-run', '--out', dryRunOutput,
], 2), /previews or does not execute/)
assert(!existsSync(dryRunOutput))
