///|
fn matches_replay_failure(
  record : @core.TargetReport,
  trial : TrialOutcome,
  legacy_replay : Bool,
) -> Bool {
  let original = record.original_error_signature
  @core.rollback_matches(
    record.original_exit_code,
    original,
    trial.exit_code,
    trial.signature,
  ) ||
  (
    legacy_replay &&
    record.target == "native" &&
    is_standard_moon_cmd(record.consumer_cmd) &&
    @core.legacy_stub_matches(
      record.original_exit_code,
      original,
      trial.exit_code,
      trial.signature,
    )
  ) ||
  trial.legacy_signatures.any(signature => {
    @core.rollback_matches(
      record.original_exit_code,
      original,
      trial.exit_code,
      signature,
    )
  })
}

///|
fn replay_trial_summary(trial : TrialOutcome, paths : Array[String]) -> String {
  let diagnostic = if trial.infra_error.is_empty() {
    trial.signature
  } else {
    trial.infra_error
  }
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
// Schema 1.1 was still emitted by early 0.4.0 builds. Only real legacy
// combinations may use the unbound, potentially log-free replay path.
fn compatible_replay_schema(report : @core.DiagnosisReport) -> Bool {
  match report.schema_version {
    "1.2" => !["0.1.0", "0.2.0", "0.3.0"].contains(report.tool_version)
    "1.0" | "1.1" => {
      if report.consumer_tree is Some(_) || report.search_strategy == "adaptive" {
        return false
      }
      match (report.schema_version, report.tool_version) {
        ("1.0", "0.1.0") => report.diagnosis_mode == "missing-only"
        ("1.1", "0.2.0" | "0.3.0" | "0.4.0") => true
        _ => false
      }
    }
    _ => false
  }
}

///|
// Historical evidence must agree with the recovery being replayed. Reports
// predating schema 1.2 can lack logs, so keep their live verification path.
fn check_recovery_history(
  report : @core.DiagnosisReport,
  t : @core.TargetReport,
) -> String? {
  let changes : Map[String, Bool] = Map([])
  for paths in [t.recovered_files, t.replaced_drifted_files] {
    for path in paths {
      changes[path] = true
    }
  }
  if changes.is_empty() {
    return Some("RECOVERED has no recovery paths")
  }
  if !t.replaced_drifted_files.is_empty() &&
    report.diagnosis_mode != "missing-or-drifted" {
    return Some(
      "report contains replaced_drifted_files under diagnosis_mode=" +
      report.diagnosis_mode,
    )
  }
  if report.schema_version != "1.2" && t.trial_log.is_empty() {
    return None
  }
  if !t.recovered_files.all(path => report.missing_candidates.contains(path)) ||
    !t.replaced_drifted_files.all(path => {
      report.content_drifted_paths.contains(path)
    }) {
    return Some("recovery paths contradict the reported candidates")
  }
  let log = t.trial_log
  if log.length() != t.cold_installs ||
    log.is_empty() ||
    log[log.length() - 1].phase != "rollback" {
    return Some("incomplete recovery trial_log")
  }
  let expected_files = full_candidate_paths(
    report.missing_candidates,
    report.content_drifted_paths,
    report.diagnosis_mode == "missing-or-drifted",
  )
  for i = 1; i < expected_files.length(); i = i + 1 {
    if @core.lex_compare(expected_files[i - 1], expected_files[i]) >= 0 {
      return Some("duplicate or unordered full_backfill candidates")
    }
  }
  // Every successful probe becomes the parent of all subsequent probes.
  // Probe order follows the strategy and need not be lexicographic.
  let mut passing : Map[String, Bool] = Map([])
  for path in expected_files {
    passing[path] = true
  }
  let mut baselines = 0
  let mut backfills = 0
  let mut probes = 0
  let mut passes = 0
  for i, trial in log {
    if trial.target_zip_fetches <= 0 || !trial.infra_error.is_empty() {
      return Some("missing consumption evidence in trial_log")
    }
    if trial.passed != (trial.exit_code == 0) {
      return Some("exit code contradicts trial_log result")
    }
    match trial.phase {
      "original_baseline" | "rollback" => {
        if trial.zip_sha256 != report.original_zip_sha256 {
          return Some("original SHA-256 mismatch in trial_log")
        }
        if trial.passed ||
          !trial.added_files.is_empty() ||
          !@core.rollback_matches(
            t.original_exit_code,
            t.original_error_signature,
            trial.exit_code,
            trial.signature_preview,
          ) {
          return Some("failure evidence contradicts trial_log")
        }
        if trial.phase == "original_baseline" {
          if i != baselines {
            return Some("out-of-order original_baseline")
          }
          baselines += 1
        } else if i != log.length() - 1 {
          return Some("unexpected rollback in trial_log")
        }
      }
      "full_backfill" => {
        if i != baselines + backfills ||
          !trial.passed ||
          trial.added_files.is_empty() ||
          trial.added_files != expected_files ||
          trial.zip_sha256 == report.original_zip_sha256 ||
          (backfills > 0 && trial.zip_sha256 != log[baselines].zip_sha256) {
          return Some("invalid full_backfill in trial_log")
        }
        backfills += 1
      }
      "ddmin_probe"
      | "adaptive_focus"
      | "adaptive_bisect"
      | "adaptive_neighbor"
      | "adaptive_trim" => {
        if backfills != report.repeat || passes != 0 {
          return Some("out-of-order search probe in trial_log")
        }
        if trial.phase.has_prefix("adaptive_") !=
          (report.search_strategy == "adaptive") {
          return Some(
            "search probe phase contradicts search_strategy in trial_log",
          )
        }
        if trial.added_files.is_empty() ||
          trial.added_files.length() >= passing.length() {
          return Some(
            "search probe must be a nonempty smaller subset in trial_log",
          )
        }
        let subset : Map[String, Bool] = Map([])
        for path in trial.added_files {
          if !passing.contains(path) || subset.contains(path) {
            return Some(
              "unexpected or duplicate search probe path in trial_log: " + path,
            )
          }
          subset[path] = true
        }
        if trial.passed {
          passing = subset
        }
        probes += 1
      }
      "reverify" => {
        let files : Map[String, Bool] = Map([])
        for path in trial.added_files {
          files[path] = true
        }
        if !trial.passed ||
          trial.exit_code != 0 ||
          trial.zip_sha256 != t.recovered_zip_sha256 ||
          files != changes ||
          files.length() != trial.added_files.length() {
          return Some("recovery evidence contradicts trial_log")
        }
        passes += 1
      }
      _ => return Some("unknown phase in trial_log: " + trial.phase)
    }
  }
  if passing != changes {
    return Some(
      "last passing probe or full_backfill contradicts recovery in trial_log",
    )
  }
  if baselines != report.repeat ||
    backfills != report.repeat ||
    passes != report.repeat {
    return Some("repeat contradicts trial_log")
  }
  if probes != t.trials_used || probes > report.budget {
    return Some("search budget or trial count contradicts trial_log")
  }
  None
}

///|
// A skipped target can still affect the gate verdict. Check its recorded
// evidence without launching a consumer that the user did not ask to replay.
fn check_skipped_history(
  report : @core.DiagnosisReport,
  t : @core.TargetReport,
) -> String? {
  if report.schema_version != "1.2" {
    return None
  }
  if t.rollback_verified ||
    !t.recovered_files.is_empty() ||
    !t.replaced_drifted_files.is_empty() ||
    !t.recovered_zip_sha256.is_empty() {
    return Some("recovery fields contradict " + t.status.as_str())
  }
  if t.trial_log.length() != t.cold_installs {
    return Some("cold_installs contradicts trial_log")
  }
  if t.status == @core.TargetStatus::OriginalAlreadyPasses &&
    (
      t.original_exit_code != 0 ||
      t.trials_used != 0 ||
      t.cold_installs != report.repeat ||
      !t.trial_log.all(trial => {
        trial.phase == "original_baseline" &&
        trial.zip_sha256 == report.original_zip_sha256 &&
        trial.added_files.is_empty() &&
        trial.passed &&
        trial.exit_code == 0 &&
        trial.target_zip_fetches > 0 &&
        trial.infra_error.is_empty()
      })
    ) {
    return Some("ORIGINAL_ALREADY_PASSES contradicts trial_log")
  }
  None
}

///|
// All recovered targets used the same full set of candidates. Rebuild it
// once, including opt-in replacements, before starting any consumer.
fn verify_full_backfill(
  report : @core.DiagnosisReport,
  patcher : @core.ZipPatcher,
  files : Map[String, Bytes],
) -> Result[Unit, String] {
  let additions = match collect_file_pairs(files, report.missing_candidates) {
    Ok(pairs) => pairs
    Err(e) => return Err(e)
  }
  let replacements = if report.diagnosis_mode == "missing-or-drifted" {
    match collect_file_pairs(files, report.content_drifted_paths) {
      Ok(pairs) => pairs
      Err(e) => return Err(e)
    }
  } else {
    []
  }
  let digest = match patcher.build(additions, replacements) {
    Ok((_, hash)) => hash
    Err(e) => return Err(e)
  }
  for target in report.targets {
    if target.status == @core.TargetStatus::Recovered {
      for trial in target.trial_log {
        if trial.phase == "full_backfill" && trial.zip_sha256 != digest {
          return Err(
            target.target + ": rebuilt ZIP SHA-256 differs from trial_log",
          )
        }
      }
    }
  }
  Ok(())
}

///|
// Check the actual bytes of failed probes too. Their hashes cannot be
// inferred from the recovered ZIP. Do not run the historical commands.
fn verify_probe_archives(
  report : @core.DiagnosisReport,
  patcher : @core.ZipPatcher,
  files : Map[String, Bytes],
) -> Result[Unit, String] {
  let drifted : Map[String, Bool] = Map([])
  for path in report.content_drifted_paths {
    drifted[path] = true
  }
  let replace = report.diagnosis_mode == "missing-or-drifted"
  for target in report.targets {
    guard target.status == @core.TargetStatus::Recovered else { continue }
    for i, trial in target.trial_log {
      guard trial.phase == "ddmin_probe" || trial.phase.has_prefix("adaptive_") else {
        continue
      }
      let label = target.target + " probe trial_log[" + i.to_string() + "]"
      match
        build_trial_zip(patcher, files, trial.added_files, drifted, replace) {
        Err(e) => return Err(label + ": " + e)
        Ok((_, digest)) =>
          if digest != trial.zip_sha256 {
            return Err(label + ": rebuilt probe ZIP SHA-256 mismatch")
          }
      }
    }
  }
  Ok(())
}

///|
pub async fn run_replay(
  report_path : String,
  repeat_override : Int32?,
  upstream_url : String,
  upstream_cache_dir : String?,
  work_dir : String?,
  timeout_ms : Int32,
  trust_report_cmd~ : Bool = false,
  zip_override? : String,
  tree_override? : String,
  consumer_override? : String,
  allow_consumer_change~ : Bool = false,
) -> (Int32, String) {
  let report_text = @fs.read_file(report_path).text() catch {
    e => return (2, "replay failed: cannot read report: " + e.to_string())
  }
  fn check_command(t : @core.TargetReport, schema : String) -> String? {
    match validate_consumer_command(t.consumer_cmd, t.target) {
      Err(e) => Some(e)
      Ok(false) if !trust_report_cmd =>
        Some(
          "replay refused untrusted custom consumer_cmd '" +
          t.consumer_cmd +
          "' (pass --trust-report-cmd only if you trust this report)",
        )
      Ok(verified) if schema == "1.2" && verified != t.consumer_target_verified =>
        Some("target_verification contradicts consumer command")
      _ => None
    }
  }
  let report = match
    @core.parse_replay_report_json(report_text, check_command~) {
    Ok(r) => r
    Err(e) => return (2, "replay failed: invalid report JSON: " + e)
  }
  if !report.targets.any(target => {
      target.status == @core.TargetStatus::Recovered
    }) {
    return (2, "replay failed: report contains no RECOVERED targets to replay")
  }
  if !compatible_replay_schema(report) {
    return (
      2,
      "replay rejected: schema_version " +
      report.schema_version +
      " conflicts with tool_version " +
      report.tool_version +
      " or report features",
    )
  }
  for t in report.targets {
    if t.status != @core.TargetStatus::Recovered {
      if check_skipped_history(report, t) is Some(reason) {
        return (2, "replay rejected: " + t.target + ": " + reason)
      }
      continue
    }
    if check_recovery_history(report, t) is Some(reason) {
      return (2, "replay rejected: " + t.target + ": " + reason)
    }
  }
  let legacy_replay = report.tool_version == "0.3.0" ||
    report.tool_version == "0.2.0" ||
    report.tool_version == "0.1.0"
  let zip_path = zip_override.unwrap_or(report.zip_path)
  let tree_path = tree_override.unwrap_or(report.tree_path)
  let consumer_path = consumer_override.unwrap_or(report.consumer_path)
  let orig_bytes = (@fs.read_file(zip_path) catch {
    e =>
      return (
        2,
        "replay failed: cannot read zip '" + zip_path + "': " + e.to_string(),
      )
  }).binary()
  let zip_snap = match
    @core.inspect_zip_bytes(
      orig_bytes,
      expected_sha256=report.original_zip_sha256,
    ) {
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
  if report.module_name != manifest.name ||
    report.module_version != manifest.version {
    return (
      2, "replay rejected: report module name/version differs from original ZIP",
    )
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
  let patcher = @core.ZipPatcher::new(zip_snap)
  if report.targets.any(t => {
      t.status == @core.TargetStatus::Recovered && !t.trial_log.is_empty()
    }) {
    if verify_full_backfill(report, patcher, tree.files) is Err(e) {
      return (2, "replay rejected: invalid full_backfill: " + e)
    }
    if verify_probe_archives(report, patcher, tree.files) is Err(e) {
      return (2, "replay rejected: " + e)
    }
  }
  let consumer = match read_consumer_tree(consumer_path) {
    Ok(snapshot) => snapshot
    Err((code, e)) => return (code, "replay failed: " + e)
  }
  let bind_executables = report.consumer_tree is Some(recorded) &&
    recorded.binds_executables
  let current_evidence = consumer.evidence(bind_executables~)
  let changed_consumer = match report.consumer_tree {
    Some(recorded) => {
      let different = recorded.sha256 != current_evidence.sha256
      if different && !allow_consumer_change {
        return (
          2,
          "replay rejected: consumer tree SHA-256 mismatch (consumer_binding: changed; expected " +
          recorded.sha256 +
          ", got " +
          current_evidence.sha256 +
          "). Use --allow-consumer-change to revalidate a different consumer case.",
        )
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
  if work_dir is Some(dir) {
    let parent = resolve_output_dir(@path.Path(dir).resolve()).to_string() catch {
      e =>
        return (
          2,
          "replay failed: could not resolve work directory: " + e.to_string(),
        )
    }
    for source in [tree.root_real, consumer.root_real] {
      if @core.is_safe_tree_target(source, parent) {
        return (2, "replay requires --work-dir outside --tree and --consumer")
      }
    }
  }
  let work_root = match
    create_work_root(work_dir, "", "moonpacktrace-replay-") {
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
  let next_trial_id : Ref[Int32] = { val: 0, }
  let index_snapshot = prepare_registry_index(
    upstream_cache_dir,
    consumer.files,
    manifest,
    owner,
    pkg,
  )
  let mut all_ok = true
  let details : Array[String] = []
  if report.schema_version != "1.2" {
    details.push(
      "legacy report: schema_version " +
      report.schema_version +
      ", original consumer bytes unbound; only available recovery logs can be checked",
    )
  }
  if report.targets.any(t => {
      t.status == @core.TargetStatus::Recovered &&
      t.trials_used > 0 &&
      !t.trial_log.is_empty()
    }) {
    details.push(
      "search probe ZIPs verified; historical probe commands were not rerun",
    )
  }
  if report.targets.any(t => t.status != @core.TargetStatus::Recovered) {
    details.push(
      "partial replay: only RECOVERED targets are checked; this result does not authorize publication",
    )
  }
  if report.targets.any(t => {
      t.status == @core.TargetStatus::Recovered && t.trial_log.is_empty()
    }) {
    details.push("legacy report: recovery trial history unavailable")
  }
  let redact_paths = [consumer.root_real, tree.root_real, work_root]
  for path in [zip_path, report_path] {
    if @path.Path(path).is_absolute() {
      redact_paths.push(path)
    }
  }
  if report.consumer_tree is None {
    details.push(
      "consumer_binding: unbound (legacy report; the original consumer bytes are unknown)",
    )
  } else if changed_consumer {
    details.push(
      "consumer_binding: changed (SHA-256 " + current_evidence.sha256 + ")",
    )
  } else {
    details.push(
      "consumer_binding: matched (SHA-256 " + current_evidence.sha256 + ")",
    )
  }
  if report.consumer_tree is Some(recorded) && !recorded.binds_executables {
    details.push("consumer executable permissions were not recorded")
  }
  if has_workspace_manifest(tree_path) || has_workspace_manifest(consumer_path) {
    details.push(
      "workspace warning: moon.work detected; replay uses isolated registry dependencies",
    )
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
          details.push(
            t.target + ": consumer target is unverified for this custom command",
          )
        }
        let missing_pairs = match
          collect_file_pairs(tree.files, t.recovered_files) {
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
        let (rec_bytes, rec_sha) = match
          patcher.build(missing_pairs, drifted_pairs) {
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
        // Some 0.4.0 reports hashed Moon's warning about both workspace flags.
        // Reproduce that environment only for the affected historical case.
        let legacy_workspace = report.schema_version == "1.1" &&
          report.tool_version == "0.4.0" &&
          t.original_error_signature.contains(
            "\n" + @core.workspace_deprecation,
          )
        if legacy_workspace {
          details.push(t.target + ": reproducing legacy Moon workspace warning")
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
          replay_signature=t.original_error_signature,
          legacy_workspace~,
        )
        if !o1.infra_error.is_empty() ||
          o1.passed ||
          (!changed_consumer && !matches_replay_failure(t, o1, legacy_replay)) {
          all_ok = false
          details.push(
            t.target +
            ": FAIL (" +
            (if changed_consumer {
              "original ZIP did not fail the new consumer case"
            } else {
              "original ZIP did not reproduce recorded failure"
            }) +
            "; " +
            replay_trial_summary(o1, redact_paths) +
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
            legacy_workspace~,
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
          replay_signature=t.original_error_signature,
          legacy_workspace~,
        )
        let rollback_same = if changed_consumer {
          @core.rollback_matches(
            o1.exit_code,
            o1.signature,
            rb.exit_code,
            rb.signature,
          )
        } else {
          matches_replay_failure(t, rb, legacy_replay)
        }
        if !rb.infra_error.is_empty() || rb.passed || !rollback_same {
          all_ok = false
          details.push(
            t.target +
            ": FAIL (rollback failure fingerprint did not match: " +
            replay_trial_summary(rb, redact_paths) +
            ")",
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
