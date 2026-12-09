import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { cpSync, existsSync, mkdtempSync, readFileSync, readdirSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { basename, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const example = fileURLToPath(new URL('.', import.meta.url))
const executable = resolve(process.argv[2] ?? '_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe')
const root = mkdtempSync(join(tmpdir(), 'moonpacktrace demo '))
const tree = join(example, 'library')
const brokenZip = join(example, 'omitted-ranges.zip')
const consumer = join(example, 'consumer')
const consumerOptions = [
  '--consumer', consumer, '--target', 'wasm-gc,native,js',
  '--consumer-cmd', 'moon run . --target {target}',
  '--repeat', '2', '--upstream', 'offline',
]

function run(args, expected = 0, cwd = root) {
  const result = spawnSync(executable, args, { cwd, encoding: 'utf8' })
  if (result.error) throw result.error
  if (result.status !== expected) {
    throw new Error(`${args[0]}: expected exit ${expected}, got ${result.status}\n${result.stdout}${result.stderr}`)
  }
  return result.stdout
}

function loadJson(path) {
  return JSON.parse(readFileSync(path, 'utf8'))
}

const diff = JSON.parse(run(['diff', '--zip', brokenZip, '--tree', tree, '--json']))
assert(diff.missing_candidates.includes('range_wasm.mbt'))
assert(diff.missing_candidates.includes('range_native.mbt'))
console.log('diff: found both omissions')

// Only wasm-gc and native fail against the historical ZIP, so diagnose exits 10.
const diagnosed = join(root, 'diagnosed')
run(['diagnose', '--zip', brokenZip, '--tree', tree, ...consumerOptions, '--out', diagnosed], 10)
const diagnostic = loadJson(join(diagnosed, 'report.json'))
assert.deepEqual(diagnostic.targets.map(t => t.status), [
  'RECOVERED', 'RECOVERED', 'ORIGINAL_ALREADY_PASSES',
])
assert.deepEqual(diagnostic.targets.slice(0, 2).map(t => t.recovered_files), [
  ['range_wasm.mbt'], ['range_native.mbt'],
])
assert(diagnostic.targets.slice(0, 2).every(t => t.rollback_verified))
assert.match(run(['replay', '--report', join(diagnosed, 'report.json'), '--upstream', 'offline']), /REPLAY PASS/)
console.log('diagnose/replay: each failing backend recovered its own file; JS passed on the original ZIP')

const before = readdirSync(tree).sort()
const mismatched = join(root, 'mismatched gate')
assert.match(run([
  'check-pack', '--tree', tree, '--consumer', consumer, '--target', 'wasm-gc',
  '--consumer-cmd', 'moon run . --target js', '--out', mismatched,
], 2), /differs from consumer command target/)
assert(!existsSync(mismatched))
const blocked = join(root, 'blocked gate')
run(['check-pack', '--tree', tree, ...consumerOptions, '--out', blocked], 20)
const packed = join(blocked, 'packed.zip')
const blockedReport = loadJson(join(blocked, 'report.json'))
assert.equal(blockedReport.pack_status, 'PACK_DEFECT_DIAGNOSED')
assert.equal(blockedReport.pack_exit_code, 20)
assert(blockedReport.targets.every(t => t.target_verification === 'verified'))
assert.match(blockedReport.consumer_tree_sha256, /^[0-9a-f]{64}$/)
assert.equal(blockedReport.original_zip_sha256, createHash('sha256').update(readFileSync(packed)).digest('hex'))
assert(blockedReport.targets.every(t => t.trial_log.every(trial => trial.target_zip_fetches > 0)))
assert.deepEqual(readdirSync(tree).sort(), before)

const moved = join(root, 'relocated inputs')
cpSync(blocked, moved, { recursive: true })
cpSync(tree, join(moved, 'library'), { recursive: true })
cpSync(consumer, join(moved, 'consumer'), { recursive: true })
const replay = run([
  'replay', '--report', 'report.json', '--zip', 'packed.zip',
  '--tree', 'library', '--consumer', 'consumer', '--upstream', 'offline',
], 0, moved)
assert.match(replay, /REPLAY PASS/)
assert.match(replay, /consumer_binding: matched/)
console.log('check-pack: blocked the defective ZIP (20) and replayed it from relocated inputs')

const healthy = join(root, 'healthy library')
cpSync(tree, healthy, { recursive: true, filter: path => basename(path) !== '.moonignore' })
const verified = join(root, 'verified gate')
run(['check-pack', '--tree', healthy, ...consumerOptions, '--out', verified])
const verifiedReport = loadJson(join(verified, 'report.json'))
assert.equal(verifiedReport.pack_status, 'PACK_VERIFIED')
assert.equal(verifiedReport.pack_exit_code, 0)
assert(verifiedReport.targets.every(t => t.status === 'ORIGINAL_ALREADY_PASSES'))
console.log(`check-pack: verified the repaired release on all three backends (0). Reports are in ${root}`)
