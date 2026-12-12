///|
pub(all) enum SearchStrategy {
  Ddmin
  Guided
  Adaptive
}

///|
fn SearchStrategy::name(self : SearchStrategy) -> String {
  match self {
    Ddmin => "ddmin"
    Guided => "guided"
    Adaptive => "adaptive"
  }
}

///|
let scope_disclaimer : String = "Verified sufficient file set for the fixed consumer case and explicit target(s) only; does not claim global minimality or upstream root cause."

///|
fn collect_file_pairs(
  tree_files : Map[String, Bytes],
  paths : Array[String],
) -> Result[Array[(String, Bytes)], String] {
  let out : Array[(String, Bytes)] = []
  for p in paths {
    match tree_files.get(p) {
      Some(b) => out.push((p, b))
      None => return Err("missing file in tree during repack: " + p)
    }
  }
  Ok(out)
}

///|
fn partition_candidate_subset(
  subset : Array[String],
  drifted_set : Map[String, Bool],
) -> (Array[String], Array[String]) {
  let missing_out : Array[String] = []
  let drifted_out : Array[String] = []
  for p in subset {
    if drifted_set.contains(p) {
      drifted_out.push(p)
    } else {
      missing_out.push(p)
    }
  }
  (missing_out, drifted_out)
}

///|
fn build_trial_zip(
  patcher : @core.ZipPatcher,
  tree_files : Map[String, Bytes],
  subset : Array[String],
  drifted_set : Map[String, Bool],
  allow_drift_replace : Bool,
) -> Result[(Bytes, String), String] {
  let (missing_paths, drifted_paths) = partition_candidate_subset(
    subset,
    drifted_set,
  )
  let missing_pairs = match collect_file_pairs(tree_files, missing_paths) {
    Ok(p) => p
    Err(e) => return Err(e)
  }
  if drifted_paths.is_empty() {
    return patcher.build(missing_pairs, [])
  }
  if !allow_drift_replace {
    return Err("internal guard: drifted replacement attempted in missing-only mode")
  }
  let drifted_pairs = match collect_file_pairs(tree_files, drifted_paths) {
    Ok(p) => p
    Err(e) => return Err(e)
  }
  patcher.build(missing_pairs, drifted_pairs)
}

///|
fn make_trial_record(
  phase : String,
  added_files : Array[String],
  zip_sha256 : String,
  outcome : TrialOutcome,
) -> @core.TrialRecord {
  {
    phase,
    added_files: added_files.copy(),
    zip_sha256,
    exit_code: outcome.exit_code,
    passed: outcome.passed,
    target_zip_fetches: outcome.target_zip_fetches,
    infra_error: outcome.infra_error,
    signature_preview: outcome.signature,
  }
}

///|
fn replay_command(path : String) -> String {
  let escaped = match @async.platform {
    Windows => path.replace_all(old="'", new="''") // PowerShell
    _ => path.replace_all(old="'", new="'\\''") // POSIX shell
  }
  "moonpacktrace replay --report '" + escaped + "'"
}

///|
async fn diagnose_single_target(
  cfg : RunConfig,
  target : String,
  consumer_target_verified : Bool,
  work_root : String,
  port : Int,
  registry : LoopbackRegistry,
  manifest : @core.ModManifest,
  orig_zip_bytes : Bytes,
  orig_zip_sha256 : String,
  patcher : @core.ZipPatcher,
  tree : ScannedTree,
  consumer : ScannedTree,
  diff : @core.DiffReport,
  next_trial_id : Ref[Int],
  index_snapshot : RegistryIndexSnapshot,
  clues : Array[@core.PackagingClue],
  strategy : SearchStrategy,
) -> @core.TargetReport {
  let consumer_cmd = substitute_target(cfg.consumer_cmd_template, target)
  let log : Array[@core.TrialRecord] = []
  let mut cold_installs = 0
  let repeat = if cfg.repeat < 1 { 1 } else { cfg.repeat }
  fn make_report(
    status : @core.TargetStatus,
    detail : String,
    recovered_files : Array[String],
    replaced_drifted_files : Array[String],
    unconverged : Array[String],
    rec_sha : String,
    orig_exit : Int,
    orig_sig : String,
    rb_ok : Bool,
    trials_used : Int,
  ) -> @core.TargetReport {
    let detail = if consumer_target_verified &&
      (status == @core.TargetStatus::OriginalAlreadyPasses || status == @core.TargetStatus::Recovered) {
      let evidence = match parse_command_argv(consumer_cmd) {
        [_, "test", ..] => "compiled dependency and passing consumer tests"
        [_, "run", ..] => "compiled dependency and successful consumer run"
        _ => "compiled dependency only"
      }
      detail + ". Passing trials verified " + evidence
    } else {
      detail
    }
    {
      target,
      consumer_cmd,
      consumer_target_verified,
      status,
      detail,
      recovered_files,
      replaced_drifted_files,
      unconverged_passing_subset: unconverged,
      recovered_zip_sha256: rec_sha,
      original_exit_code: orig_exit,
      original_error_signature: orig_sig,
      rollback_verified: rb_ok,
      trials_used,
      cold_installs,
      repro_commands: if status == @core.TargetStatus::Recovered && !cfg.out_dir.is_empty() {
        [replay_command(join_path(cfg.out_dir, "report.json"))]
      } else {
        []
      },
      trial_log: log,
    }
  }
  // Stage 1: Original ZIP baseline (repeat times)
  let mut orig_pass_count = 0
  let mut orig_fail_count = 0
  let mut orig_exit = 0
  let mut orig_sig = ""
  let mut orig_output = ""
  for _r = 0; _r < repeat; _r = _r + 1 {
    next_trial_id.val = next_trial_id.val + 1
    cold_installs = cold_installs + 1
    let res = run_isolated_trial(
      work_root,
      next_trial_id.val,
      port,
      registry,
      manifest,
      orig_zip_bytes,
      orig_zip_sha256,
      consumer,
      consumer_cmd,
      index_snapshot,
      cfg.timeout_ms,
      cfg.keep_work,
      target~,
    )
    log.push(make_trial_record("original_baseline", [], orig_zip_sha256, res))
    if !res.infra_error.is_empty() {
      return make_report(
        @core.TargetStatus::InfraError,
        res.infra_error,
        [],
        [],
        [],
        "",
        res.exit_code,
        res.signature,
        false,
        0,
      )
    }
    if res.passed {
      orig_pass_count = orig_pass_count + 1
    } else {
      orig_fail_count = orig_fail_count + 1
      if orig_fail_count == 1 {
        orig_exit = res.exit_code
        orig_sig = res.signature
        orig_output = res.stderr + "\n" + res.stdout
      } else if !@core.rollback_matches(orig_exit, orig_sig, res.exit_code, res.signature) {
        return make_report(
          @core.TargetStatus::FlakyOracle,
          "original ZIP produced inconsistent failure signatures across repeated baseline runs",
          [],
          [],
          [],
          "",
          orig_exit,
          orig_sig,
          false,
          0,
        )
      }
    }
  }
  if orig_pass_count > 0 && orig_fail_count > 0 {
    return make_report(
      @core.TargetStatus::FlakyOracle,
      "original ZIP returned mixed pass/fail results across repeated baseline runs",
      [],
      [],
      [],
      "",
      orig_exit,
      orig_sig,
      false,
      0,
    )
  }
  if orig_fail_count == 0 {
    return make_report(
      @core.TargetStatus::OriginalAlreadyPasses,
      "original ZIP already passes the fixed consumer case; no missing-file failure reproduced",
      [],
      [],
      [],
      "",
      0,
      "",
      false,
      0,
    )
  }

  // Stage 2: Full candidate backfill baseline (repeat times)
  let drifted_set : Map[String, Bool] = Map([])
  for p in diff.content_drifted_paths {
    drifted_set[p] = true
  }
  let search_pool = if cfg.allow_drift_replace && !diff.content_drifted_paths.is_empty() {
    let combined = diff.missing_candidates + diff.content_drifted_paths
    @core.sort_strings_lex(combined)
    combined
  } else {
    diff.missing_candidates
  }

  if search_pool.is_empty() {
    let note = if !diff.content_drifted_paths.is_empty() {
      "no missing files in tree relative to ZIP; content-drifted files exist and are not replaced in missing-only mode (pass --mode missing-or-drifted to opt in)"
    } else {
      "no candidate files found in tree relative to ZIP; full backfill did not recover"
    }
    return make_report(
      @core.TargetStatus::FullBackfillFailed,
      note,
      [],
      [],
      [],
      "",
      orig_exit,
      orig_sig,
      false,
      0,
    )
  }
  let (full_zip_bytes, full_zip_sha256) = match
    build_trial_zip(
      patcher,
      tree.files,
      search_pool,
      drifted_set,
      cfg.allow_drift_replace,
    ) {
    Ok(p) => p
    Err(e) =>
      return make_report(
        @core.TargetStatus::InfraError,
        e,
        [],
        [],
        [],
        "",
        orig_exit,
        orig_sig,
        false,
        0,
      )
  }
  let mut full_pass_count = 0
  let mut full_fail_count = 0
  for _r = 0; _r < repeat; _r = _r + 1 {
    next_trial_id.val = next_trial_id.val + 1
    cold_installs = cold_installs + 1
    let res = run_isolated_trial(
      work_root,
      next_trial_id.val,
      port,
      registry,
      manifest,
      full_zip_bytes,
      full_zip_sha256,
      consumer,
      consumer_cmd,
      index_snapshot,
      cfg.timeout_ms,
      cfg.keep_work,
      target~,
    )
    log.push(
      make_trial_record(
        "full_backfill",
        search_pool,
        full_zip_sha256,
        res,
      ),
    )
    if !res.infra_error.is_empty() {
      return make_report(
        @core.TargetStatus::InfraError,
        res.infra_error,
        [],
        [],
        [],
        "",
        orig_exit,
        orig_sig,
        false,
        0,
      )
    }
    if res.passed {
      full_pass_count = full_pass_count + 1
    } else {
      full_fail_count = full_fail_count + 1
    }
  }
  if full_pass_count > 0 && full_fail_count > 0 {
    return make_report(
      @core.TargetStatus::FlakyOracle,
      "full backfill returned mixed pass/fail results across repeated runs",
      [],
      [],
      [],
      "",
      orig_exit,
      orig_sig,
      false,
      0,
    )
  }
  if full_pass_count == 0 {
    let extra = if !cfg.allow_drift_replace && !diff.content_drifted_paths.is_empty() {
      " (note: content-drifted files detected and intentionally not replaced in missing-only mode)"
    } else {
      ""
    }
    return make_report(
      @core.TargetStatus::FullBackfillFailed,
      "full backfill did not recover the fixed consumer case; does not assert non-missing-file root cause" +
      extra,
      [],
      [],
      [],
      "",
      orig_exit,
      orig_sig,
      false,
      0,
    )
  }

  // Stage 3: Delta-debugging reduction under strict trial budget
  let ddmin = match strategy {
    Ddmin => @core.DdminState::new(search_pool, cfg.budget, preserve_order=true)
    Guided => {
      let ordered = @core.rank_candidates(search_pool, tree.files, clues, target, orig_output)
      @core.DdminState::new(ordered, cfg.budget, preserve_order=true)
    }
    Adaptive => @core.DdminState::adaptive(search_pool, tree.files, orig_output, cfg.budget)
  }
  // A passing probe becomes ddmin's current subset. Keep its exact ZIP for
  // independent cold re-verification without repeating the repack and digest.
  let mut passing_zip = (full_zip_bytes, full_zip_sha256)
  let mut reduced_subset : Array[String] = []
  while true {
    match ddmin.next_step() {
      @core.DdminStep::Probe(sub) => {
        let (pbytes, psha) = match
          build_trial_zip(
            patcher,
            tree.files,
            sub,
            drifted_set,
            cfg.allow_drift_replace,
          ) {
          Ok(p) => p
          Err(e) =>
            return make_report(
              @core.TargetStatus::InfraError,
              e,
              [],
              [],
              [],
              "",
              orig_exit,
              orig_sig,
              false,
              ddmin.probes_used(),
            )
        }
        next_trial_id.val = next_trial_id.val + 1
        cold_installs = cold_installs + 1
        let res = run_isolated_trial(
          work_root,
          next_trial_id.val,
          port,
          registry,
          manifest,
          pbytes,
          psha,
          consumer,
          consumer_cmd,
          index_snapshot,
          cfg.timeout_ms,
          cfg.keep_work,
          target~,
        )
        log.push(make_trial_record(ddmin.probe_phase(), sub, psha, res))
        if !res.infra_error.is_empty() {
          return make_report(
            @core.TargetStatus::InfraError,
            res.infra_error,
            [],
            [],
            [],
            "",
            orig_exit,
            orig_sig,
            false,
            ddmin.probes_used(),
          )
        }
        if res.passed {
          passing_zip = (pbytes, psha)
        }
        ddmin.record_result(res.passed)
      }
      @core.DdminStep::BudgetExhausted(unconverged) =>
        return make_report(
          @core.TargetStatus::BudgetExhausted,
          "search trial budget (" +
          cfg.budget.to_string() +
          ") exhausted before convergence; not reporting RECOVERED",
          [],
          [],
          unconverged,
          "",
          orig_exit,
          orig_sig,
          false,
          ddmin.probes_used(),
        )
      @core.DdminStep::Done(res_subset) => {
        reduced_subset = res_subset
        break
      }
    }
  }

  // Stage 4: Independent re-verification (repeat times) + Rollback check
  let (rec_missing, rec_drifted) = partition_candidate_subset(
    reduced_subset,
    drifted_set,
  )
  // Only the public report needs sorted partitions. ZipPatcher orders members.
  @core.sort_strings_lex(rec_missing)
  @core.sort_strings_lex(rec_drifted)
  let (rec_zip_bytes, rec_zip_sha256) = passing_zip
  for _r = 0; _r < repeat; _r = _r + 1 {
    next_trial_id.val = next_trial_id.val + 1
    cold_installs = cold_installs + 1
    let res = run_isolated_trial(
      work_root,
      next_trial_id.val,
      port,
      registry,
      manifest,
      rec_zip_bytes,
      rec_zip_sha256,
      consumer,
      consumer_cmd,
      index_snapshot,
      cfg.timeout_ms,
      cfg.keep_work,
      target~,
    )
    log.push(
      make_trial_record("reverify", reduced_subset, rec_zip_sha256, res),
    )
    if !res.infra_error.is_empty() {
      return make_report(
        @core.TargetStatus::InfraError,
        res.infra_error,
        [],
        [],
        [],
        "",
        orig_exit,
        orig_sig,
        false,
        ddmin.probes_used(),
      )
    }
    if !res.passed {
      return make_report(
        @core.TargetStatus::FlakyOracle,
        "recovered subset failed during independent repeat re-verification",
        [],
        [],
        [],
        "",
        orig_exit,
        orig_sig,
        false,
        ddmin.probes_used(),
      )
    }
  }
  // Rollback check against exact original ZIP
  next_trial_id.val = next_trial_id.val + 1
  cold_installs = cold_installs + 1
  let rb = run_isolated_trial(
    work_root,
    next_trial_id.val,
    port,
    registry,
    manifest,
    orig_zip_bytes,
    orig_zip_sha256,
    consumer,
    consumer_cmd,
    index_snapshot,
    cfg.timeout_ms,
    cfg.keep_work,
    target~,
  )
  log.push(make_trial_record("rollback", [], orig_zip_sha256, rb))
  if !rb.infra_error.is_empty() {
    return make_report(
      @core.TargetStatus::InfraError,
      rb.infra_error,
      [],
      [],
      [],
      "",
      orig_exit,
      orig_sig,
      false,
      ddmin.probes_used(),
    )
  }
  if rb.passed ||
    !@core.rollback_matches(orig_exit, orig_sig, rb.exit_code, rb.signature) {
    return make_report(
      @core.TargetStatus::RollbackCheckFailed,
      "rollback to original ZIP did not reproduce the original failure signature",
      [],
      [],
      [],
      "",
      orig_exit,
      orig_sig,
      false,
      ddmin.probes_used(),
    )
  }
  make_report(
    @core.TargetStatus::Recovered,
    "verified sufficient recovery subset via repeated isolated re-run and rollback check",
    rec_missing,
    rec_drifted,
    [],
    rec_zip_sha256,
    orig_exit,
    orig_sig,
    true,
    ddmin.probes_used(),
  )
}

///|
///|
///|
fn strip_win_extended_prefix(p : String) -> String {
  let chars = p.to_array()
  if chars.length() >= 4 &&
    chars[0] == '\\' &&
    chars[1] == '\\' &&
    chars[2] == '?' &&
    chars[3] == '\\' {
    let sb = StringBuilder()
    for i = 4; i < chars.length(); i = i + 1 {
      sb.write_char(chars[i])
    }
    sb.to_string()
  } else {
    p
  }
}

///|
async fn create_work_root(
  work_dir : String?,
  fallback_parent : String,
  prefix : String,
) -> Result[String, String] {
  let raw_dir = match work_dir {
    Some(w) =>
      fresh_work_root(w, prefix) catch {
        e => return Err("failed to create work dir in '" + w + "': " + e.to_string())
      }
    None =>
      try @fs.tmpdir(prefix~) catch {
        primary_error => {
          let base = if !fallback_parent.is_empty() {
            fallback_parent
          } else {
            "."
          }
          let parent = join_path(base, ".mpt_work")
          fresh_work_root(parent, prefix) catch {
            fallback_error =>
              return Err(
                "failed to create system temporary work dir: " +
                primary_error.to_string() +
                "\nfailed to create fallback work dir '" +
                parent +
                "': " +
                fallback_error.to_string(),
              )
          }
        }
      }
  }
  let resolved = @fs.realpath(raw_dir) catch { _ => raw_dir }
  Ok(strip_win_extended_prefix(resolved))
}

///|
pub async fn run_diagnose(
  cfg : RunConfig,
  guided? : Bool = false,
  strategy? : SearchStrategy = if guided { Guided } else { Ddmin },
) -> Result[@core.DiagnosisReport, String] {
  match run_diagnose_with_code(cfg, strategy~) {
    Ok(report) => Ok(report)
    Err((_, message)) => Err(message)
  }
}

///|
pub async fn run_diagnose_with_code(
  cfg : RunConfig,
  guided? : Bool = false,
  strategy? : SearchStrategy = if guided { Guided } else { Ddmin },
) -> Result[@core.DiagnosisReport, (Int32, String)] {
  if validate_consumer_targets(cfg, require_verified=false) is Err(e) {
    return Err((2, e))
  }
  let orig_zip_bytes = (@fs.read_file(cfg.zip_path) catch {
    e => return Err((2, "failed to read zip '" + cfg.zip_path + "': " + e.to_string()))
  }).binary()
  let zip_snap = match @core.inspect_zip_bytes(orig_zip_bytes) {
    Ok(s) => s
    Err(e) => return Err((2, e))
  }
  let tree = match scan_source_tree(cfg.tree_path) {
    Ok(t) => t
    Err(e) => return Err((2, e))
  }
  if resolve_run_dirs(cfg, tree, "diagnose") is Err(e) {
    return Err(e)
  }
  match diagnose_archive(cfg, orig_zip_bytes, zip_snap, tree, strategy~) {
    Err(e) => Err((2, e))
    Ok(report) => match write_report_outputs(cfg.out_dir, report) {
      Ok(_) => Ok(report)
      Err(e) => Err((if report.overall_exit_code() == 15 { 15 } else { 2 }, e))
    }
  }
}

///|
fn diagnosis_remediation_hints(
  clues : Array[@core.PackagingClue],
  targets : Array[@core.TargetReport],
) -> Array[@core.RemediationHint] {
  let recovered : Map[String, Bool] = Map([])
  for target in targets {
    if target.status == @core.TargetStatus::Recovered {
      for path in target.recovered_files {
        recovered[path] = true
      }
      for path in target.replaced_drifted_files {
        recovered[path] = true
      }
    }
  }
  if !recovered.is_empty() {
    @core.collect_remediation_hints(clues.filter(clue => recovered.contains(clue.path)))
  } else if targets.all(target => target.status == @core.TargetStatus::OriginalAlreadyPasses) {
    []
  } else {
    @core.collect_remediation_hints(clues)
  }
}

///|
async fn diagnose_archive(
  cfg : RunConfig,
  orig_zip_bytes : Bytes,
  zip_snap : @core.ZipSnapshot,
  tree : ScannedTree,
  strategy~ : SearchStrategy,
  pack_work_root? : String,
) -> Result[@core.DiagnosisReport, String] {
  let manifest = match @core.extract_manifest_from_zip(zip_snap) {
    Ok(m) => m
    Err(e) => return Err(e)
  }
  let (owner, pkg) = match @core.split_module_name(manifest.name) {
    Ok(p) => p
    Err(e) => return Err(e)
  }
  let diff = @core.compute_tree_diff(
    zip_snap,
    tree.files,
    tree.noise_paths,
    tree.unsafe_paths,
  )
  let clue_targets : Array[String] = []
  for p in diff.missing_candidates {
    clue_targets.push(p)
  }
  for p in diff.content_drifted_paths {
    clue_targets.push(p)
  }
  let all_clues = @core.collect_packaging_clues(tree.files, clue_targets)
  let workspace_warnings : Array[String] = []
  if tree.files.keys().any(path => path == "moon.work" || path.has_suffix("/moon.work")) ||
    has_workspace_manifest(cfg.tree_path) {
    workspace_warnings.push("source tree has a moon.work workspace; workspace builds can mask missing registry files")
  }
  if has_workspace_manifest(cfg.consumer_path) {
    workspace_warnings.push("consumer is in a moon.work workspace; isolated trials use registry dependencies")
  }
  let diag_mode = if cfg.allow_drift_replace {
    "missing-or-drifted"
  } else {
    "missing-only"
  }
  let base_report : @core.DiagnosisReport = {
    schema_version: "1.2",
    tool_version: @core.tool_version,
    diagnosis_mode: diag_mode,
    search_strategy: strategy.name(),
    workspace_warnings,
    scope_note: scope_disclaimer,
    module_name: manifest.name,
    module_version: manifest.version,
    zip_path: cfg.zip_path,
    tree_path: cfg.tree_path,
    consumer_path: cfg.consumer_path,
    consumer_tree: None,
    original_zip_sha256: zip_snap.sha256,
    budget: cfg.budget,
    repeat: cfg.repeat,
    missing_candidates: diff.missing_candidates,
    content_drifted_paths: diff.content_drifted_paths,
    excluded_noise_paths: diff.excluded_noise_paths,
    rejected_unsafe_paths: diff.rejected_unsafe_paths,
    packaging_clues: all_clues,
    remediation_hints: [],
    targets: [],
  }
  if !diff.rejected_unsafe_paths.is_empty() && cfg.strict_unsafe_paths {
    for target in cfg.targets {
      base_report.targets.push({
        target,
        consumer_cmd: substitute_target(cfg.consumer_cmd_template, target),
        consumer_target_verified: false,
        status: @core.TargetStatus::UnsafePathRejected,
        detail: "unsafe path detected in archive or source tree; aborting without reading escaped files",
        recovered_files: [],
        replaced_drifted_files: [],
        unconverged_passing_subset: [],
        recovered_zip_sha256: "",
        original_exit_code: 0,
        original_error_signature: "",
        rollback_verified: false,
        trials_used: 0,
        cold_installs: 0,
        repro_commands: [],
        trial_log: [],
      })
    }
    return Ok(base_report)
  }
  if @core.verify_source_identity(tree.files, manifest) is Err(e) {
    return Err(e)
  }
  let consumer = match read_consumer_tree(cfg.consumer_path) {
    Ok(snapshot) => snapshot
    Err(e) => return Err(e)
  }
  let base_report = {
    ..base_report,
    consumer_tree: Some(consumer.evidence(bind_executables=!(@async.platform is Windows))),
  }
  let work_root = match pack_work_root {
    Some(root) => root
    None =>
      match create_work_root(cfg.work_dir, cfg.out_dir, "moonpacktrace-") {
        Ok(w) => w
        Err(e) => return Err(e)
      }
  }
  defer {
    if !cfg.keep_work && pack_work_root is None {
      @async.protect_from_cancel(() => safe_rmdir(work_root))
    }
  }
  let registry = LoopbackRegistry::new(
    owner,
    pkg,
    manifest.version,
    orig_zip_bytes,
    zip_snap.sha256,
    cfg.upstream_url,
    cfg.upstream_cache_dir,
  )
  let addr = @socket.Addr::parse("127.0.0.1:0") catch {
    e => return Err("failed to parse loopback addr: " + e.to_string())
  }
  let server = @http.Server(addr, reuse_addr=true) catch {
    e => return Err("failed to bind loopback HTTP registry: " + e.to_string())
  }
  defer server.close()
  let port = server.addr.port()
  let patcher = @core.ZipPatcher::new(zip_snap)
  let index_snapshot = prepare_registry_index(cfg.upstream_cache_dir, consumer.files, manifest, owner, pkg)
  let next_trial_id : Ref[Int] = { val: 0 }
  let targets_out : Array[@core.TargetReport] = []
  let run_err = try {
    @async.with_task_group(async fn(group) {
      group.spawn_bg(no_wait=true, allow_failure=true, async fn() {
        server.run_forever(allow_failure=true, async fn(req, _reader, conn) {
          handle_registry_request(registry, req, conn)
        })
      })
      for target in cfg.targets {
        let rep = diagnose_single_target(
          cfg,
          target,
          is_standard_moon_cmd(substitute_target(cfg.consumer_cmd_template, target)),
          work_root,
          port,
          registry,
          manifest,
          orig_zip_bytes,
          zip_snap.sha256,
          patcher,
          tree,
          consumer,
          diff,
          next_trial_id,
          index_snapshot,
          all_clues,
          strategy,
        )
        targets_out.push(rep)
      }
    })
    None
  } catch {
    e => Some(e.to_string())
  }
  match run_err {
    Some(e) => return Err("diagnosis runtime failure: " + e)
    None => ()
  }
  Ok({
    ..base_report,
    remediation_hints: diagnosis_remediation_hints(all_clues, targets_out),
    targets: targets_out,
  })
}

///|
async fn publish_files(
  stage : String,
  out_dir : String,
  files : Array[String],
  diagnosis_only? : Bool = false,
) -> Result[Unit, String] {
  let lock = join_path(out_dir, ".mpt-publish")
  @fs.mkdir(lock, permission=0o700) catch {
    e => return Err("could not acquire publication directory '" + lock + "': " + e.to_string())
  }
  let backups : Array[String] = []
  let installed : Array[String] = []
  try {
    // Test under the publication lock, before moving any existing reports.
    if diagnosis_only && @fs.exists(join_path(out_dir, "packed.zip")) {
      fail("diagnose output already contains packed.zip; choose a separate --out directory")
    }
    for file in files {
      let dst = join_path(out_dir, file)
      if @fs.exists(dst) {
        if !(@fs.kind(dst, follow_symlink=false) is @fs.FileKind::Regular) {
          fail("expected regular output file: " + dst)
        }
        @fs.rename(dst, join_path(lock, file))
        backups.push(file)
      }
    }
    for file in files {
      @fs.rename(join_path(stage, file), join_path(out_dir, file))
      installed.push(file)
    }
  } catch {
    publish_error => {
      try {
        for file in installed {
          @fs.rename(join_path(out_dir, file), join_path(stage, file))
        }
        for file in backups {
          @fs.rename(join_path(lock, file), join_path(out_dir, file))
        }
      } catch {
        restore_error =>
          return Err("publication failed: " + publish_error.to_string() +
            "; restore failed: " + restore_error.to_string() + "; inspect " + lock)
      }
      @fs.rmdir(lock) catch {
        e => return Err("publication failed: " + publish_error.to_string() +
          "; could not release " + lock + ": " + e.to_string())
      }
      return Err("publication failed: " + publish_error.to_string())
    }
  }
  @fs.rmdir(lock, recursive=true) catch {
    e => return Err("outputs published, but could not remove " + lock + ": " + e.to_string())
  }
  Ok(())
}

///|
async fn write_report_outputs(
  out_dir : String,
  report : @core.DiagnosisReport,
  packed? : Bytes,
) -> Result[Unit, String] {
  if out_dir.is_empty() {
    return Ok(())
  }
  let stage = fresh_work_root(out_dir, "mpt-p-") catch {
    e => return Err("failed to stage outputs in '" + out_dir + "': " + e.to_string())
  }
  defer @async.protect_from_cancel(() => safe_rmdir(stage))
  let files : Array[String] = []
  let json = report.to_json_value()
  if json is Object(fields) &&
    report.targets.any(t => t.status == @core.TargetStatus::Recovered) {
    fields["replay_argv"] = Json::array([
      Json::string("moonpacktrace"), Json::string("replay"),
      Json::string("--report"), Json::string(join_path(out_dir, "report.json")),
    ])
  }
  let markdown = report.render_markdown()
  let markdown = if packed is Some(bytes) {
    @fs.write_file(join_path(stage, "packed.zip"), bytes, create_mode=CreateNew) catch {
      e => return Err("failed to write packed.zip: " + e.to_string())
    }
    files.push("packed.zip")
    let (code, status) = report.pack_gate_result()
    if json is Object(fields) {
      fields["pack_status"] = Json::string(status)
      fields["pack_exit_code"] = Json::number(code.to_double())
    }
    "**Pack gate:** " + status + " (exit " + code.to_string() + ")\n\n" + markdown
  } else {
    markdown
  }
  let json_path = join_path(stage, "report.json")
  @fs.write_file(
    json_path,
    json.stringify(indent=2) + "\n",
    create_mode=CreateNew,
  ) catch {
    e => return Err("failed to write report.json: " + e.to_string())
  }
  let md_path = join_path(stage, "report.md")
  @fs.write_file(
    md_path,
    markdown,
    create_mode=CreateNew,
  ) catch {
    e => return Err("failed to write report.md: " + e.to_string())
  }
  files.push("report.md")
  files.push("report.json")
  // Finish the short replacement/rollback sequence even if the caller cancels.
  @async.protect_from_cancel(() =>
    publish_files(stage, out_dir, files, diagnosis_only=packed is None)
  )
}

///|
fn matches_replay_failure(record : @core.TargetReport, trial : TrialOutcome) -> Bool {
  let original = record.original_error_signature
  @core.rollback_matches(record.original_exit_code, original, trial.exit_code, trial.signature) ||
  trial.legacy_signatures.any(signature =>
    @core.rollback_matches(record.original_exit_code, original, trial.exit_code, signature),
  )
}

///|
fn replay_trial_summary(trial : TrialOutcome, paths : Array[String]) -> String {
  let diagnostic = if trial.infra_error.is_empty() { trial.signature } else { trial.infra_error }
  let summary = StringBuilder()
  summary.write_string("exit=" + trial.exit_code.to_string())
  let parts : Array[String] = []
  for text in [diagnostic, trial.stdout] {
    let mut added = 0
    for line in @core.normalize_diagnostic(text, paths).split("\n") {
      let line = line.to_owned()
      if line.is_empty() || line.has_prefix("exit=") || parts.contains(line) {
        continue
      }
      parts.push(line)
      added = added + 1
      if added == 3 {
        break
      }
    }
  }
  for i = 0; i < parts.length(); i = i + 1 {
    let chars = parts[i].to_array()
    summary.write_string(if i == 0 { " · " } else { " / " })
    for j = 0; j < chars.length() && j < 160; j = j + 1 {
      summary.write_char(chars[j])
    }
    if chars.length() > 160 {
      summary.write_string("…")
    }
  }
  summary.to_string()
}

///|
pub async fn run_replay(
  report_path : String,
  repeat_override : Int?,
  upstream_url : String,
  upstream_cache_dir : String?,
  work_dir : String?,
  timeout_ms : Int,
  trust_report_cmd? : Bool = false,
  zip_override? : String,
  tree_override? : String,
  consumer_override? : String,
  allow_consumer_change? : Bool = false,
) -> (Int, String) {
  let report_text = @fs.read_file(report_path).text() catch {
    e => return (2, "replay failed: cannot read report: " + e.to_string())
  }
  let report = match @core.parse_report_json(report_text) {
    Ok(r) => r
    Err(e) => return (2, "replay failed: invalid report JSON: " + e)
  }
  if !report.targets.any(target => target.status == @core.TargetStatus::Recovered) {
    return (2, "replay failed: report contains no RECOVERED targets to replay")
  }
  for t in report.targets {
    if t.status != @core.TargetStatus::Recovered {
      continue
    }
    match validate_consumer_command(t.consumer_cmd, t.target) {
      Err(e) => return (2, "replay rejected: " + e)
      Ok(false) if !trust_report_cmd =>
        return (2, "replay refused untrusted custom consumer_cmd '" + t.consumer_cmd + "' (pass --trust-report-cmd only if you trust this report)")
      _ => ()
    }
  }
  let legacy_replay = report.tool_version == "0.3.0" ||
    report.tool_version == "0.2.0" || report.tool_version == "0.1.0"
  let zip_path = zip_override.unwrap_or(report.zip_path)
  let tree_path = tree_override.unwrap_or(report.tree_path)
  let consumer_path = consumer_override.unwrap_or(report.consumer_path)
  let orig_bytes = (@fs.read_file(zip_path) catch {
    e =>
      return (
        2,
        "replay failed: cannot read zip '" +
        zip_path +
        "': " +
        e.to_string(),
      )
  }).binary()
  let zip_snap = match @core.inspect_zip_bytes(orig_bytes, expected_sha256=report.original_zip_sha256) {
    Ok(snapshot) => snapshot
    Err(e) => return (2, "replay rejected: " + e)
  }
  let actual_orig_sha = zip_snap.sha256
  if !zip_snap.unsafe_paths.is_empty() {
    return (15, "replay rejected: original ZIP contains unsafe paths")
  }
  let manifest = match @core.extract_manifest_from_zip(zip_snap) {
    Ok(m) => m
    Err(e) => return (2, "replay failed: " + e)
  }
  if report.module_name != manifest.name || report.module_version != manifest.version {
    return (2, "replay rejected: report module name/version differs from original ZIP")
  }
  let (owner, pkg) = match @core.split_module_name(manifest.name) {
    Ok(p) => p
    Err(e) => return (2, "replay failed: " + e)
  }
  let tree = match scan_source_tree(tree_path) {
    Ok(t) => t
    Err(e) => return (2, "replay failed: " + e)
  }
  if !tree.unsafe_paths.is_empty() {
    return (15, "replay rejected: source tree contains unsafe paths")
  }
  if @core.verify_source_identity(tree.files, manifest) is Err(e) {
    return (2, "replay rejected: " + e)
  }
  let consumer = match read_consumer_tree(consumer_path) {
    Ok(snapshot) => snapshot
    Err(e) => return (2, "replay failed: " + e)
  }
  let bind_executables = report.consumer_tree is Some(recorded) && recorded.binds_executables
  let current_evidence = consumer.evidence(bind_executables~)
  let changed_consumer = match report.consumer_tree {
    Some(recorded) => {
      let different = recorded.sha256 != current_evidence.sha256
      if different && !allow_consumer_change {
        return (2, "replay rejected: consumer tree SHA-256 mismatch (consumer_binding: changed; expected " + recorded.sha256 + ", got " + current_evidence.sha256 + "). Use --allow-consumer-change to revalidate a different consumer case.")
      }
      different
    }
    None => {
      if report.schema_version == "1.2" {
        return (2, "replay rejected: report is missing consumer tree evidence")
      }
      false
    }
  }
  let repeat = match repeat_override {
    Some(r) => if r < 1 { 1 } else { r }
    None => if report.repeat < 1 { 1 } else { report.repeat }
  }
  let work_root = match create_work_root(work_dir, "", "moonpacktrace-replay-") {
    Ok(w) => w
    Err(e) => return (2, "replay failed: " + e)
  }
  defer @async.protect_from_cancel(() => safe_rmdir(work_root))
  let registry = LoopbackRegistry::new(
    owner,
    pkg,
    manifest.version,
    orig_bytes,
    actual_orig_sha,
    upstream_url,
    upstream_cache_dir,
  )
  let addr = @socket.Addr::parse("127.0.0.1:0") catch {
    e => return (2, "replay failed: invalid addr: " + e.to_string())
  }
  let server = @http.Server(addr, reuse_addr=true) catch {
    e => return (2, "replay failed: bind error: " + e.to_string())
  }
  defer server.close()
  let port = server.addr.port()
  let next_trial_id : Ref[Int] = { val: 0 }
  let patcher = @core.ZipPatcher::new(zip_snap)
  let index_snapshot = prepare_registry_index(upstream_cache_dir, consumer.files, manifest, owner, pkg)
  let mut all_ok = true
  let details : Array[String] = []
  let redact_paths = [consumer.root_real, tree.root_real, work_root]
  for path in [zip_path, report_path] {
    if @path.Path(path).is_absolute() {
      redact_paths.push(path)
    }
  }
  if report.consumer_tree is None {
    details.push("consumer_binding: unbound (legacy report; the original consumer bytes are unknown)")
  } else if changed_consumer {
    details.push("consumer_binding: changed (SHA-256 " + current_evidence.sha256 + ")")
  } else {
    details.push("consumer_binding: matched (SHA-256 " + current_evidence.sha256 + ")")
  }
  if report.consumer_tree is Some(recorded) && !recorded.binds_executables {
    details.push("consumer executable permissions were not recorded")
  }
  if has_workspace_manifest(tree_path) || has_workspace_manifest(consumer_path) {
    details.push("workspace warning: moon.work detected; replay uses isolated registry dependencies")
  }
  let exec_err = try {
    @async.with_task_group(async fn(group) {
      group.spawn_bg(no_wait=true, allow_failure=true, async fn() {
        server.run_forever(allow_failure=true, async fn(req, _reader, conn) {
          handle_registry_request(registry, req, conn)
        })
      })
      for t in report.targets {
        if t.status != @core.TargetStatus::Recovered {
          details.push(
            t.target + ": skipped (recorded status=" + t.status.as_str() + ")",
          )
          continue
        }
        if !is_standard_moon_cmd(t.consumer_cmd) {
          details.push(t.target + ": consumer target is unverified for this custom command")
        }
        if t.recovered_files.is_empty() && t.replaced_drifted_files.is_empty() {
          all_ok = false
          details.push(
            t.target +
            ": FAIL (recorded status RECOVERED has empty recovered_files and replaced_drifted_files)",
          )
          continue
        }
        if !t.replaced_drifted_files.is_empty() &&
          report.diagnosis_mode != "missing-or-drifted" {
          all_ok = false
          details.push(
            t.target +
            ": FAIL (report contains replaced_drifted_files under diagnosis_mode=" +
            report.diagnosis_mode +
            ")",
          )
          continue
        }
        let missing_pairs = match collect_file_pairs(tree.files, t.recovered_files) {
          Ok(p) => p
          Err(e) => {
            all_ok = false
            details.push(t.target + ": FAIL (" + e + ")")
            continue
          }
        }
        let drifted_pairs = match
          collect_file_pairs(tree.files, t.replaced_drifted_files) {
          Ok(p) => p
          Err(e) => {
            all_ok = false
            details.push(t.target + ": FAIL (" + e + ")")
            continue
          }
        }
        let (rec_bytes, rec_sha) = match patcher.build(missing_pairs, drifted_pairs) {
          Ok(p) => p
          Err(e) => {
            all_ok = false
            details.push(t.target + ": FAIL (" + e + ")")
            continue
          }
        }
        if rec_sha != t.recovered_zip_sha256 {
          all_ok = false
          details.push(
            t.target +
            ": FAIL (recovered ZIP SHA-256 mismatch: expected " +
            t.recovered_zip_sha256 +
            ", got " +
            rec_sha +
            ")",
          )
          continue
        }
        // 1. Original fails
        next_trial_id.val = next_trial_id.val + 1
        let o1 = run_isolated_trial(
          work_root,
          next_trial_id.val,
          port,
          registry,
          manifest,
          orig_bytes,
          actual_orig_sha,
          consumer,
          t.consumer_cmd,
          index_snapshot,
          timeout_ms,
          false,
          target=t.target,
          legacy_replay~,
        )
        if !o1.infra_error.is_empty() ||
          o1.passed ||
          (!changed_consumer && !matches_replay_failure(t, o1)) {
          all_ok = false
          details.push(
            t.target +
            ": FAIL (" +
            (if changed_consumer { "original ZIP did not fail the new consumer case" } else { "original ZIP did not reproduce recorded failure" }) +
            "; " + replay_trial_summary(o1, redact_paths) +
            ")",
          )
          continue
        }
        // 2. Patched passes repeat times
        let mut patch_ok = true
        for _r = 0; _r < repeat; _r = _r + 1 {
          next_trial_id.val = next_trial_id.val + 1
          let pr = run_isolated_trial(
            work_root,
            next_trial_id.val,
            port,
            registry,
            manifest,
            rec_bytes,
            rec_sha,
            consumer,
            t.consumer_cmd,
            index_snapshot,
            timeout_ms,
            false,
            target=t.target,
          )
          if !pr.infra_error.is_empty() || !pr.passed {
            patch_ok = false
            details.push(
              t.target +
              ": FAIL (recovered ZIP did not pass: " +
              replay_trial_summary(pr, redact_paths) +
              ")",
            )
            break
          }
        }
        if !patch_ok {
          all_ok = false
          continue
        }
        // 3. Rollback fails and matches original signature
        next_trial_id.val = next_trial_id.val + 1
        let rb = run_isolated_trial(
          work_root,
          next_trial_id.val,
          port,
          registry,
          manifest,
          orig_bytes,
          actual_orig_sha,
          consumer,
          t.consumer_cmd,
          index_snapshot,
          timeout_ms,
          false,
          target=t.target,
          legacy_replay~,
        )
        let rollback_same = if changed_consumer {
          @core.rollback_matches(o1.exit_code, o1.signature, rb.exit_code, rb.signature)
        } else {
          matches_replay_failure(t, rb)
        }
        if !rb.infra_error.is_empty() || rb.passed || !rollback_same {
          all_ok = false
          details.push(
            t.target + ": FAIL (rollback failure fingerprint did not match: " + replay_trial_summary(rb, redact_paths) + ")",
          )
          continue
        }
        details.push(
          t.target +
          ": PASS (orig=" +
          actual_orig_sha +
          ", recovered=" +
          rec_sha +
          ", repeats=" +
          repeat.to_string() +
          ")",
        )
      }
    })
    None
  } catch {
    e => Some(e.to_string())
  }
  match exec_err {
    Some(e) => return (2, "replay runtime error: " + e)
    None => ()
  }
  let sb = StringBuilder()
  sb.write_string(if changed_consumer { "REVALIDATION" } else { "REPLAY" })
  sb.write_string(if all_ok { " PASS\n" } else { " FAIL\n" })
  for d in details {
    sb.write_string("  - " + d + "\n")
  }
  (if all_ok { 0 } else { 2 }, sb.to_string())
}
