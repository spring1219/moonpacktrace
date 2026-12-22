///|

///|
async fn make_test_root(name : String) -> String {
  let dir = join_path("_build/mpt_acc_tmp", name + "_" + @env.now().to_string())
  safe_rmdir(dir)
  @fs.mkdir(dir, recursive=true, allow_exist=true)
  @fs.realpath(dir)
}

///|
async fn write_text(path : String, content : String) -> Unit {
  @fs.write_file(path, content, create_mode=CreateOrTruncate)
}

///|
async fn write_bytes(path : String, content : Bytes) -> Unit {
  @fs.write_file(path, content, create_mode=CreateOrTruncate)
}

///|
fn str_to_bytes(s : String) -> Bytes {
  let arr : Array[Byte] = []
  for c in s.to_array() {
    arr.push(c.to_int().to_byte())
  }
  Bytes::from_array(arr)
}

///|
fn replace_str_once(s : String, needle : String, repl : String) -> String {
  let parts : Array[String] = []
  for p in s.split(needle) {
    parts.push(p.to_owned())
  }
  if parts.length() < 2 {
    return s
  }
  let sb = StringBuilder()
  sb.write_string(parts[0])
  sb.write_string(repl)
  for i = 1; i < parts.length(); i = i + 1 {
    if i > 1 {
      sb.write_string(needle)
    }
    sb.write_string(parts[i])
  }
  sb.to_string()
}

///|
async fn setup_dual_missing_fixture(
  root : String,
  include_parts_in_zip : Bool,
  stale_part_x_in_zip : Bool,
  break_consumer : Bool,
) -> (String, String, String) {
  let tree_dir = join_path(root, "tree")
  let consumer_dir = join_path(root, "consumer")
  let zip_path = join_path(root, "demo_alpha.zip")
  @fs.mkdir(join_path(tree_dir, "_build"), recursive=true, allow_exist=true)
  @fs.mkdir(consumer_dir, recursive=true, allow_exist=true)

  let mod_content = "name = \"demo/alpha\"\nversion = \"0.1.0\"\n"
  let pkg_content = ""
  // Error only references unbound symbols (no file path leaked!)
  let entry_content = "pub fn compute() -> Int { hidden_part_one() + hidden_part_two() }\n"
  let part_x_content = "fn hidden_part_one() -> Int { 20 }\n"
  let part_y_content = "fn hidden_part_two() -> Int { 22 }\n"

  write_text(join_path(tree_dir, "moon.mod"), mod_content)
  write_text(join_path(tree_dir, "moon.pkg"), pkg_content)
  write_text(join_path(tree_dir, "entry.mbt"), entry_content)
  write_text(join_path(tree_dir, "part_x.mbt"), part_x_content)
  write_text(join_path(tree_dir, "part_y.mbt"), part_y_content)
  // 20 decoy files including misleading names + _build noise
  write_text(
    join_path(tree_dir, "hidden_part_one_fake.mbt"),
    "fn unrelated_fake_one() -> Int { 1 }\n",
  )
  for i = 0; i < 19; i = i + 1 {
    write_text(
      join_path(tree_dir, "decoy_" + i.to_string() + ".mbt"),
      "fn decoy_fn_" + i.to_string() + "() -> Int { " + i.to_string() + " }\n",
    )
  }
  write_text(
    join_path(join_path(tree_dir, "_build"), "stale_noise.mbt"),
    "junk",
  )

  let zip_entries : Array[(String, Bytes)] = [
    ("moon.mod", str_to_bytes(mod_content)),
    ("moon.pkg", str_to_bytes(pkg_content)),
    ("entry.mbt", str_to_bytes(entry_content)),
  ]
  if include_parts_in_zip {
    zip_entries.push(("part_x.mbt", str_to_bytes(part_x_content)))
    zip_entries.push(("part_y.mbt", str_to_bytes(part_y_content)))
  } else if stale_part_x_in_zip {
    // Stale content for part_x.mbt (already in ZIP!), while part_y.mbt is present too
    zip_entries.push(
      ("part_x.mbt", str_to_bytes("fn hidden_part_one() -> Int { 0 }\n")),
    )
    zip_entries.push(("part_y.mbt", str_to_bytes(part_y_content)))
  }
  let (zbytes, _) = @core.build_zip_from_entries(zip_entries).unwrap()
  write_bytes(zip_path, zbytes)

  write_text(
    join_path(consumer_dir, "moon.mod"),
    "name = \"demo/app\"\nversion = \"0.1.0\"\nimport {\n  \"demo/alpha@0.1.0\",\n}\n",
  )
  write_text(
    join_path(consumer_dir, "moon.pkg"),
    "import {\n  \"demo/alpha\",\n}\npkgtype(kind: \"executable\")\n",
  )
  let main_src = if break_consumer {
    "fn main {\n  let v = @alpha.compute()\n  if v != 9999 { abort(\"broken consumer expectation\") }\n}\n"
  } else {
    "fn main {\n  let v = @alpha.compute()\n  if v != 42 { abort(\"wrong value: \" + v.to_string()) }\n  println(\"OK=42\")\n}\n"
  }
  write_text(join_path(consumer_dir, "main.mbt"), main_src)
  (zip_path, tree_dir, consumer_dir)
}

///|
async test "acceptance 1: dual missing + 20 decoys on wasm-gc and native + replay + digest/cmd rejection" {
  let root = make_test_root("mpt-acc1-")
  let (zip_path, tree_dir, consumer_dir) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  let out_dir = join_path(root, "out")
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc", "native"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 40,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir,
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 0)
  assert_eq(report.targets.length(), 2)
  assert_true(report.excluded_noise_paths.contains("_build"))
  for t in report.targets {
    assert_eq(t.status, @core.TargetStatus::Recovered)
    assert_eq(t.recovered_files, ["part_x.mbt", "part_y.mbt"])
    assert_true(t.rollback_verified)
    assert_true(t.cold_installs >= 6)
    let verified = t.trial_log.filter(trial => trial.phase == "reverify")
    assert_eq(verified.length(), cfg.repeat)
    for trial in verified {
      assert_true(trial.passed && trial.target_zip_fetches > 0)
      assert_eq(trial.zip_sha256, t.recovered_zip_sha256)
    }
  }

  // Independent replay must PASS
  let rep_path = join_path(out_dir, "report.json")
  let (rc_ok, msg_ok) = run_replay(
    rep_path,
    Some(2),
    "offline",
    None,
    None,
    120000,
  )
  assert_eq(rc_ok, 0)
  assert_true(msg_ok.contains("REPLAY PASS"))

  // Replay MUST reject tampered original ZIP SHA-256
  let raw_json = @fs.read_file(rep_path).text()
  let bad_sha_path = join_path(root, "report_bad_sha.json")
  let tampered_sha = replace_str_once(
    raw_json,
    report.original_zip_sha256,
    "0000000000000000000000000000000000000000000000000000000000000000",
  )
  write_text(bad_sha_path, tampered_sha)
  let (rc_bad_sha, msg_bad_sha) = run_replay(
    bad_sha_path,
    Some(1),
    "offline",
    None,
    None,
    120000,
  )
  assert_eq(rc_bad_sha, 2)
  assert_true(msg_bad_sha.contains("SHA-256 mismatch"))

  // Replay MUST refuse untrusted custom consumer_cmd without --trust-report-cmd
  let bad_cmd_path = join_path(root, "report_custom_cmd.json")
  let tampered_cmd = replace_str_once(
    raw_json, "moon run . --target wasm-gc", "echo untrusted_cmd",
  )
  write_text(bad_cmd_path, tampered_cmd)
  let (rc_bad_cmd, msg_bad_cmd) = run_replay(
    bad_cmd_path,
    Some(1),
    "offline",
    None,
    None,
    120000,
  )
  assert_eq(rc_bad_cmd, 2)
  assert_true(msg_bad_cmd.contains("refused untrusted custom consumer_cmd"))

  safe_rmdir(root)
}

///|
async test "acceptance 2: healthy original ZIP returns ORIGINAL_ALREADY_PASSES (exit 10)" {
  let root = make_test_root("mpt-acc2-")
  let (zip_path, tree_dir, consumer_dir) = setup_dual_missing_fixture(
    root, true, false, false,
  )
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 20,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 10)
  assert_eq(report.targets[0].status, @core.TargetStatus::OriginalAlreadyPasses)
  assert_eq(report.targets[0].trials_used, 0)
  // A healthy report remains ineligible even after its inputs have moved away.
  let work = join_path(root, "replay-work")
  let replay = run_replay(
    join_path(cfg.out_dir, "report.json"),
    None,
    "offline",
    None,
    Some(work),
    120000,
    zip_override=join_path(root, "absent.zip"),
  )
  assert_eq(
    replay,
    (2, "replay failed: report contains no RECOVERED targets to replay"),
  )
  assert_false(@fs.exists(work))
  safe_rmdir(root)
}

///|
async test "acceptance 3: full backfill still fails returns FULL_BACKFILL_FAILED (exit 11)" {
  let root = make_test_root("mpt-acc3-")
  let (zip_path, tree_dir, consumer_dir) = setup_dual_missing_fixture(
    root, false, false, true,
  )
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 20,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 11)
  assert_eq(report.targets[0].status, @core.TargetStatus::FullBackfillFailed)
  assert_true(report.targets[0].recovered_files.is_empty())
  safe_rmdir(root)
}

///|
async test "acceptance 4: content-drifted stale file is reported and NOT replaced" {
  let root = make_test_root("mpt-acc4-")
  let (zip_path, tree_dir, consumer_dir) = setup_dual_missing_fixture(
    root, false, true, false,
  )
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 20,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.content_drifted_paths, ["part_x.mbt"])
  assert_eq(report.overall_exit_code(), 11)
  assert_eq(report.targets[0].status, @core.TargetStatus::FullBackfillFailed)
  assert_true(report.targets[0].recovered_files.is_empty())
  safe_rmdir(root)
}

///|
async test "acceptance 5: unsafe path traversal and colliding ZIP entries rejected (exit 15)" {
  let root = make_test_root("mpt-acc5-")
  let (_, tree_dir, consumer_dir) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  let bad_zip = join_path(root, "bad_collision.zip")
  let (zbytes, _) = @core.build_zip_from_entries([
    ("moon.mod", str_to_bytes("name = \"demo/alpha\"\nversion = \"0.1.0\"\n")),
    ("moon.pkg", str_to_bytes("")),
    ("entry.mbt", str_to_bytes("pub fn compute() -> Int { 42 }\n")),
    ("./entry.mbt", str_to_bytes("pub fn compute() -> Int { 0 }\n")),
  ]).unwrap()
  write_bytes(bad_zip, zbytes)
  let cfg : RunConfig = {
    zip_path: bad_zip,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 10,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 15)
  assert_eq(report.targets[0].status, @core.TargetStatus::UnsafePathRejected)
  assert_false(report.rejected_unsafe_paths.is_empty())

  let unwritable = run_diagnose_with_code({ ..cfg, out_dir: bad_zip, })
  assert_true(unwritable is Err((15, message)) && message.contains("failed to"))

  let blocked = join_path(root, "blocked")
  @fs.mkdir(join_path(blocked, "report.md"), recursive=true)
  let previous = join_path(blocked, "report.json")
  write_text(previous, "previous report")
  assert_true(
    run_diagnose_with_code({ ..cfg, out_dir: blocked, }) is Err((15, _)),
  )
  assert_eq(@fs.read_file(previous).text(), "previous report")
  assert_false(@fs.exists(join_path(blocked, ".mpt-publish")))

  // Also test escaping symlink in tree when OS permits symlink creation
  let outside = join_path(root, "outside_secret.txt")
  write_text(outside, "top secret")
  let link_path = join_path(tree_dir, "escape_link.mbt")
  let linked = try {
    @fs.symlink(target=outside, link_path)
    true
  } catch {
    _ => false
  }
  if linked {
    let scanned = scan_source_tree(tree_dir).unwrap()
    assert_false(scanned.unsafe_paths.is_empty())
    assert_false(scanned.files.contains("escape_link.mbt"))
  }
  safe_rmdir(root)
}

///|
async test "acceptance 6: tight budget returns BUDGET_EXHAUSTED (exit 12), never RECOVERED" {
  let root = make_test_root("mpt-acc6-")
  let (zip_path, tree_dir, consumer_dir) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 1,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 12)
  assert_eq(report.targets[0].status, @core.TargetStatus::BudgetExhausted)
  assert_true(report.targets[0].recovered_files.is_empty())
  assert_false(report.targets[0].unconverged_passing_subset.is_empty())
  safe_rmdir(root)
}

///|
async test "acceptance 7: flaky oracle (exit 13) and rollback failure (exit 14) never report RECOVERED" {
  let root = make_test_root("mpt-acc7-")
  // Build a tiny 1-missing-file package so ddmin finishes in 0 probes after full backfill!
  let tree_dir = join_path(root, "tree")
  let consumer_dir = join_path(root, "consumer")
  let zip_path = join_path(root, "one.zip")
  @fs.mkdir(tree_dir, recursive=true, allow_exist=true)
  @fs.mkdir(consumer_dir, recursive=true, allow_exist=true)
  let mod_s = "name = \"demo/one\"\nversion = \"0.1.0\"\n"
  write_text(join_path(tree_dir, "moon.mod"), mod_s)
  write_text(join_path(tree_dir, "moon.pkg"), "")
  write_text(join_path(tree_dir, "a.mbt"), "pub fn val() -> Int { helper() }\n")
  write_text(join_path(tree_dir, "b.mbt"), "fn helper() -> Int { 7 }\n")
  let (zb, _) = @core.build_zip_from_entries([
    ("moon.mod", str_to_bytes(mod_s)),
    ("moon.pkg", str_to_bytes("")),
    ("a.mbt", str_to_bytes("pub fn val() -> Int { helper() }\n")),
  ]).unwrap()
  write_bytes(zip_path, zb)
  write_text(
    join_path(consumer_dir, "moon.mod"),
    "name = \"demo/c\"\nversion = \"0.1.0\"\nimport { \"demo/one@0.1.0\" }\n",
  )
  write_text(
    join_path(consumer_dir, "moon.pkg"),
    "import { \"demo/one\" }\npkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(consumer_dir, "main.mbt"),
    "fn main { println(@one.val()) }\n",
  )

  // Flaky baseline: 1st run creates marker and exits 0; 2nd run sees marker and exits 1 (both fetch target zip via moon check)
  let flaky_marker = join_path(root, "flaky.flag")
  let flaky_cmd = match @async.platform {
    Windows => {
      let win_m = flaky_marker.replace_all(old="/", new="\\")
      let bat = join_path(root, "flaky.cmd")
      write_text(
        bat,
        "@echo off\r\nmoon check --target %1 >nul 2>&1\r\nif exist \"" +
        win_m +
        "\" (\r\n  exit /b 1\r\n)\r\necho x> \"" +
        win_m +
        "\"\r\nexit /b 0\r\n",
      )
      "cmd.exe /C \"" + bat.replace_all(old="/", new="\\") + "\" {target}"
    }
    _ => {
      let sh = join_path(root, "flaky.sh")
      write_text(
        sh,
        "#!/bin/sh\nmoon check --target \"$1\" >/dev/null 2>&1 || true\nif [ -f \"" +
        flaky_marker +
        "\" ]; then exit 1; else touch \"" +
        flaky_marker +
        "\"; exit 0; fi\n",
      )
      "/bin/sh \"" + sh + "\" {target}"
    }
  }
  let cfg_flaky : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: flaky_cmd,
    budget: 10,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out_flaky"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let rep_flaky = run_diagnose(cfg_flaky).unwrap()
  assert_eq(rep_flaky.overall_exit_code(), 13)
  assert_eq(rep_flaky.targets[0].status, @core.TargetStatus::FlakyOracle)
  assert_false(rep_flaky.targets[0].consumer_target_verified)
  assert_true(rep_flaky.targets[0].recovered_files.is_empty())

  // Rollback failure: with repeat=1 and 1 missing file:
  // call 1 = original baseline (fails naturally via moon run)
  // call 2 = full backfill (passes naturally, creates marker!)
  // call 3 = reverify (passes naturally)
  // call 4 = rollback (marker exists -> forces exit 0 so rollback fails to reproduce!)
  let rb_marker = join_path(root, "rb.flag")
  let rb_cmd = match @async.platform {
    Windows => {
      let win_m = rb_marker.replace_all(old="/", new="\\")
      let bat = join_path(root, "rb.cmd")
      write_text(
        bat,
        "@echo off\r\nmoon run . --target %1\r\nif errorlevel 1 (\r\n  if exist \"" +
        win_m +
        "\" (\r\n    exit /b 0\r\n  )\r\n  exit /b 1\r\n)\r\necho x> \"" +
        win_m +
        "\"\r\nexit /b 0\r\n",
      )
      "cmd.exe /C \"" + bat.replace_all(old="/", new="\\") + "\" {target}"
    }
    _ => {
      let sh = join_path(root, "rb.sh")
      write_text(
        sh,
        "#!/bin/sh\nif moon run . --target \"$1\"; then\n  touch \"" +
        rb_marker +
        "\"\n  exit 0\nelif [ -f \"" +
        rb_marker +
        "\" ]; then\n  exit 0\nelse\n  exit 1\nfi\n",
      )
      "/bin/sh \"" + sh + "\" {target}"
    }
  }
  let cfg_rb : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: rb_cmd,
    budget: 10,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out_rb"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let rep_rb = run_diagnose(cfg_rb).unwrap()
  assert_eq(rep_rb.overall_exit_code(), 14)
  assert_eq(rep_rb.targets[0].status, @core.TargetStatus::RollbackCheckFailed)
  assert_false(rep_rb.targets[0].rollback_verified)
  assert_true(rep_rb.targets[0].recovered_files.is_empty())

  safe_rmdir(root)
}

///|
async test "acceptance 8: unconsumed target package returns INFRA_ERROR (exit 2)" {
  let root = make_test_root("mpt-acc8-")
  let (zip_path, tree_dir, _) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  let unlinked_consumer = join_path(root, "unlinked_consumer")
  @fs.mkdir(unlinked_consumer, recursive=true, allow_exist=true)
  write_text(
    join_path(unlinked_consumer, "moon.mod"),
    "name = \"demo/unrelated\"\nversion = \"0.1.0\"\n",
  )
  write_text(
    join_path(unlinked_consumer, "moon.pkg"),
    "pkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(unlinked_consumer, "main.mbt"),
    "fn main { println(\"never imported target\") }\n",
  )
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: unlinked_consumer,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 10,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 2)
  assert_eq(report.targets[0].status, @core.TargetStatus::InfraError)
  assert_true(report.targets[0].detail.contains("was NOT fetched"))
  safe_rmdir(root)
}

///|
async test "acceptance 9: transitive dependency served via local upstream-cache" {
  let root = make_test_root("mpt-acc9-")
  let upstream_cache = join_path(root, "upstream_registry")
  let idx_dir = join_path(
    join_path(join_path(upstream_cache, "index"), "user"),
    "demo",
  )
  let zip_cache_dir = join_path(
    join_path(join_path(upstream_cache, "cache"), "demo"),
    "dep",
  )
  @fs.mkdir(idx_dir, recursive=true, allow_exist=true)
  @fs.mkdir(zip_cache_dir, recursive=true, allow_exist=true)

  // Build transitive dependency demo/dep@0.1.0
  let dep_mod = "name = \"demo/dep\"\nversion = \"0.1.0\"\n"
  let (dep_zip, dep_sha) = @core.build_zip_from_entries([
    ("moon.mod", str_to_bytes(dep_mod)),
    ("moon.pkg", str_to_bytes("")),
    ("dep.mbt", str_to_bytes("pub fn base_bonus() -> Int { 100 }\n")),
  ]).unwrap()
  let dep_manifest = @core.parse_moon_mod(dep_mod).unwrap()
  write_text(
    join_path(idx_dir, "dep.index"),
    @core.build_index_line(dep_manifest, dep_sha) + "\n",
  )

  // Build target package demo/mainlib@0.1.0 depending on demo/dep@0.1.0 and missing extra.mbt
  let tree_dir = join_path(root, "tree")
  let consumer_dir = join_path(root, "consumer")
  let target_zip = join_path(root, "mainlib.zip")
  @fs.mkdir(tree_dir, recursive=true, allow_exist=true)
  @fs.mkdir(consumer_dir, recursive=true, allow_exist=true)

  let t_mod = "name = \"demo/mainlib\"\nversion = \"0.1.0\"\nimport { \"demo/dep@0.1.0\" }\n"
  let t_pkg = "import { \"demo/dep\" }\n"
  let t_lib = "pub fn total() -> Int { @dep.base_bonus() + hidden_offset() }\n"
  let t_extra = "fn hidden_offset() -> Int { 23 }\n"
  write_text(join_path(tree_dir, "moon.mod"), t_mod)
  write_text(join_path(tree_dir, "moon.pkg"), t_pkg)
  write_text(join_path(tree_dir, "lib.mbt"), t_lib)
  write_text(join_path(tree_dir, "extra.mbt"), t_extra)
  write_text(join_path(tree_dir, "decoy_trans.mbt"), "fn nope() -> Int { 0 }\n")

  let (tz_bytes, _) = @core.build_zip_from_entries([
    ("moon.mod", str_to_bytes(t_mod)),
    ("moon.pkg", str_to_bytes(t_pkg)),
    ("lib.mbt", str_to_bytes(t_lib)),
  ]).unwrap()
  write_bytes(target_zip, tz_bytes)

  write_text(
    join_path(consumer_dir, "moon.mod"),
    "name = \"demo/trans_app\"\nversion = \"0.1.0\"\nimport { \"demo/mainlib@0.1.0\" }\n",
  )
  write_text(
    join_path(consumer_dir, "moon.pkg"),
    "import { \"demo/mainlib\" }\npkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(consumer_dir, "main.mbt"),
    "fn main { if @mainlib.total() != 123 { abort(\"bad total\") }; println(\"123\") }\n",
  )

  let cfg : RunConfig = {
    zip_path: target_zip,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 20,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: Some(upstream_cache),
    work_dir: None,
    out_dir: join_path(root, "out"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let miss = run_diagnose(cfg).unwrap()
  assert_eq(miss.targets[0].status, @core.TargetStatus::InfraError)
  assert_eq(miss.targets[0].cold_installs, 1)
  assert_true(miss.targets[0].detail.contains("demo/dep/0.1.0.zip"))
  write_bytes(join_path(zip_cache_dir, "0.1.0.zip"), dep_zip)
  let index = join_path(idx_dir, "dep.index")
  let saved = join_path(idx_dir, "dep.saved")
  @fs.rename(index, saved)
  let missing_index = run_diagnose(cfg).unwrap().targets[0]
  assert_eq(missing_index.status, @core.TargetStatus::InfraError)
  assert_true(missing_index.detail.contains("index/user/demo/dep.index"))
  assert_true(missing_index.detail.contains("MOON_REGISTRY_API=0"))
  assert_false(missing_index.detail.contains("was NOT fetched"))
  @fs.rename(saved, index)
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 0)
  assert_eq(report.targets[0].status, @core.TargetStatus::Recovered)
  assert_eq(report.targets[0].recovered_files, ["extra.mbt"])
  assert_true(report.targets[0].rollback_verified)
  safe_rmdir(root)
}

///|
async test "acceptance 10: host MOON_REGISTRY_API=1 is isolated to MOON_REGISTRY_API=0 per trial" {
  let prev = @env.get_env_var("MOON_REGISTRY_API")
  @env.set_env_var("MOON_REGISTRY_API", "1")
  defer (match prev {
    Some(v) => @env.set_env_var("MOON_REGISTRY_API", v)
    None => @env.unset_env_var("MOON_REGISTRY_API")
  })
  let root = make_test_root("mpt-acc10-")
  let tree_dir = join_path(root, "tree")
  let consumer_dir = join_path(root, "consumer")
  let zip_path = join_path(root, "api_env.zip")
  @fs.mkdir(tree_dir, recursive=true, allow_exist=true)
  @fs.mkdir(consumer_dir, recursive=true, allow_exist=true)
  let mod_s = "name = \"demo/apienv\"\nversion = \"0.1.0\"\n"
  write_text(join_path(tree_dir, "moon.mod"), mod_s)
  write_text(join_path(tree_dir, "moon.pkg"), "")
  write_text(
    join_path(tree_dir, "api.mbt"),
    "pub fn k() -> Int { hidden_k() }\n",
  )
  write_text(
    join_path(tree_dir, "secret_k.mbt"),
    "fn hidden_k() -> Int { 99 }\n",
  )
  write_text(join_path(tree_dir, "decoy_k.mbt"), "fn nope() -> Int { 0 }\n")
  let (zb, _) = @core.build_zip_from_entries([
    ("moon.mod", str_to_bytes(mod_s)),
    ("moon.pkg", str_to_bytes("")),
    ("api.mbt", str_to_bytes("pub fn k() -> Int { hidden_k() }\n")),
  ]).unwrap()
  write_bytes(zip_path, zb)
  write_text(
    join_path(consumer_dir, "moon.mod"),
    "name = \"demo/apienv_app\"\nversion = \"0.1.0\"\nimport { \"demo/apienv@0.1.0\" }\n",
  )
  write_text(
    join_path(consumer_dir, "moon.pkg"),
    "import { \"demo/apienv\" }\npkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(consumer_dir, "main.mbt"),
    "fn main { if @apienv.k() != 99 { abort(\"bad\") }; println(\"99\") }\n",
  )
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 20,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 0)
  assert_eq(report.targets[0].status, @core.TargetStatus::Recovered)
  assert_eq(report.targets[0].recovered_files, ["secret_k.mbt"])
  assert_true(report.targets[0].rollback_verified)
  safe_rmdir(root)
}

///|
async test "acceptance 11: opt-in missing-or-drifted mode recovers drifted + missing files and passes replay" {
  let root = make_test_root("mpt-acc11-")
  let tree_dir = join_path(root, "tree")
  let consumer_dir = join_path(root, "consumer")
  let zip_path = join_path(root, "drifted_pkg.zip")
  @fs.mkdir(tree_dir, recursive=true, allow_exist=true)
  @fs.mkdir(consumer_dir, recursive=true, allow_exist=true)

  let mod_s = "name = \"demo/driftpkg\"\nversion = \"0.1.0\"\n"
  write_text(join_path(tree_dir, "moon.mod"), mod_s)
  write_text(join_path(tree_dir, "moon.pkg"), "")
  write_text(
    join_path(tree_dir, "entry.mbt"),
    "pub fn sum() -> Int { stale_part() + missing_part() }\n",
  )
  write_text(
    join_path(tree_dir, "stale_gen.mbt"),
    "fn stale_part() -> Int { 30 }\n",
  )
  write_text(
    join_path(tree_dir, "missing_gen.mbt"),
    "fn missing_part() -> Int { 12 }\n",
  )
  write_text(
    join_path(tree_dir, "decoy_drift.mbt"),
    "fn unused_d() -> Int { 1 }\n",
  )
  write_text(join_path(tree_dir, ".moonignore"), "*_gen.mbt\ndecoy_drift.mbt\n")

  // ZIP has stale_gen.mbt with OLD bytes (returns 0 instead of 30) and omits missing_gen.mbt
  let (zb, _) = @core.build_zip_from_entries([
    ("moon.mod", str_to_bytes(mod_s)),
    ("moon.pkg", str_to_bytes("")),
    (
      "entry.mbt",
      str_to_bytes("pub fn sum() -> Int { stale_part() + missing_part() }\n"),
    ),
    ("stale_gen.mbt", str_to_bytes("fn stale_part() -> Int { 0 }\n")),
  ]).unwrap()
  write_bytes(zip_path, zb)

  write_text(
    join_path(consumer_dir, "moon.mod"),
    "name = \"demo/drift_app\"\nversion = \"0.1.0\"\nimport { \"demo/driftpkg@0.1.0\" }\n",
  )
  write_text(
    join_path(consumer_dir, "moon.pkg"),
    "import { \"demo/driftpkg\" }\npkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(consumer_dir, "main.mbt"),
    "fn main { if @driftpkg.sum() != 42 { abort(\"wrong sum\") }; println(\"42\") }\n",
  )

  // Default missing-only mode MUST fail full backfill without overwriting stale_gen.mbt
  let cfg_default : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 20,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out_default"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let rep_default = run_diagnose(cfg_default).unwrap()
  assert_eq(rep_default.overall_exit_code(), 11)
  assert_eq(
    rep_default.targets[0].status,
    @core.TargetStatus::FullBackfillFailed,
  )
  assert_eq(rep_default.content_drifted_paths, ["stale_gen.mbt"])
  assert_eq(rep_default.remediation_hints.map(hint => hint.path), [
    "decoy_drift.mbt", "missing_gen.mbt", "stale_gen.mbt",
  ])

  // Opt-in missing-or-drifted mode recovers BOTH missing_gen.mbt and stale_gen.mbt and passes replay!
  let out_drift = join_path(root, "out_drift")
  let cfg_drift : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 20,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: out_drift,
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: true,
  }
  let rep_drift = run_diagnose(cfg_drift).unwrap()
  assert_eq(rep_drift.overall_exit_code(), 0)
  assert_eq(rep_drift.diagnosis_mode, "missing-or-drifted")
  assert_eq(rep_drift.targets[0].status, @core.TargetStatus::Recovered)
  assert_eq(rep_drift.targets[0].recovered_files, ["missing_gen.mbt"])
  assert_eq(rep_drift.targets[0].replaced_drifted_files, ["stale_gen.mbt"])
  assert_eq(rep_drift.remediation_hints.map(hint => hint.path), [
    "missing_gen.mbt", "stale_gen.mbt",
  ])
  assert_true(rep_drift.targets[0].rollback_verified)

  let adaptive = run_diagnose(
    { ..cfg_drift, out_dir: join_path(root, "out_adaptive"), repeat: 1, },
    strategy=Adaptive,
  ).unwrap()
  assert_eq(adaptive.overall_exit_code(), 0)
  assert_eq(
    adaptive.targets[0].recovered_zip_sha256,
    rep_drift.targets[0].recovered_zip_sha256,
  )
  let markdown = adaptive.render_markdown()
  assert_true(markdown.contains("Omitting `missing_gen.mbt` failed"))
  assert_true(
    markdown.contains("Restoring original bytes for `stale_gen.mbt` failed"),
  )

  let rep_path = join_path(out_drift, "report.json")
  let (rc, msg) = run_replay(rep_path, Some(2), "offline", None, None, 120000)
  assert_eq(rc, 0)
  assert_true(msg.contains("REPLAY PASS"))
  safe_rmdir(root)
}

///|
async test "acceptance 12: packaging clues recorded in report for gitignore and pre-build generated files" {
  let root = make_test_root("mpt-acc12-")
  let tree_dir = join_path(root, "tree")
  let consumer_dir = join_path(root, "consumer")
  let zip_path = join_path(root, "clue_pkg.zip")
  @fs.mkdir(tree_dir, recursive=true, allow_exist=true)
  @fs.mkdir(consumer_dir, recursive=true, allow_exist=true)

  let mod_s = "name = \"demo/cluepkg\"\nversion = \"0.1.0\"\n"
  let pkg_s = "options(\n  \"pre-build\": [{\"input\": [], \"output\": [\"table_gen.mbt\"], \"command\": \"echo gen\"}],\n)\n"
  write_text(join_path(tree_dir, "moon.mod"), mod_s)
  write_text(join_path(tree_dir, "moon.pkg"), pkg_s)
  write_text(join_path(tree_dir, ".gitignore"), "*_gen.mbt\n")
  write_text(
    join_path(tree_dir, "api.mbt"),
    "pub fn v() -> Int { gen_val() }\n",
  )
  write_text(
    join_path(tree_dir, "table_gen.mbt"),
    "fn gen_val() -> Int { 77 }\n",
  )

  let (zb, _) = @core.build_zip_from_entries([
    ("moon.mod", str_to_bytes(mod_s)),
    ("moon.pkg", str_to_bytes(pkg_s)),
    ("api.mbt", str_to_bytes("pub fn v() -> Int { gen_val() }\n")),
  ]).unwrap()
  write_bytes(zip_path, zb)

  write_text(
    join_path(consumer_dir, "moon.mod"),
    "name = \"demo/clue_app\"\nversion = \"0.1.0\"\nimport { \"demo/cluepkg@0.1.0\" }\n",
  )
  write_text(
    join_path(consumer_dir, "moon.pkg"),
    "import { \"demo/cluepkg\" }\npkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(consumer_dir, "main.mbt"),
    "fn main { if @cluepkg.v() != 77 { abort(\"bad\") }; println(\"77\") }\n",
  )

  let out_dir = join_path(root, "out")
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 10,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir,
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 0)
  assert_eq(report.targets[0].recovered_files, ["table_gen.mbt"])
  let mut saw_gitignore = false
  let mut saw_prebuild = false
  for c in report.packaging_clues {
    if c.path == "table_gen.mbt" && c.clue_kind == "gitignore_match" {
      saw_gitignore = true
    }
    if c.path == "table_gen.mbt" && c.clue_kind == "pre_build_output" {
      saw_prebuild = true
    }
  }
  assert_true(saw_gitignore)
  assert_true(saw_prebuild)
  let md_text = @fs.read_file(join_path(out_dir, "report.md")).text()
  assert_true(md_text.contains("Read-Only Packaging Clues"))
  assert_true(md_text.contains("gitignore_match"))
  safe_rmdir(root)
}

///|
test "identify an overlong Windows build artifact path without masking real missing files" {
  let build = "E:\\tmp\\consumer\\_build"
  let short = build + "\\debug\\alpha.typechecked"
  let long = build + "\\" + "module".repeat(40) + "\\alpha.typechecked"
  fn toolchain_error(path : String) -> String {
    "Error: Sys_error(\"" +
    path.replace_all(old="\\", new="\\\\") +
    ": No such file or directory\")"
  }
  assert_true(windows_build_path_failure(toolchain_error(long), build))
  assert_false(windows_build_path_failure(toolchain_error(short), build))
  assert_false(
    windows_build_path_failure(toolchain_error(long), "D:\\elsewhere\\build"),
  )
  assert_false(
    windows_build_path_failure("Error: value identifier is unbound", build),
  )
}

///|
async test "acceptance 13: check-pack validates a real ZIP and leaves source unchanged" {
  let root = make_test_root("mpt pack spaces-")
  @fs.mkdir(join_path(root, ".git"), recursive=true, allow_exist=true)
  let (_, tree, consumer) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  @fs.rmdir(join_path(tree, "_build"), recursive=true)
  // Reports may live deep in a CI workspace. Use the default trial location.
  let output_parent = join_path(root, "reports-for-a-deep-windows-checkout")
  let cfg : RunConfig = {
    zip_path: "",
    tree_path: tree,
    consumer_path: consumer,
    targets: ["wasm-gc", "js"],
    consumer_cmd_template: "moon check --target {target}",
    budget: 10,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(output_parent, "output"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  @fs.mkdir(join_path(tree, "node_modules"))
  write_text(join_path(tree, "node_modules/data.txt"), "visible")
  write_text(join_path(tree, "node_modules/ignored.txt"), "excluded")
  write_text(join_path(tree, ".moonignore"), "node_modules/ignored.txt\n")
  let before = scan_source_tree(tree).unwrap()
  let verified = match run_check_pack(cfg) {
    Ok(report) => report
    Err((code, message)) => fail("check-pack exit \{code}: \{message}")
  }
  assert_eq(verified.pack_gate_result(), (0, "PACK_VERIFIED"))
  for t in verified.targets {
    assert_eq(t.status, @core.TargetStatus::OriginalAlreadyPasses)
    assert_eq(t.trial_log.length(), 2)
    assert_true(t.repro_commands.is_empty())
    for trial in t.trial_log {
      assert_true(trial.target_zip_fetches > 0)
    }
  }
  let packed = @fs.read_file(join_path(cfg.out_dir, "packed.zip")).binary()
  assert_eq(@core.sha256_hex(packed), verified.original_zip_sha256)
  let entries = @core.inspect_zip_bytes(packed).unwrap().entries
  assert_true(entries.contains("node_modules/data.txt"))
  assert_false(entries.contains("node_modules/ignored.txt"))
  assert_false(verified.missing_candidates.contains("node_modules/ignored.txt"))
  let after = scan_source_tree(tree).unwrap()
  assert_eq(after.files, before.files)
  assert_eq(after.noise_paths, before.noise_paths)
  let nested = join_path(tree, "nested/out")
  assert_true(run_check_pack({ ..cfg, out_dir: nested, }) is Err((2, _)))
  assert_false(@fs.exists(join_path(tree, "nested")))
  assert_true(run_check_pack({ ..cfg, tree_path: root, }) is Err((2, _)))
  let failed_out = join_path(root, "bad package")
  write_text(join_path(tree, "entry.mbt"), "pub fn broken =")
  let failed = run_check_pack({ ..cfg, out_dir: failed_out, })
  assert_true(
    failed is Err((2, message)) && message.contains("moon package failed"),
  )
  assert_false(@fs.exists(join_path(failed_out, "packed.zip")))
  let linked = try {
    @fs.symlink(
      target=join_path(tree, "node_modules"),
      join_path(tree, "alias"),
    )
    true
  } catch {
    e => if @async.platform is Windows { false } else { raise e }
  }
  if linked {
    assert_true(
      run_check_pack(cfg) is Err((15, e)) &&
      e.contains("alias") &&
      e.contains("directory symlink"),
    )
    assert_true(
      scan_source_tree(tree).unwrap().files.contains("alias/data.txt"),
    )
  }
  safe_rmdir(root)
}

///|
async test "acceptance 14: js diagnose and relocated replay recover missing sources" {
  let root = make_test_root("mpt js-")
  let (zip_path, tree, consumer) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  let node_available = try {
    let (code, _, _) = @process.collect_output(
      "node",
      ["--version"],
      no_console_window=true,
    )
    code == 0
  } catch {
    _ => false
  }
  let out_dir = join_path(root, "report")
  let report = run_diagnose({
    zip_path,
    tree_path: tree,
    consumer_path: consumer,
    targets: ["js"],
    consumer_cmd_template: if node_available {
      "moon run . --target {target}"
    } else {
      "moon check --target {target}"
    },
    budget: 40,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir,
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }).unwrap()
  assert_eq(report.overall_exit_code(), 0)
  assert_eq(report.targets[0].recovered_files, ["part_x.mbt", "part_y.mbt"])
  assert_true(report.targets[0].rollback_verified)
  let moved_tree = join_path(root, "relocated tree")
  let moved_consumer = join_path(root, "relocated consumer")
  let moved_zip = join_path(root, "relocated archive.zip")
  @fs.rename(tree, moved_tree)
  @fs.rename(consumer, moved_consumer)
  @fs.rename(zip_path, moved_zip)
  let report_path = join_path(out_dir, "report.json")
  let (code, msg) = run_replay(
    report_path,
    Some(1),
    "offline",
    None,
    None,
    120000,
    zip_override=moved_zip,
    tree_override=moved_tree,
    consumer_override=moved_consumer,
  )
  assert_eq(code, 0)
  assert_true(msg.contains("REPLAY PASS"))
  write_bytes(moved_zip, b"corrupted")
  let (bad_code, bad_msg) = run_replay(
    report_path,
    Some(1),
    "offline",
    None,
    None,
    120000,
    zip_override=moved_zip,
    tree_override=moved_tree,
    consumer_override=moved_consumer,
  )
  assert_eq(bad_code, 2)
  assert_true(bad_msg.contains("original ZIP SHA-256 mismatch"))
  safe_rmdir(root)
}

///|
async test "acceptance 15: source directory and workspace isolation survive guided recovery" {
  let root = make_test_root("mpt workspace-")
  let tree = join_path(root, "tree")
  let library = join_path(tree, "lib")
  let consumer = join_path(root, "consumer")
  @fs.mkdir(library, recursive=true, allow_exist=true)
  @fs.mkdir(consumer, recursive=true, allow_exist=true)
  let manifest = "name = \"demo/workspace_lib\"\nversion = \"0.1.0\"\nsource = \"lib\"\n"
  let entry = "pub fn value() -> Int { real_value() }\n"
  write_text(join_path(tree, "moon.mod"), manifest)
  write_text(join_path(library, "moon.pkg"), "")
  write_text(join_path(library, "value.mbt"), entry)
  write_text(
    join_path(library, "z_generated.mbt"),
    "fn real_value() -> Int { 42 }\n",
  )
  write_text(join_path(library, "a_decoy.mbt"), "fn dummy() -> Int { 0 }\n")
  write_text(
    join_path(root, "moon.work"),
    "members = [\"tree\", \"consumer\"]\n",
  )
  write_text(
    join_path(consumer, "moon.work"),
    "members = [\".\", \"../tree\"]\n",
  )
  write_text(
    join_path(consumer, "moon.mod"),
    "name = \"demo/consumer_ws\"\nimport { \"demo/workspace_lib@0.1.0\" }\n",
  )
  write_text(
    join_path(consumer, "moon.pkg"),
    "import { \"demo/workspace_lib\" }\npkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(consumer, "main.mbt"),
    "fn main { if @workspace_lib.value() != 42 { abort(\"unexpected value\") } }\n",
  )
  let zip = join_path(root, "in.zip")
  let (bytes, _) = @core.build_zip_from_entries([
    ("moon.mod", str_to_bytes(manifest)),
    ("lib/moon.pkg", b""),
    ("lib/value.mbt", str_to_bytes(entry)),
  ]).unwrap()
  write_bytes(zip, bytes)
  let out = join_path(root, "result")
  let report = run_diagnose(
    {
      zip_path: zip,
      tree_path: tree,
      consumer_path: consumer,
      targets: ["wasm-gc"],
      consumer_cmd_template: "moon run . --target {target}",
      budget: 8,
      repeat: 1,
      upstream_url: "offline",
      upstream_cache_dir: None,
      work_dir: Some(join_path(root, "work")),
      out_dir: out,
      timeout_ms: 120000,
      strict_unsafe_paths: true,
      keep_work: false,
      allow_drift_replace: false,
    },
    guided=true,
  ).unwrap()
  assert_eq(report.search_strategy, "guided")
  assert_eq(report.workspace_warnings.length(), 2)
  assert_eq(report.overall_exit_code(), 0)
  assert_eq(report.targets[0].recovered_files, ["lib/z_generated.mbt"])
  assert_true(report.targets[0].rollback_verified)
  assert_false(
    report.targets[0].original_error_signature.contains("MOON_NO_WORKSPACE"),
  )
  assert_true(
    report.targets[0].trial_log.all(trial => trial.target_zip_fetches > 0),
  )
  let (code, msg) = run_replay(
    join_path(out, "report.json"),
    Some(1),
    "offline",
    None,
    None,
    120000,
  )
  assert_eq(code, 0)
  assert_true(msg.contains("workspace warning"))
  safe_rmdir(root)
}

///|
async test "acceptance 16: directory links to ancestors stop both scanning and copying" {
  let root = make_test_root("mpt cycle-")
  let origin = join_path(root, "origin")
  let child = join_path(origin, "child")
  @fs.mkdir(child, recursive=true, allow_exist=true)
  let linked = try {
    @fs.symlink(target=origin, join_path(child, "cycle"))
    true
  } catch {
    _ => false
  }
  if linked {
    let scan = scan_source_tree(origin).unwrap()
    assert_true(
      scan.unsafe_paths.any(path => path.contains("directory symlink cycle")),
    )
    let copied = read_consumer_tree(origin)
    assert_true(
      copied is Err((15, message)) && message.contains("symlink cycle"),
    )
  }
  safe_rmdir(root)
}

///|
async test "acceptance 17: isolated trials materialize the same read-only registry index snapshot" {
  let root = make_test_root("mpt registry snapshot-")
  let upstream = join_path(root, "mirror")
  let owner = join_path(upstream, "index/user/demo")
  @fs.mkdir(owner, recursive=true, allow_exist=true)
  let dep = join_path(owner, "dep.index")
  let original = "{\"name\":\"demo/dep\",\"version\":\"0.1.0\",\"deps\":{\"demo/sub\":\"0.1.0\"}}\n"
  let leaf = "{\"name\":\"demo/sub\",\"version\":\"0.1.0\",\"deps\":{}}\n"
  write_text(dep, original)
  write_text(join_path(owner, "sub.index"), leaf)
  let manifest = @core.parse_moon_mod(
    "name = \"demo/top\"\nversion = \"0.1.0\"\nimport { \"demo/dep@0.1.0\" }",
  ).unwrap()
  let snapshot = prepare_registry_index(
    Some(upstream),
    Map([]),
    manifest,
    "demo",
    "top",
  )
  write_text(dep, "changed upstream index")
  for trial in ["trial_one", "trial_two"] {
    let output = join_path(root, trial)
    seed_transitive_indices(output, snapshot)
    assert_eq(
      @fs.read_file(join_path(output, "demo/dep.index")).text(),
      original,
    )
    assert_eq(@fs.read_file(join_path(output, "demo/sub.index")).text(), leaf)
  }
  assert_eq(@fs.read_file(dep).text(), "changed upstream index")
  safe_rmdir(root)
}

///|
test "consumer target verification follows Moon options before program arguments" {
  for target in ["wasm-gc", "native", "js"] {
    assert_eq(
      validate_consumer_command("moon run . --target=" + target, target),
      Ok(true),
    )
    assert_eq(
      validate_consumer_command("moon.exe test --target " + target, target),
      Ok(true),
    )
  }
  assert_eq(
    validate_consumer_command(
      "moon run . --target native -- --target js", "native",
    ),
    Ok(true),
  )
  assert_true(
    validate_consumer_command("moon run . payload --target js", "js") is Err(_),
  )
  assert_true(
    validate_consumer_command("moon run . --flag-for-program --target js", "js")
    is Err(_),
  )
  assert_true(
    validate_consumer_command("moon run -esource program-arg --target js", "js")
    is Err(_),
  )
  assert_true(
    validate_consumer_command("moon run . -- --target js", "js") is Err(_),
  )
  assert_true(
    validate_consumer_command(
      "moon check --target wasm-gc --target=wasm-gc", "wasm-gc",
    )
    is Err(_),
  )
  assert_true(
    validate_consumer_command("moon check --target js", "wasm-gc") is Err(_),
  )
  assert_eq(validate_consumer_command("node wrapper.mjs", "native"), Ok(false))
  for
    cmd in [
      "moon test --update --target js", "moon test --target js -u", "moon test -vu --target js",
      "moon test --target js --patch-file changes.json", "moon test --target js --target-dir=old-build",
    ] {
    assert_true(validate_consumer_command(cmd, "js") is Err(_))
  }
  for
    cmd in [
      "moon run . --target js -- --update", "moon test --target js --filter=update",
      "moon test --target js -funit",
    ] {
    assert_eq(validate_consumer_command(cmd, "js"), Ok(true))
  }
}

///|
async test "acceptance 18: the gate and diagnose reject mismatched targets before executing" {
  let root = make_test_root("mpt target guard-")
  let out = join_path(root, "out")
  let cfg : RunConfig = {
    zip_path: "unused.zip",
    tree_path: "unused-tree",
    consumer_path: "unused-consumer",
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target js",
    budget: 5,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: out,
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let checked = run_check_pack(cfg)
  assert_true(
    checked is Err((2, message)) &&
    message.contains("differs from consumer command target"),
  )
  let multiple = run_diagnose({ ..cfg, targets: ["js", "wasm-gc"], })
  assert_true(
    multiple is Err(message) &&
    message.contains("differs from consumer command target"),
  )
  let custom = run_check_pack({
    ..cfg,
    consumer_cmd_template: "node wrapper.mjs",
  })
  assert_true(custom is Err((2, message)) && message.contains("unverified"))
  assert_false(@fs.exists(out))
  safe_rmdir(root)
}

///|
async test "acceptance 19: replay binds consumer bytes, rejects target edits, and labels changed-case validation" {
  let root = make_test_root("mpt replay case-")
  let tree = join_path(root, "tree")
  let consumer = join_path(root, "consumer")
  @fs.mkdir(tree, recursive=true, allow_exist=true)
  @fs.mkdir(consumer, recursive=true, allow_exist=true)
  let manifest = "name = \"demo/evidence\"\nversion = \"0.1.0\"\n"
  let source = "pub fn value() -> Int { missing_value() }\n"
  write_text(join_path(tree, "moon.mod"), manifest)
  write_text(join_path(tree, "moon.pkg"), "")
  write_text(join_path(tree, "value.mbt"), source)
  write_text(join_path(tree, "piece.mbt"), "fn missing_value() -> Int { 42 }\n")
  write_text(
    join_path(consumer, "moon.mod"),
    "name = \"demo/evidence_client\"\nimport { \"demo/evidence@0.1.0\" }\n",
  )
  write_text(
    join_path(consumer, "moon.pkg"),
    "import { \"demo/evidence\" }\npkgtype(kind: \"executable\")\n",
  )
  let main_file = join_path(consumer, "main.mbt")
  write_text(
    main_file, "fn main { if @evidence.value() != 42 { abort(\"expected 42\") } }\n",
  )
  let zip = join_path(root, "broken.zip")
  let (bytes, _) = @core.build_zip_from_entries([
    ("moon.mod", str_to_bytes(manifest)),
    ("moon.pkg", b""),
    ("value.mbt", str_to_bytes(source)),
  ]).unwrap()
  write_bytes(zip, bytes)
  let out = join_path(root, "out")
  let cfg : RunConfig = {
    zip_path: zip,
    tree_path: tree,
    consumer_path: consumer,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 5,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: out,
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  for parent in [consumer, tree] {
    let nested = join_path(parent, "nested")
    for bad in [{ ..cfg, out_dir: nested, }, { ..cfg, work_dir: Some(nested), }] {
      assert_true(run_diagnose(bad) is Err(e) && e.contains("outside"))
      assert_false(@fs.exists(nested))
    }
  }
  write_text(
    join_path(tree, "moon.mod"),
    replace_str_once(manifest, "0.1.0", "0.2.0"),
  )
  assert_true(run_diagnose(cfg) is Err(e) && e.contains("differs from ZIP"))
  write_text(join_path(tree, "moon.mod"), manifest)
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 0)
  assert_true(report.targets[0].consumer_target_verified)
  assert_eq(report.targets[0].repro_commands, [
    "moonpacktrace replay --report '" + join_path(out, "report.json") + "'",
  ])
  let collision = join_path(root, "collision")
  @fs.mkdir(collision)
  for file in ["report.json", "report.md"] {
    let input = join_path(collision, file)
    write_bytes(input, bytes)
    let bad = { ..cfg, zip_path: input, out_dir: join_path(collision, "."), }
    assert_true(
      run_diagnose_with_code(bad) is Err((2, e)) && e.contains("conflicts"),
    )
    assert_true(
      write_report_outputs(collision, { ..report, zip_path: input, }) is Err(e) &&
      e.contains("conflicts"),
    )
    assert_true(@fs.read_file(input).binary() == bytes)
    assert_false(@fs.exists(join_path(collision, ".mpt-publish")))
  }
  let mixed = join_path(root, "mixed")
  @fs.mkdir(mixed)
  write_text(join_path(mixed, "packed.zip"), "old archive")
  write_text(join_path(mixed, "report.json"), "old report")
  assert_true(
    run_diagnose({ ..cfg, out_dir: mixed, }) is Err(e) &&
    e.contains("packed.zip"),
  )
  assert_true(
    write_report_outputs(mixed, report) is Err(e) && e.contains("packed.zip"),
  )
  assert_eq(@fs.read_file(join_path(mixed, "report.json")).text(), "old report")
  assert_eq(@fs.read_file(join_path(mixed, "packed.zip")).text(), "old archive")
  assert_false(@fs.exists(join_path(mixed, ".mpt-publish")))
  let evidence = report.consumer_tree.unwrap()
  assert_true(evidence.files.contains("main.mbt"))
  let path = join_path(out, "report.json")
  let nested_work = join_path(consumer, "nested-replay")
  let (blocked, reason) = run_replay(
    path,
    None,
    "offline",
    None,
    Some(nested_work),
    120000,
  )
  assert_eq(blocked, 2)
  assert_true(reason.contains("outside"))
  assert_false(@fs.exists(nested_work))
  @fs.mkdir(join_path(consumer, "_build"))
  write_text(join_path(consumer, "_build/cache"), "ignored")
  let moved = join_path(root, "moved consumer")
  @fs.rename(consumer, moved)
  let (same, same_message) = run_replay(
    path,
    None,
    "offline",
    None,
    None,
    120000,
    consumer_override=moved,
  )
  assert_eq(same, 0)
  assert_true(same_message.has_prefix("REPLAY PASS"))
  let recovered = report.targets[0]
  let forged_path = join_path(out, "forged.json")
  for
    bad in [
      { ..report, module_version: "0.2.0", },
      { ..report, module_name: "demo/other", },
    ] {
    write_text(forged_path, bad.to_json_string())
    let (code, msg) = run_replay(
      forged_path,
      None,
      "offline",
      None,
      None,
      120000,
      consumer_override=moved,
    )
    assert_eq(code, 2)
    assert_true(msg.contains("module name/version"))
  }
  let update = { ..recovered, consumer_cmd: "moon test -u --target wasm-gc", }
  write_text(forged_path, { ..report, targets: [update], }.to_json_string())
  let (update_code, update_msg) = run_replay(
    forged_path,
    None,
    "offline",
    None,
    None,
    120000,
    consumer_override=moved,
  )
  assert_eq(update_code, 2)
  assert_true(update_msg.contains("--update"))
  for
    edited in [
      { ..recovered, consumer_cmd: "moon run . --target js", },
      { ..recovered, target: "js", },
    ] {
    write_text(forged_path, { ..report, targets: [edited], }.to_json_string())
    let (forged, forged_msg) = run_replay(
      forged_path,
      None,
      "offline",
      None,
      None,
      120000,
      consumer_override=moved,
    )
    assert_eq(forged, 2)
    assert_true(forged_msg.contains("differs from consumer command target"))
  }
  write_text(
    join_path(moved, "main.mbt"),
    "fn main { if @evidence.value() < 0 { abort(\"negative value\") } }\n",
  )
  let (mismatch, msg) = run_replay(
    path,
    None,
    "offline",
    None,
    None,
    120000,
    consumer_override=moved,
  )
  assert_eq(mismatch, 2)
  assert_true(msg.contains("consumer tree SHA-256 mismatch"))
  let (changed, changed_msg) = run_replay(
    path,
    None,
    "offline",
    None,
    None,
    120000,
    consumer_override=moved,
    allow_consumer_change=true,
  )
  assert_eq(changed, 0)
  assert_true(changed_msg.has_prefix("REVALIDATION PASS"))
  write_text(
    join_path(moved, "main.mbt"),
    "fn main { if @evidence.value() != -999 { println(\"expected minus 999\"); abort(\"expected minus 999\") } }\n",
  )
  let (bad, bad_msg) = run_replay(
    path,
    None,
    "offline",
    None,
    None,
    120000,
    consumer_override=moved,
    allow_consumer_change=true,
  )
  assert_eq(bad, 2)
  assert_true(bad_msg.has_prefix("REVALIDATION FAIL"))
  assert_true(bad_msg.contains("exit="))
  assert_true(bad_msg.contains("expected minus 999"))
  assert_false(bad_msg.contains(moved))
  // Before consumer binding, 0.4.0 emitted schema 1.1. New writers
  // cannot opt into that compatibility path by changing just the label.
  let old = {
    ..report,
    schema_version: "1.1",
    tool_version: "0.4.0",
    consumer_tree: None,
  }
  let legacy_path = join_path(out, "legacy.json")
  for
    edited in [
      { ..report, tool_version: "0.3.0", },
      { ..old, tool_version: report.tool_version, },
      { ..old, consumer_tree: report.consumer_tree, },
      { ..old, search_strategy: "adaptive", },
      { ..old, schema_version: "1.0", },
    ] {
    write_text(legacy_path, edited.to_json_string())
    let (rc, message) = run_replay(
      legacy_path,
      None,
      "offline",
      None,
      None,
      120000,
      consumer_override=moved,
    )
    assert_eq(rc, 2)
    assert_true(message.contains("schema_version"))
  }
  write_text(legacy_path, old.to_json_string())
  write_text(
    join_path(moved, "main.mbt"),
    "fn main { if @evidence.value() != 42 { abort(\"expected 42\") } }\n",
  )
  let (legacy, legacy_msg) = run_replay(
    legacy_path,
    None,
    "offline",
    None,
    None,
    120000,
    consumer_override=moved,
  )
  assert_eq(legacy, 0)
  assert_true(legacy_msg.contains("consumer_binding: unbound"))
  assert_true(legacy_msg.contains("legacy report: schema_version 1.1"))
  let no_history = { ..old, targets: [{ ..recovered, trial_log: [], }], }
  write_text(legacy_path, no_history.to_json_string())
  let (legacy_code, warning) = run_replay(
    legacy_path,
    Some(1),
    "offline",
    None,
    None,
    120000,
    consumer_override=moved,
  )
  assert_eq(legacy_code, 0)
  assert_true(
    warning.contains("legacy report: recovery trial history unavailable"),
  )
  let bogus_schema_path = join_path(out, "bogus-schema.json")
  write_text(
    bogus_schema_path,
    { ..report, schema_version: "9.9", consumer_tree: None, }.to_json_string(),
  )
  let (bogus_rc, bogus_msg) = run_replay(
    bogus_schema_path,
    None,
    "offline",
    None,
    None,
    120000,
    consumer_override=moved,
  )
  assert_eq(bogus_rc, 2)
  assert_true(bogus_msg.contains("unsupported schema_version"))
  safe_rmdir(root)
}

///|
async test "acceptance 21: check-pack preserves ancestor gitignore rules in submodules and rejects dry-run" {
  let root = make_test_root("mpt submod-")
  let repo_root = join_path(root, "repo")
  let submod = join_path(join_path(repo_root, "packages"), "sublib")
  let consumer = join_path(root, "consumer")
  @fs.mkdir(join_path(repo_root, ".git"), recursive=true, allow_exist=true)
  @fs.mkdir(submod, recursive=true, allow_exist=true)
  @fs.mkdir(consumer, recursive=true, allow_exist=true)
  write_text(
    join_path(repo_root, ".gitignore"),
    "packages/sublib/secret_part.mbt\n",
  )
  write_text(
    join_path(submod, "moon.mod"),
    "name = \"demo/sublib\"\nversion = \"0.1.0\"\n",
  )
  write_text(join_path(submod, "moon.pkg"), "options()\n")
  write_text(
    join_path(submod, "lib.mbt"),
    "pub fn answer() -> Int { secret_val() }\n",
  )
  write_text(
    join_path(submod, "secret_part.mbt"),
    "fn secret_val() -> Int { 42 }\n",
  )
  write_text(
    join_path(consumer, "moon.mod"),
    "name = \"demo/subapp\"\nversion = \"0.1.0\"\nimport { \"demo/sublib@0.1.0\" }\n",
  )
  write_text(
    join_path(consumer, "moon.pkg"),
    "import { \"demo/sublib\" }\npkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(consumer, "main.mbt"),
    "fn main { if @sublib.answer() != 42 { abort(\"bad\") }; println(\"42\") }\n",
  )

  @fs.mkdir(join_path(submod, "target"))
  write_text(join_path(submod, "target/moon.pkg"), "")
  write_text(
    join_path(submod, "target/answer.mbt"),
    "pub fn value() -> Int { 42 }\n",
  )
  write_text(join_path(submod, "target/asset.txt"), "published resource")
  // First run direct `moon package` in submodule and capture actual ZIP members
  let direct_build = join_path(root, "direct-build")
  let (extra_env, inherit_env) = isolated_workspace_env(Map([]))
  let (pack_code, _, _) = @process.collect_output(
    "moon",
    ["package", "--target-dir", direct_build],
    cwd=submod,
    extra_env~,
    inherit_env~,
    no_console_window=true,
  )
  assert_eq(pack_code, 0)
  let direct_pub = join_path(direct_build, "publish")
  let direct_zips = @fs.readdir(direct_pub).filter(name => {
    name.has_suffix(".zip")
  })
  assert_eq(direct_zips.length(), 1)
  let direct_snap = @core.inspect_zip_bytes(
    @fs.read_file(join_path(direct_pub, direct_zips[0])).binary(),
  ).unwrap()
  assert_false(direct_snap.entries.contains("secret_part.mbt"))

  // Non-executing preview flags must be rejected before packing
  for
    bad_cmd in [
      "moon test --target {target} --dry-run", "moon run . --target {target} --dry-run",
      "moon test --target {target} --outline", "moon build --target {target} --dry-run",
      "moon check --target {target} --help",
    ] {
    let bad_out = join_path(root, "bad-out")
    let bad_cfg : RunConfig = {
      zip_path: "",
      tree_path: submod,
      consumer_path: consumer,
      targets: ["wasm-gc"],
      consumer_cmd_template: bad_cmd,
      budget: 10,
      repeat: 1,
      upstream_url: "offline",
      upstream_cache_dir: None,
      work_dir: None,
      out_dir: bad_out,
      timeout_ms: 120000,
      strict_unsafe_paths: true,
      keep_work: false,
      allow_drift_replace: false,
    }
    match run_check_pack(bad_cfg) {
      Err((code, msg)) => {
        assert_eq(code, 2)
        assert_true(msg.contains("previews or does not execute"))
      }
      Ok(_) => fail("expected check-pack to reject " + bad_cmd)
    }
    assert_false(@fs.exists(bad_out))
  }

  // Real check-pack must produce matching ZIP members and return 20 recovering secret_part.mbt
  let out_dir = join_path(root, "gate-out")
  let cfg : RunConfig = {
    zip_path: "",
    tree_path: submod,
    consumer_path: consumer,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 10,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir,
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_check_pack(cfg).unwrap()
  assert_eq(report.pack_gate_result(), (20, "PACK_DEFECT_DIAGNOSED"))
  assert_eq(report.targets[0].recovered_files, ["secret_part.mbt"])
  let gate_snap = @core.inspect_zip_bytes(
    @fs.read_file(join_path(out_dir, "packed.zip")).binary(),
  ).unwrap()
  let direct_paths : Array[String] = []
  for p, _ in direct_snap.entries {
    direct_paths.push(p)
  }
  let gate_paths : Array[String] = []
  for p, _ in gate_snap.entries {
    gate_paths.push(p)
  }
  @core.sort_strings_lex(direct_paths)
  @core.sort_strings_lex(gate_paths)
  assert_eq(gate_paths, direct_paths)
  assert_true(direct_snap.entries.contains("target/asset.txt"))
  assert_eq(gate_snap.entries, direct_snap.entries)
  write_text(
    join_path(consumer, "moon.pkg"),
    "import { \"demo/sublib/target\" @sub }\npkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(consumer, "main.mbt"),
    "fn main { if @sub.value() != 42 { abort(\"bad\") } }\n",
  )
  let sub = run_check_pack({
    ..cfg,
    consumer_cmd_template: "moon run . --release --target {target}",
  }).unwrap()
  assert_eq(sub.pack_gate_result(), (0, "PACK_VERIFIED"))
  safe_rmdir(root)
}

///|
async test "acceptance 22: POSIX consumer snapshot preserves executable bit and replay detects chmod" {
  if @async.platform is Windows {
    return
  }
  let root = make_test_root("mpt execbit-")
  let (zip_path, tree_dir, consumer_dir) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  let script_path = join_path(consumer_dir, "verify.sh")
  write_text(
    script_path, "#!/bin/sh\nset -e\nexec moon run . --target wasm-gc\n",
  )
  @fs.chmod(script_path, 0o755)
  let out_dir = join_path(root, "out")
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree_dir,
    consumer_path: consumer_dir,
    targets: ["wasm-gc"],
    consumer_cmd_template: "./verify.sh",
    budget: 10,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir,
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  if report.overall_exit_code() != 0 {
    fail(report.render_markdown())
  }
  assert_eq(report.targets[0].recovered_files, ["part_x.mbt", "part_y.mbt"])
  assert_eq(report.consumer_tree.unwrap().executable_files, ["verify.sh"])

  let rep_path = join_path(out_dir, "report.json")
  let (ok_rc, ok_msg) = run_replay(
    rep_path,
    None,
    "offline",
    None,
    None,
    120000,
    trust_report_cmd=true,
  )
  assert_eq(ok_rc, 0)
  assert_true(ok_msg.has_prefix("REPLAY PASS"))

  @fs.chmod(script_path, 0o644)
  let (changed_rc, changed_msg) = run_replay(
    rep_path,
    None,
    "offline",
    None,
    None,
    120000,
    trust_report_cmd=true,
  )
  assert_eq(changed_rc, 2)
  assert_true(changed_msg.contains("consumer tree SHA-256 mismatch"))
  safe_rmdir(root)
}

///|
test "moon test summary parser distinguishes passing, zero-test, and opaque outputs" {
  assert_eq(
    verify_moon_test_execution("Total tests: 3, passed: 3, failed: 0.\r\n", ""),
    None,
  )
  assert_eq(
    verify_moon_test_execution(
      "Total tests: 2, passed: 1, failed: 0, skipped: 1.\n", "",
    ),
    None,
  )
  assert_true(
    verify_moon_test_execution(
      "Warning: no test entry found.\nTotal tests: 0, passed: 0, failed: 0.\n", "",
    )
    is Some(msg) &&
    msg.contains("executed 0 passing tests"),
  )
  assert_true(
    verify_moon_test_execution(
      "Total tests: 2, passed: 0, failed: 0, skipped: 2.\n", "",
    )
    is Some(msg) &&
    msg.contains("executed 0 passing tests"),
  )
  assert_true(
    verify_moon_test_execution("", "") is Some(msg) &&
    msg.contains("without verifiable test execution summary"),
  )
  assert_true(
    verify_moon_test_execution("custom opaque output\n", "") is Some(msg) &&
    msg.contains("without verifiable test execution summary"),
  )
  assert_true(
    validate_consumer_command(
      "moon run . --target wasm-gc --build-only", "wasm-gc",
    )
    is Err(_),
  )
  assert_true(
    validate_consumer_command(
      "moon test --target wasm-gc --build-only", "wasm-gc",
    )
    is Err(_),
  )
  assert_true(
    validate_consumer_command(
      "moon run . --target wasm-gc -- --build-only", "wasm-gc",
    )
    is Ok(true),
  )
  assert_true(
    validate_consumer_command("moon check --target wasm-gc", "wasm-gc")
    is Ok(true),
  )
  assert_true(
    validate_consumer_command("moon build --target wasm-gc", "wasm-gc")
    is Ok(true),
  )
}

///|
async test "acceptance 23: gate rejects run/test --build-only, zero-test filter, and quiet moon test while allowing real tests and check/build" {
  let root = make_test_root("mpt execgate-")
  @fs.mkdir(join_path(root, ".git"), recursive=true, allow_exist=true)
  let lib_dir = join_path(root, "lib")
  let consumer = join_path(root, "consumer")
  @fs.mkdir(lib_dir, recursive=true, allow_exist=true)
  @fs.mkdir(consumer, recursive=true, allow_exist=true)
  write_text(
    join_path(lib_dir, "moon.mod"),
    "name = \"demo/exlib\"\nversion = \"0.1.0\"\n",
  )
  write_text(join_path(lib_dir, "moon.pkg"), "options()\n")
  write_text(join_path(lib_dir, "lib.mbt"), "pub fn value() -> Int { 42 }\n")

  write_text(
    join_path(consumer, "moon.mod"),
    "name = \"demo/exapp\"\nversion = \"0.1.0\"\nimport { \"demo/exlib@0.1.0\" }\n",
  )
  write_text(
    join_path(consumer, "moon.pkg"),
    "import { \"demo/exlib\" }\npkgtype(kind: \"executable\")\n",
  )
  write_text(
    join_path(consumer, "main.mbt"),
    "fn main { if @exlib.value() != 999 { abort(\"assertion fails\") } }\n",
  )
  write_text(
    join_path(consumer, "consumer_test.mbt"),
    "test \"checks value\" { assert_eq(@exlib.value(), 999) }\n",
  )

  let make_cfg = fn(cmd : String, out_name : String) -> RunConfig {
    {
      zip_path: "",
      tree_path: lib_dir,
      consumer_path: consumer,
      targets: ["wasm-gc"],
      consumer_cmd_template: cmd,
      budget: 5,
      repeat: 1,
      upstream_url: "offline",
      upstream_cache_dir: None,
      work_dir: None,
      out_dir: join_path(root, out_name),
      timeout_ms: 120000,
      strict_unsafe_paths: true,
      keep_work: false,
      allow_drift_replace: false,
    }
  }

  // 1. Failing assertion under normal moon run / moon test must fail with 11 (FULL_BACKFILL_FAILED)
  let run_fail = run_check_pack(
    make_cfg("moon run . --target {target}", "out-run-fail"),
  ).unwrap()
  assert_eq(run_fail.pack_gate_result(), (11, "FULL_BACKFILL_FAILED"))
  let test_fail = run_check_pack(
    make_cfg("moon test --target {target}", "out-test-fail"),
  ).unwrap()
  assert_eq(test_fail.pack_gate_result(), (11, "FULL_BACKFILL_FAILED"))

  // 2. --build-only on run / test must be rejected before packing (exit 2, no out dir)
  for
    pair in [
      ("moon run . --target {target} --build-only", "out-run-bo"),
      ("moon test --target {target} --build-only", "out-test-bo"),
    ] {
    let cfg = make_cfg(pair.0, pair.1)
    match run_check_pack(cfg) {
      Err((code, msg)) => {
        assert_eq(code, 2)
        assert_true(msg.contains("previews or does not execute"))
      }
      Ok(_) => fail("expected check-pack to reject " + pair.0)
    }
    assert_false(@fs.exists(cfg.out_dir))
  }

  // Selecting a passing smoke test must not hide the failing API assertion.
  write_text(
    join_path(consumer, "smoke_test.mbt"),
    "test \"smoke\" { assert_true(true) }\n",
  )
  for
    option in [
      "--filter smoke", "--filter=smoke", "-f smoke", "-fsmoke", "-vfsmoke", "--package demo/exapp",
      "-p=demo/exapp", "--package-path=.", "-i0", "--index 0", "--doc-index=0", "smoke_test.mbt",
      "-- smoke_test.mbt", "--filter NO_SUCH_TEST", "-q --filter NO_SUCH_TEST",
    ] {
    let cfg = make_cfg("moon test --target {target} " + option, "out-filter")
    match run_check_pack(cfg) {
      Err((code, msg)) => {
        assert_eq(code, 2)
        assert_true(msg.contains("unfiltered"))
      }
      Ok(_) => fail("gate accepted a test selector: " + option)
    }
    assert_false(@fs.exists(cfg.out_dir))
  }
  let all_tests = run_check_pack(
    make_cfg("moon test --target {target}", "out-all"),
  ).unwrap()
  assert_eq(all_tests.pack_gate_result(), (11, "FULL_BACKFILL_FAILED"))

  // Diagnostic commands can still narrow the test set. Verify both failure
  // modes against the very archive that failed the unrestricted gate.
  let diagnose_cfg = fn(cmd : String, out : String) -> RunConfig {
    { ..make_cfg(cmd, out), zip_path: join_path(root, "out-all/packed.zip"), }
  }
  let filtered = run_diagnose(
    diagnose_cfg("moon test --target {target} -f smoke", "out-smoke"),
  ).unwrap()
  assert_eq(filtered.overall_exit_code(), 10)
  // 3. moon test --filter matching 0 tests must NOT pass (2 INFRA_ERROR)
  let zero_rep = run_diagnose(
    diagnose_cfg(
      "moon test --target {target} --filter NO_SUCH_TEST", "out-zero",
    ),
  ).unwrap()
  assert_eq(zero_rep.pack_gate_result(), (2, "INFRA_ERROR"))
  assert_true(zero_rep.targets[0].detail.contains("executed 0 passing tests"))

  // 4. moon test -q suppressing summary output must NOT pass (2 INFRA_ERROR)
  let quiet_rep = run_diagnose(
    diagnose_cfg(
      "moon test --target {target} -q --filter NO_SUCH_TEST", "out-quiet",
    ),
  ).unwrap()
  assert_eq(quiet_rep.pack_gate_result(), (2, "INFRA_ERROR"))
  assert_true(
    quiet_rep.targets[0].detail.contains(
      "without verifiable test execution summary",
    ),
  )

  // 5. Explicit compile-only moon check / moon build remain allowed and verify compilation
  let check_ok = run_check_pack(
    make_cfg("moon check --target {target}", "out-check"),
  ).unwrap()
  assert_eq(check_ok.pack_gate_result(), (0, "PACK_VERIFIED"))
  let build_ok = run_check_pack(
    make_cfg("moon build --target {target}", "out-build"),
  ).unwrap()
  assert_eq(build_ok.pack_gate_result(), (0, "PACK_VERIFIED"))

  // 6. Normal moon test with real passing assertion succeeds with 0 PACK_VERIFIED
  write_text(
    join_path(consumer, "consumer_test.mbt"),
    "test \"checks value\" { assert_eq(@exlib.value(), 42) }\n",
  )
  let test_ok = run_check_pack(
    make_cfg("moon test --target {target}", "out-test-ok"),
  ).unwrap()
  assert_eq(test_ok.pack_gate_result(), (0, "PACK_VERIFIED"))
  // A module dependency is still downloaded without a single package import.
  write_text(join_path(consumer, "moon.pkg"), "")
  write_text(join_path(consumer, "main.mbt"), "")
  write_text(
    join_path(consumer, "consumer_test.mbt"),
    "test \"unrelated\" { assert_eq(1 + 1, 2) }\n",
  )
  let idle = run_check_pack(make_cfg("moon test --target {target}", "out-idle")).unwrap()
  assert_eq(idle.pack_gate_result(), (2, "INFRA_ERROR"))
  assert_true(idle.targets[0].trial_log[0].target_zip_fetches > 0)
  assert_true(idle.targets[0].detail.contains("no compiled dependency"))
  safe_rmdir(root)
}

///|
async test "work roots under one parent have independent lifetimes" {
  let root = make_test_root("work-root")
  let first = create_work_root(Some(root), "", "trial-").unwrap()
  let second = create_work_root(Some(root), "", "trial-").unwrap()
  assert_false(first == second)
  safe_rmdir(first)
  assert_true(@fs.exists(second))
  safe_rmdir(root)
}

///|
async test "partial pack publication restores the previous outputs" {
  let root = make_test_root("pack-publish")
  let stage = fresh_work_root(root, "stage-")
  let files = ["packed.zip", "report.md", "report.json"]
  for file in files {
    write_text(join_path(root, file), "previous " + file)
  }
  write_text(join_path(stage, "packed.zip"), "new zip")
  assert_true(publish_files(stage, root, files) is Err(_))
  for file in files {
    assert_eq(@fs.read_file(join_path(root, file)).text(), "previous " + file)
  }
  write_text(join_path(stage, "report.md"), "new md")
  write_text(join_path(stage, "report.json"), "new json")
  assert_eq(publish_files(stage, root, files), Ok(()))
  assert_eq(@fs.read_file(join_path(root, "packed.zip")).text(), "new zip")
  safe_rmdir(root)
}

///|
async test "linked worktree reads info/exclude from its common Git directory" {
  let root = make_test_root("common-exclude")
  let tree = join_path(root, "tree")
  let common = join_path(root, "common")
  let entry = join_path(common, "worktrees/linked")
  @fs.mkdir(entry, recursive=true)
  @fs.mkdir(join_path(common, "info"))
  @fs.mkdir(tree)
  write_text(join_path(tree, ".git"), "gitdir: ../common/worktrees/linked\n")
  write_text(join_path(entry, "commondir"), "../..\n")
  write_text(join_path(common, "info/exclude"), "private.mbt\n")
  let dest = join_path(root, "snapshot/.git")
  copy_git_info_exclude(tree, dest)
  assert_eq(
    @fs.read_file(join_path(dest, "info/exclude")).text(),
    "private.mbt\n",
  )
  safe_rmdir(root)
}

///|
async test "diagnosis publication respects the shared lock and leaves other outputs alone" {
  let root = make_test_root("report-lock")
  let stage = fresh_work_root(root, "stage-")
  let lock = join_path(root, ".mpt-publish")
  let files = ["report.md", "report.json"]
  for file in files {
    write_text(join_path(stage, file), "new " + file)
    write_text(join_path(root, file), "old " + file)
  }
  write_text(join_path(root, "packed.zip"), "previous archive")
  @fs.mkdir(lock)
  assert_true(publish_files(stage, root, files) is Err(_))
  assert_true(@fs.exists(lock))
  for file in files {
    assert_eq(@fs.read_file(join_path(root, file)).text(), "old " + file)
  }
  @fs.rmdir(lock)
  assert_eq(publish_files(stage, root, files), Ok(()))
  assert_eq(
    @fs.read_file(join_path(root, "packed.zip")).text(),
    "previous archive",
  )
  for file in files {
    assert_eq(@fs.read_file(join_path(root, file)).text(), "new " + file)
  }
  safe_rmdir(root)
}

///|
async test "early trial errors clean the disposable snapshot and honor keep-work" {
  let root = make_test_root("early-cleanup")
  let (zip_path, _, consumer_dir) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  let consumer = read_consumer_tree(consumer_dir).unwrap()
  let bytes = @fs.read_file(zip_path).binary()
  let snapshot = @core.inspect_zip_bytes(bytes).unwrap()
  let manifest = @core.extract_manifest_from_zip(snapshot).unwrap()
  let registry = LoopbackRegistry::new(
    "demo",
    "alpha",
    manifest.version,
    bytes,
    snapshot.sha256,
    "offline",
    None,
  )
  let index = prepare_registry_index(
    None,
    consumer.files,
    manifest,
    "demo",
    "alpha",
  )
  for id, keep in [false, true] {
    let result = run_isolated_trial(
      root,
      id,
      0,
      registry,
      manifest,
      bytes,
      snapshot.sha256,
      consumer,
      "",
      index,
      1000,
      keep,
      target="wasm-gc",
    )
    assert_eq(result.infra_error, "empty consumer command")
    assert_eq(@fs.exists(join_path(root, "trial_" + id.to_string())), keep)
  }
  safe_rmdir(root)
}

///|
async test "adaptive cold installs verify focused recovery, replay and strict budget" {
  let root = make_test_root("mpt-adaptive-")
  defer @async.protect_from_cancel(() => safe_rmdir(root))
  let (zip_path, tree_path, consumer_path) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  let cfg : RunConfig = {
    zip_path,
    tree_path,
    consumer_path,
    targets: ["wasm-gc"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 3,
    repeat: 1,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "ok"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg, strategy=Adaptive).unwrap()
  assert_eq(report.search_strategy, "adaptive")
  let target = report.targets[0]
  assert_eq(target.status, @core.TargetStatus::Recovered)
  assert_eq(target.recovered_files, ["part_x.mbt", "part_y.mbt"])
  assert_eq(target.trials_used, 3)
  assert_eq(target.cold_installs, 7)
  assert_true(target.rollback_verified)
  assert_true(target.trial_log.all(trial => trial.target_zip_fetches > 0))
  let focus = target.trial_log[2]
  assert_eq(focus.phase, "adaptive_focus")
  assert_eq(focus.added_files, target.recovered_files)
  assert_true(focus.passed)
  assert_eq(focus.zip_sha256, target.recovered_zip_sha256)
  let (code, _) = run_replay(
    join_path(cfg.out_dir, "report.json"),
    Some(1),
    "offline",
    None,
    None,
    120000,
  )
  assert_eq(code, 0)
  // A failed subset has no recovered ZIP to compare to. Its digest must
  // come from rebuilding that exact subset with the original source bytes.
  let failed = target.trial_log[3]
  assert_false(failed.passed)
  let tampered = target.trial_log.copy()
  tampered[3] = { ..failed, zip_sha256: focus.zip_sha256, }
  let bad = { ..report, targets: [{ ..target, trial_log: tampered, }], }
  let edited_path = join_path(root, "failed-probe.json")
  write_text(edited_path, bad.to_json_string())
  let (rc, reason) = run_replay(
    edited_path,
    Some(1),
    "offline",
    None,
    None,
    120000,
  )
  assert_eq(rc, 2)
  assert_true(reason.contains("probe") && reason.contains("SHA-256"))
  let tight = run_diagnose(
    { ..cfg, budget: 1, out_dir: join_path(root, "tight"), },
    strategy=Adaptive,
  ).unwrap()
  assert_eq(tight.overall_exit_code(), 12)
  let exhausted = tight.targets[0]
  assert_eq(exhausted.trials_used, 1)
  assert_eq(exhausted.cold_installs, 3)
  assert_eq(exhausted.unconverged_passing_subset, target.recovered_files)
  assert_true(exhausted.recovered_files.is_empty())
  assert_true(exhausted.recovered_zip_sha256.is_empty())
  assert_false(exhausted.rollback_verified)
}

///|
test "classify missing Node on both host platforms without matching a JS failure" {
  assert_true(
    node_spawn_failed(
      "Error: Failed to spawn command \"node.exe\" \"--enable-source-maps\"",
    ),
  )
  assert_true(node_spawn_failed("Failed to spawn command \"node\""))
  assert_false(
    node_spawn_failed("Failed to spawn command \"other\" \"node.exe\""),
  )
  assert_false(node_spawn_failed("Assertion failed in node.exe"))
}

///|
test "moon test Node launch failure uses a wrapped command" {
  for runtime in ["node", "node.exe"] {
    assert_true(
      node_spawn_failed(
        "Error: failed to run test for target Js\n1: Failed to spawn command Command { std: \"" +
        runtime +
        "\" \"--enable-source-maps\", kill_on_drop: true }",
      ),
    )
  }
  assert_false(
    node_spawn_failed(
      "Failed to spawn command Command { std: \"node-helper\" }",
    ),
  )
  assert_false(
    node_spawn_failed("Assertion failed: Command { std: \"node.exe\" }"),
  )
}

///|
async test "POSIX tree snapshots preserve root names and reject ambiguous entries" {
  if @async.platform is Windows {
    return
  }
  let base = make_test_root("mpt posix-")
  let origin = join_path(base, "tree")
  let sibling = join_path(base, "tree\\copy")
  let literal = join_path(base, "tree\\")
  for dir in [origin, sibling, literal] {
    @fs.mkdir(dir)
    write_text(dir + "/item", "sample")
  }
  @fs.symlink(target=origin + "/item", join_path(origin, "inside"))
  let valid = scan_source_tree(origin).unwrap()
  assert_true(valid.unsafe_paths.is_empty())
  assert_eq(valid.files["inside"], b"sample")
  @fs.symlink(target=sibling + "/item", join_path(origin, "alias"))
  let scan = scan_source_tree(origin).unwrap()
  assert_true(
    scan.unsafe_paths.any(p => p.contains("symlink escapes tree root")),
  )
  assert_false(scan.files.contains("alias"))
  assert_true(read_consumer_tree(origin) is Err((15, _)))
  let exact = scan_source_tree(literal).unwrap()
  assert_true(exact.unsafe_paths.is_empty())
  assert_true(exact.files.contains("item"))
  write_text(literal + "/part\\name", "another")
  let ambiguous = scan_source_tree(literal).unwrap()
  assert_false(ambiguous.unsafe_paths.is_empty())
  assert_false(ambiguous.files.contains("part/name"))
  safe_rmdir(base)
}

///|
test "registry request decoding is confined to package separators and build metadata" {
  for
    path in [
      "/user/demo/math%2Fcalc/1.0.0%2Bbuild.1.zip", "/user/demo/math%2fcalc/1.0.0%2bbuild.1.zip",
      "/user/demo/math/calc/1.0.0+build.1.zip",
    ] {
    assert_eq(strip_user_prefix(path), Some("demo/math/calc/1.0.0+build.1.zip"))
  }
  for
    path in [
      "/user/demo%2Fmath/calc/1.zip", "/user/demo/math%2F..%2Fcalc/1.zip", "/user/demo/math%252Fcalc/1.zip",
      "/user/demo/math%2F/1.zip", "/user/demo/math/1%2F2.zip", "/user/demo/math/1%252B2.zip",
      "/user/demo/math%5Ccalc/1.zip",
    ] {
    assert_eq(strip_user_prefix(path), None)
  }
}

///|
async test "unversioned local consumer seeds nested dependency indices" {
  let root = make_test_root("nested-indices-")
  defer @async.protect_from_cancel(() => safe_rmdir(root))
  let dir = join_path(root, "index/user/demo/util")
  @fs.mkdir(dir, recursive=true, allow_exist=true)
  let text = "{\"name\":\"demo/util/lib\",\"version\":\"0.1.0\",\"deps\":{}}\n"
  write_text(join_path(dir, "lib.index"), text)
  let manifest = @core.parse_moon_mod(
    "name = \"demo/math/calc\"\nversion = \"1.0.0\"",
  ).unwrap()
  let files = Map([
    (
      "moon.mod",
      str_to_bytes(
        "name = \"local\"\nimport { \"demo/math/calc@1.0.0\", \"demo/util/lib@0.1.0\" }",
      ),
    ),
  ])
  let snapshot = prepare_registry_index(
    Some(root),
    files,
    manifest,
    "demo",
    "math/calc",
  )
  let output = join_path(root, "trial")
  seed_transitive_indices(output, snapshot)
  assert_eq(
    @fs.read_file(join_path(output, "demo/util/lib.index")).text(),
    text,
  )
}

///|
async test "compiled evidence for a nested module does not satisfy its parent" {
  let root = make_test_root("nested-interface-")
  defer @async.protect_from_cancel(() => safe_rmdir(root))
  let dir = join_path(root, "_build/js/debug/test")
  let child = join_path(dir, ".mooncakes/demo/math/calc")
  @fs.mkdir(child, recursive=true, allow_exist=true)
  let artifact = join_path(child, "calc.mi")
  let plan : Json = {
    "packages": [{ "root": "demo/math/calc", "rel": "", "artifact": artifact }],
  }
  write_text(join_path(dir, "all_pkgs.json"), plan.stringify())
  assert_false(compiled_dependency(root, "js", "test", "demo/math/calc"))
  write_text(artifact, "compiled")
  assert_true(compiled_dependency(root, "js", "test", "demo/math/calc"))
  assert_false(compiled_dependency(root, "js", "test", "demo/math"))
}

///|
async test "repeated full backfill failures with different signatures are flaky" {
  let root = make_test_root("backfill-signature-")
  defer @async.protect_from_cancel(() => safe_rmdir(root))
  let (zip_path, tree, consumer) = setup_dual_missing_fixture(
    root, false, false, false,
  )
  // The original always fails to compile. Once restored, emit only the
  // numeric trial ID so path normalization does not erase the difference.
  write_text(
    join_path(consumer, "main.mbt"),
    (
      #|extern "js" fn trial() -> Int =
      #|  #| () => Number(process.env.MOON_HOME.match(/trial_(\d+)/g).pop().slice(6))
      #|
      #|fn main {
      #|  println(@alpha.compute())
      #|  abort("failure-" + trial().to_string())
      #|}
    ),
  )
  let cfg : RunConfig = {
    zip_path,
    tree_path: tree,
    consumer_path: consumer,
    targets: ["js"],
    consumer_cmd_template: "moon run . --target {target}",
    budget: 20,
    repeat: 2,
    upstream_url: "offline",
    upstream_cache_dir: None,
    work_dir: None,
    out_dir: join_path(root, "out"),
    timeout_ms: 120000,
    strict_unsafe_paths: true,
    keep_work: false,
    allow_drift_replace: false,
  }
  let report = run_diagnose(cfg).unwrap()
  assert_eq(report.overall_exit_code(), 13)
  let target = report.targets[0]
  assert_true(target.recovered_files.is_empty())
  assert_eq(target.trial_log.length(), 4)
  let a = target.trial_log[2]
  let b = target.trial_log[3]
  assert_eq(a.phase, "full_backfill")
  assert_eq(b.phase, "full_backfill")
  assert_eq(a.zip_sha256, b.zip_sha256)
  assert_eq(a.exit_code, b.exit_code)
  assert_true(a.signature_preview != b.signature_preview)
}

///|
async test "publication cleanup releases only an empty lock and bounds Windows retries" {
  let root = make_test_root("cleanup-retry")
  defer @async.protect_from_cancel(() => safe_rmdir(root))
  let lock = join_path(root, ".mpt-publish")
  @fs.mkdir(lock)
  let marker = join_path(lock, "pending")
  write_text(marker, "keep")
  let attempts : Array[Unit] = []
  let failed = try {
    retry_publication_cleanup(() => {
      attempts.push(())
      @fs.rmdir(lock)
    })
    false
  } catch {
    _ => true
  }
  assert_true(failed)
  assert_eq(attempts.length(), if @async.platform is Windows { 6 } else { 1 })
  assert_eq(@fs.read_file(marker).text(), "keep")
  let retries : Array[Unit] = []
  retry_publication_cleanup(() => {
    retries.push(())
    // Make the first Windows attempt see a pending entry without a timing race.
    if !(@async.platform is Windows) || retries.length() == 2 {
      @fs.remove(marker)
    }
    @fs.rmdir(lock)
  })
  assert_eq(retries.length(), if @async.platform is Windows { 2 } else { 1 })
  assert_false(@fs.exists(lock))
}

///|
async test "publication releases the lock after every rollback and replacement" {
  let root = make_test_root("publish-cycle")
  defer @async.protect_from_cancel(() => safe_rmdir(root))
  let stage = fresh_work_root(root, "stage-")
  let lock = join_path(root, ".mpt-publish")
  let files = ["packed.zip", "report.md", "report.json"]
  for file in files {
    write_text(join_path(root, file), file + "0")
  }
  for i = 0; i < 16; i = i + 1 {
    let next = (i + 1).to_string()
    write_text(join_path(stage, "packed.zip"), "packed.zip" + next)
    assert_true(publish_files(stage, root, files) is Err(_))
    assert_false(@fs.exists(lock))
    for file in files {
      assert_eq(
        @fs.read_file(join_path(root, file)).text(),
        file + i.to_string(),
      )
    }
    for file in ["report.md", "report.json"] {
      write_text(join_path(stage, file), file + next)
    }
    assert_eq(publish_files(stage, root, files), Ok(()))
    assert_false(@fs.exists(lock))
    for file in files {
      assert_eq(@fs.read_file(join_path(root, file)).text(), file + next)
    }
  }
}
