///|
pub let tool_version : String = "0.6.4-dev.1"

///|
#derive(Debug, Eq)
pub(all) enum TargetStatus {
  Recovered
  OriginalAlreadyPasses
  FullBackfillFailed
  BudgetExhausted
  FlakyOracle
  RollbackCheckFailed
  UnsafePathRejected
  InfraError
}

///|
pub fn TargetStatus::as_str(self : TargetStatus) -> String {
  match self {
    Recovered => "RECOVERED"
    OriginalAlreadyPasses => "ORIGINAL_ALREADY_PASSES"
    FullBackfillFailed => "FULL_BACKFILL_FAILED"
    BudgetExhausted => "BUDGET_EXHAUSTED"
    FlakyOracle => "FLAKY_ORACLE"
    RollbackCheckFailed => "ROLLBACK_CHECK_FAILED"
    UnsafePathRejected => "UNSAFE_PATH_REJECTED"
    InfraError => "INFRA_ERROR"
  }
}

///|
pub fn TargetStatus::from_str(s : String) -> TargetStatus? {
  match s {
    "RECOVERED" => Some(Recovered)
    "ORIGINAL_ALREADY_PASSES" => Some(OriginalAlreadyPasses)
    "FULL_BACKFILL_FAILED" => Some(FullBackfillFailed)
    "BUDGET_EXHAUSTED" => Some(BudgetExhausted)
    "FLAKY_ORACLE" => Some(FlakyOracle)
    "ROLLBACK_CHECK_FAILED" => Some(RollbackCheckFailed)
    "UNSAFE_PATH_REJECTED" => Some(UnsafePathRejected)
    "INFRA_ERROR" => Some(InfraError)
    _ => None
  }
}

///|
pub fn TargetStatus::exit_code(self : TargetStatus) -> Int32 {
  match self {
    Recovered => 0
    OriginalAlreadyPasses => 10
    FullBackfillFailed => 11
    BudgetExhausted => 12
    FlakyOracle => 13
    RollbackCheckFailed => 14
    UnsafePathRejected => 15
    InfraError => 2
  }
}

///|
#derive(Debug, Eq, @json.FromJson)
pub(all) struct TrialRecord {
  phase : String
  added_files : Array[String]
  zip_sha256 : String
  exit_code : Int32
  passed : Bool
  target_zip_fetches : Int32
  infra_error : String
  signature_preview : String
}

///|
#derive(Debug, Eq)
pub(all) struct TargetReport {
  target : String
  consumer_cmd : String
  consumer_target_verified : Bool
  status : TargetStatus
  detail : String
  recovered_files : Array[String]
  replaced_drifted_files : Array[String]
  unconverged_passing_subset : Array[String]
  recovered_zip_sha256 : String
  original_exit_code : Int32
  original_error_signature : String
  rollback_verified : Bool
  trials_used : Int32
  cold_installs : Int32
  repro_commands : Array[String]
  trial_log : Array[TrialRecord]
}

///|
#derive(Debug, Eq)
pub(all) struct DiagnosisReport {
  schema_version : String
  tool_version : String
  diagnosis_mode : String
  search_strategy : String
  workspace_warnings : Array[String]
  scope_note : String
  module_name : String
  module_version : String
  zip_path : String
  tree_path : String
  consumer_path : String
  consumer_tree : ConsumerTreeEvidence?
  original_zip_sha256 : String
  budget : Int32
  repeat : Int32
  missing_candidates : Array[String]
  content_drifted_paths : Array[String]
  excluded_noise_paths : Array[String]
  rejected_unsafe_paths : Array[String]
  packaging_clues : Array[PackagingClue]
  remediation_hints : Array[RemediationHint]
  targets : Array[TargetReport]
}

///|
fn str_array_to_json(arr : Array[String]) -> Json {
  let out : Array[Json] = []
  for s in arr {
    out.push(Json::string(s))
  }
  Json::array(out)
}

///|
fn trial_to_json(t : TrialRecord) -> Json {
  let obj : Map[String, Json] = Map([])
  obj["phase"] = Json::string(t.phase)
  obj["added_files"] = str_array_to_json(t.added_files)
  obj["zip_sha256"] = Json::string(t.zip_sha256)
  obj["exit_code"] = Json::number(t.exit_code.to_double())
  obj["passed"] = Json::boolean(t.passed)
  obj["target_zip_fetches"] = Json::number(t.target_zip_fetches.to_double())
  obj["infra_error"] = Json::string(t.infra_error)
  obj["signature_preview"] = Json::string(t.signature_preview)
  Json::object(obj)
}

///|
fn clue_line_to_json(line : Int32?) -> Json {
  match line {
    Some(number) => Json::number(number.to_double())
    None => Json::null()
  }
}

///|
pub fn PackagingClue::to_json_value(c : PackagingClue) -> Json {
  let obj : Map[String, Json] = Map([])
  obj["path"] = Json::string(c.path)
  obj["clue_kind"] = Json::string(c.clue_kind)
  obj["source_file"] = Json::string(c.source_file)
  obj["line"] = clue_line_to_json(c.line)
  obj["rule"] = Json::string(c.rule)
  obj["note"] = Json::string(c.note)
  Json::object(obj)
}

///|
pub fn RemediationHint::to_json_value(h : RemediationHint) -> Json {
  Json::object(
    Map([
      ("path", Json::string(h.path)),
      ("action", Json::string(h.action)),
      ("source_file", Json::string(h.source_file)),
      ("line", clue_line_to_json(h.line)),
      ("suggestion", Json::string(h.suggestion)),
    ]),
  )
}

///|
fn target_report_to_json(r : TargetReport, adaptive~ : Bool) -> Json {
  let obj : Map[String, Json] = Map([])
  obj["target"] = Json::string(r.target)
  obj["consumer_cmd"] = Json::string(r.consumer_cmd)
  obj["target_verification"] = Json::string(
    if r.consumer_target_verified {
      "verified"
    } else {
      "unverified"
    },
  )
  obj["status"] = Json::string(r.status.as_str())
  obj["exit_code"] = Json::number(r.status.exit_code().to_double())
  obj["detail"] = Json::string(r.detail)
  obj["recovered_files"] = str_array_to_json(r.recovered_files)
  obj["replaced_drifted_files"] = str_array_to_json(r.replaced_drifted_files)
  obj["unconverged_passing_subset"] = str_array_to_json(
    r.unconverged_passing_subset,
  )
  obj["recovered_zip_sha256"] = Json::string(r.recovered_zip_sha256)
  obj["original_exit_code"] = Json::number(r.original_exit_code.to_double())
  obj["original_error_signature"] = Json::string(r.original_error_signature)
  obj["rollback_verified"] = Json::boolean(r.rollback_verified)
  obj["trials_used"] = Json::number(r.trials_used.to_double())
  obj["cold_installs"] = Json::number(r.cold_installs.to_double())
  obj["repro_commands"] = str_array_to_json(r.repro_commands)
  let log_arr : Array[Json] = []
  for tr in r.trial_log {
    log_arr.push(trial_to_json(tr))
  }
  obj["trial_log"] = Json::array(log_arr)
  if adaptive {
    obj["removal_checks"] = Json::array(
      r.removal_checks().map(check => check.to_json_value()),
    )
  }
  Json::object(obj)
}

///|
fn parse_semver_uint(text : StringView) -> Int32? {
  if text.is_empty() {
    return None
  }
  let mut value = 0
  let max_value = 2147483647
  for c in text {
    if c < '0' || c > '9' {
      return None
    }
    let digit = c.to_int() - '0'.to_int()
    if value > (max_value - digit) / 10 {
      return None
    }
    value = value * 10 + digit
  }
  Some(value)
}

///|
fn compare_prerelease(actual : Array[String], floor : Array[String]) -> Int32 {
  let count = actual.length().min(floor.length())
  for i = 0; i < count; i = i + 1 {
    let a = actual[i]
    let b = floor[i]
    if a == b {
      continue
    }
    let cmp = match (parse_semver_uint(a[:]), parse_semver_uint(b[:])) {
      (Some(x), Some(y)) => x.compare(y)
      (Some(_), None) => -1
      (None, Some(_)) => 1
      (None, None) => lex_compare(a, b)
    }
    if cmp != 0 {
      return cmp
    }
  }
  actual.length().compare(floor.length())
}

///|
// Replay context binding began in 0.6.2-dev.2. Compare semantic versions so
// future tool_version bumps continue to enforce 0.6.2+ reports automatically.
fn requires_replay_context(version : String) -> Bool {
  let no_build = version.split("+").next().unwrap_or(version[:]).to_owned()
  let (core, prerelease) = match no_build.find("-") {
    Some(idx) =>
      (no_build[:idx].to_owned(), Some(no_build[idx + 1:].to_owned()))
    None => (no_build, None)
  }
  let parts = core.split(".").collect()
  guard parts.length() == 3 else { return false }
  guard parse_semver_uint(parts[0]) is Some(major) &&
    parse_semver_uint(parts[1]) is Some(minor) &&
    parse_semver_uint(parts[2]) is Some(patch) else {
    return false
  }
  if major != 0 {
    return major > 0
  }
  if minor != 6 {
    return minor > 6
  }
  if patch != 2 {
    return patch > 2
  }
  match prerelease {
    None => true
    Some(pre) => {
      if pre.is_empty() {
        return false
      }
      let ids = pre.split(".").map(s => s.to_owned()).collect()
      if ids.any(id => id.is_empty()) {
        return false
      }
      compare_prerelease(ids, ["dev", "2"]) >= 0
    }
  }
}

///|
// Bind run settings that cannot be inferred from a successful subset alone.
// Arrays provide stable ordering across JSON writers. This detects inconsistent
// edits, not an attacker who can replace both the report and its digest.
fn replay_context_digest(
  report : DiagnosisReport,
  obj : Map[String, Json],
) -> String {
  let context : Array[Json] = [
    Json::string(report.schema_version),
    Json::string(report.tool_version),
    Json::string(report.original_zip_sha256),
    Json::string(report.diagnosis_mode),
    Json::string(report.search_strategy),
    Json::number(report.budget.to_double()),
    Json::number(report.repeat.to_double()),
    Json::string(report.zip_path),
    Json::string(report.tree_path),
    Json::string(report.consumer_path),
    obj.get("replay_argv").unwrap_or(Json::null()),
    obj.get("pack_status").unwrap_or(Json::null()),
    obj.get("pack_exit_code").unwrap_or(Json::null()),
  ]
  for t in report.targets {
    context.push(
      Json::array([
        Json::string(t.target),
        Json::string(t.status.as_str()),
        Json::string(t.consumer_cmd),
        Json::boolean(t.consumer_target_verified),
        str_array_to_json(t.repro_commands),
        str_array_to_json(t.trial_log.map(trial => trial.phase)),
      ]),
    )
  }
  sha256_hex(@utf8.encode(Json::array(context).stringify()[:]))
}

///|
pub fn DiagnosisReport::to_json_value(
  self : DiagnosisReport,
  replay_argv? : Array[String],
  packed~ : Bool = false,
) -> Json {
  let obj : Map[String, Json] = Map([])
  obj["schema_version"] = Json::string(self.schema_version)
  obj["tool_version"] = Json::string(self.tool_version)
  obj["diagnosis_mode"] = Json::string(self.diagnosis_mode)
  obj["search_strategy"] = Json::string(self.search_strategy)
  obj["workspace_warnings"] = str_array_to_json(self.workspace_warnings)
  obj["scope_note"] = Json::string(self.scope_note)
  obj["module_name"] = Json::string(self.module_name)
  obj["module_version"] = Json::string(self.module_version)
  obj["zip_path"] = Json::string(self.zip_path)
  obj["tree_path"] = Json::string(self.tree_path)
  obj["consumer_path"] = Json::string(self.consumer_path)
  if self.consumer_tree is Some(evidence) {
    obj["consumer_tree_sha256"] = Json::string(evidence.sha256)
    obj["consumer_tree_files"] = evidence.files_json()
    obj["consumer_tree_directories"] = str_array_to_json(evidence.directories)
    if evidence.binds_executables {
      obj["consumer_tree_executables"] = str_array_to_json(
        evidence.executable_files,
      )
    }
  }
  obj["original_zip_sha256"] = Json::string(self.original_zip_sha256)
  obj["budget"] = Json::number(self.budget.to_double())
  obj["repeat"] = Json::number(self.repeat.to_double())
  obj["missing_candidates"] = str_array_to_json(self.missing_candidates)
  obj["content_drifted_paths"] = str_array_to_json(self.content_drifted_paths)
  obj["excluded_noise_paths"] = str_array_to_json(self.excluded_noise_paths)
  obj["rejected_unsafe_paths"] = str_array_to_json(self.rejected_unsafe_paths)
  obj["packaging_clues"] = Json::array(
    self.packaging_clues.map(clue => clue.to_json_value()),
  )
  obj["remediation_hints"] = Json::array(
    self.remediation_hints.map(hint => hint.to_json_value()),
  )
  let targets_arr : Array[Json] = []
  for t in self.targets {
    targets_arr.push(
      target_report_to_json(t, adaptive=self.search_strategy == "adaptive"),
    )
  }
  obj["targets"] = Json::array(targets_arr)
  if replay_argv is Some(argv) {
    obj["replay_argv"] = str_array_to_json(argv)
  }
  if packed {
    let (code, status) = self.pack_gate_result()
    obj["pack_status"] = Json::string(status)
    obj["pack_exit_code"] = Json::number(code.to_double())
  }
  if self.schema_version == "1.2" && requires_replay_context(self.tool_version) {
    obj["replay_context_sha256"] = Json::string(
      replay_context_digest(self, obj),
    )
  }
  Json::object(obj)
}

///|
pub fn DiagnosisReport::to_json_string(self : DiagnosisReport) -> String {
  self.to_json_value().stringify(indent=2)
}

///|
fn TargetStatus::severity_rank(self : TargetStatus) -> Int32 {
  match self {
    InfraError => 100
    UnsafePathRejected => 90
    RollbackCheckFailed => 80
    FlakyOracle => 70
    FullBackfillFailed => 60
    BudgetExhausted => 50
    OriginalAlreadyPasses => 10
    Recovered => 0
  }
}

///|
pub fn DiagnosisReport::overall_exit_code(self : DiagnosisReport) -> Int32 {
  if self.targets.is_empty() {
    return 2
  }
  let mut worst = self.targets[0].status
  for i = 1; i < self.targets.length(); i = i + 1 {
    let status = self.targets[i].status
    if status.severity_rank() > worst.severity_rank() {
      worst = status
    }
  }
  worst.exit_code()
}

///|
pub fn DiagnosisReport::pack_gate_result(
  self : DiagnosisReport,
) -> (Int32, String) {
  if self.targets.is_empty() {
    return (2, "INFRA_ERROR")
  }
  let mut recovered = false
  let mut failure : TargetStatus? = None
  for t in self.targets {
    if !t.consumer_target_verified && t.status != UnsafePathRejected {
      return (2, "INFRA_ERROR")
    }
    match t.status {
      Recovered => recovered = true
      OriginalAlreadyPasses => ()
      InfraError => return (2, "INFRA_ERROR")
      status =>
        match failure {
          None => failure = Some(status)
          Some(prev) =>
            if status.severity_rank() > prev.severity_rank() {
              failure = Some(status)
            }
        }
    }
  }
  match failure {
    Some(status) => (status.exit_code(), status.as_str())
    None =>
      if recovered {
        (20, "PACK_DEFECT_DIAGNOSED")
      } else {
        (0, "PACK_VERIFIED")
      }
  }
}

///|
fn req_str(obj : Map[String, Json], key : String) -> Result[String, String] {
  match obj.get(key) {
    Some(String(s)) => Ok(s)
    _ => Err("missing or non-string field: " + key)
  }
}

///|
fn req_int(obj : Map[String, Json], key : String) -> Result[Int32, String] {
  match obj.get(key) {
    Some(Number(n, ..)) if n >= -2147483648.0 &&
      n <= 2147483647.0 &&
      n == n.to_int().to_double() => Ok(n.to_int())
    _ => Err("missing or invalid 32-bit integer: " + key)
  }
}

///|
fn req_bool(obj : Map[String, Json], key : String) -> Result[Bool, String] {
  match obj.get(key) {
    Some(True) => Ok(true)
    Some(False) => Ok(false)
    _ => Err("missing or non-boolean field: " + key)
  }
}

///|
fn req_str_array(
  obj : Map[String, Json],
  key : String,
) -> Result[Array[String], String] {
  match obj.get(key) {
    Some(Array(arr)) => {
      let out : Array[String] = []
      for item in arr {
        match item {
          String(s) => out.push(s)
          _ => return Err("non-string item in array field: " + key)
        }
      }
      Ok(out)
    }
    _ => Err("missing or non-array field: " + key)
  }
}

///|
fn parse_clue_line(obj : Map[String, Json]) -> Result[Int32?, String] {
  match obj.get("line") {
    None | Some(Null) => Ok(None)
    Some(Number(n, ..)) if n >= 1.0 &&
      n <= 2147483647.0 &&
      n == n.to_int().to_double() => Ok(Some(n.to_int()))
    _ => Err("expected a positive integer or null for clue line")
  }
}

///|
fn parse_remediation_hints(
  value : Json?,
) -> Result[Array[RemediationHint], String] {
  let hints : Array[RemediationHint] = []
  guard value is Some(value) else { return Ok(hints) }
  guard value is Array(items) else {
    return Err("non-array field: remediation_hints")
  }
  for item in items {
    guard item is Object(obj) else {
      return Err("remediation_hints entry must be object")
    }
    guard req_str(obj, "path") is Ok(path) else {
      return Err("invalid remediation hint path")
    }
    guard req_str(obj, "action") is Ok(action) else {
      return Err("invalid remediation hint action")
    }
    guard req_str(obj, "source_file") is Ok(source_file) else {
      return Err("invalid remediation hint source_file")
    }
    guard req_str(obj, "suggestion") is Ok(suggestion) else {
      return Err("invalid remediation hint suggestion")
    }
    let line = match parse_clue_line(obj) {
      Ok(line) => line
      Err(e) => return Err(e)
    }
    hints.push({ path, action, source_file, line, suggestion, })
  }
  Ok(hints)
}

///|
pub fn parse_report_json(text : String) -> Result[DiagnosisReport, String] {
  parse_report(text, for_replay=false)
}

///|
// Generic readers can reconstruct omitted summaries. Replay requires the
// evidence the adaptive writer always includes, even for a skipped target.
pub fn parse_replay_report_json(
  text : String,
  check_command? : (TargetReport, String) -> String?,
) -> Result[DiagnosisReport, String] {
  parse_report(text, for_replay=true, check_command?)
}

///|
fn parse_report(
  text : String,
  for_replay~ : Bool,
  check_command? : (TargetReport, String) -> String?,
) -> Result[DiagnosisReport, String] {
  let parsed = @json.parse(text) catch {
    e => return Err("invalid report JSON: " + e.to_string())
  }
  let obj = match parsed {
    Object(o) => o
    _ => return Err("report root must be a JSON object")
  }
  let schema_version = match req_str(obj, "schema_version") {
    Ok(v) =>
      if v == "1.0" || v == "1.1" || v == "1.2" {
        v
      } else {
        return Err(
          "unsupported schema_version: " + v + " (expected 1.0, 1.1, or 1.2)",
        )
      }
    Err(e) => return Err(e)
  }
  let tool_version = match req_str(obj, "tool_version") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let diagnosis_mode = match obj.get("diagnosis_mode") {
    Some(String(s)) if s == "missing-only" || s == "missing-or-drifted" => s
    None if !for_replay || schema_version != "1.2" => "missing-only"
    _ => return Err("invalid diagnosis_mode")
  }
  let search_strategy = match obj.get("search_strategy") {
    Some(String(s)) if s == "ddmin" || s == "guided" || s == "adaptive" => s
    None if !for_replay || schema_version != "1.2" => "ddmin"
    _ => return Err("invalid search_strategy")
  }
  let workspace_warnings = if obj.contains("workspace_warnings") {
    match req_str_array(obj, "workspace_warnings") {
      Ok(items) => items
      Err(e) => return Err(e)
    }
  } else {
    []
  }
  let scope_note = match req_str(obj, "scope_note") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let module_name = match req_str(obj, "module_name") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let module_version = match req_str(obj, "module_version") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let zip_path = match req_str(obj, "zip_path") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let tree_path = match req_str(obj, "tree_path") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let consumer_path = match req_str(obj, "consumer_path") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if for_replay &&
    schema_version == "1.2" &&
    (tree_path.is_empty() || zip_path.is_empty() || consumer_path.is_empty()) {
    return Err("empty recorded input path")
  }
  let consumer_tree = if obj.contains("consumer_tree_sha256") ||
    obj.contains("consumer_tree_files") ||
    obj.contains("consumer_tree_directories") ||
    obj.contains("consumer_tree_executables") {
    match parse_consumer_tree_evidence(obj) {
      Ok(evidence) => Some(evidence)
      Err(e) => return Err(e)
    }
  } else {
    None
  }
  let original_zip_sha256 = match req_str(obj, "original_zip_sha256") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let budget = match req_int(obj, "budget") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let repeat = match req_int(obj, "repeat") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if repeat < 1 || budget < 1 {
    return Err("repeat and budget must be positive integers")
  }
  let missing_candidates = match req_str_array(obj, "missing_candidates") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let content_drifted_paths = match
    req_str_array(obj, "content_drifted_paths") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let excluded_noise_paths = match req_str_array(obj, "excluded_noise_paths") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let rejected_unsafe_paths = match
    req_str_array(obj, "rejected_unsafe_paths") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let packaging_clues : Array[PackagingClue] = []
  match obj.get("packaging_clues") {
    None => ()
    Some(Array(arr)) =>
      for item in arr {
        let cobj = match item {
          Object(o) => o
          _ => return Err("packaging_clues entry must be object")
        }
        let path = match req_str(cobj, "path") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        let clue_kind = match req_str(cobj, "clue_kind") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        let source_file = match req_str(cobj, "source_file") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        let rule = match req_str(cobj, "rule") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        let note = match req_str(cobj, "note") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        let line = match parse_clue_line(cobj) {
          Ok(line) => line
          Err(e) => return Err(e)
        }
        packaging_clues.push({ path, clue_kind, source_file, line, rule, note, })
      }
    _ => return Err("non-array field: packaging_clues")
  }
  let remediation_hints = match
    parse_remediation_hints(obj.get("remediation_hints")) {
    Ok(hints) => hints
    Err(e) => return Err(e)
  }
  let targets_json = match obj.get("targets") {
    Some(Array(arr)) => arr
    _ => return Err("missing or non-array field: targets")
  }
  let targets : Array[TargetReport] = []
  for item in targets_json {
    let tobj = match item {
      Object(o) => o
      _ => return Err("target entry must be object")
    }
    let target = match req_str(tobj, "target") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if targets.any(t => t.target == target) {
      return Err("duplicate report target: " + target)
    }
    let consumer_cmd = match req_str(tobj, "consumer_cmd") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let consumer_target_verified = match tobj.get("target_verification") {
      Some(String("verified")) => true
      None | Some(String("unverified")) => false
      _ =>
        return Err(
          "invalid target_verification: expected verified or unverified",
        )
    }
    let status_str = match req_str(tobj, "status") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let status = match TargetStatus::from_str(status_str) {
      Some(s) => s
      None => return Err("unknown target status: " + status_str)
    }
    if schema_version == "1.2" &&
      req_int(tobj, "exit_code") != Ok(status.exit_code()) {
      return Err("target exit_code contradicts status: " + target)
    }
    let detail = match req_str(tobj, "detail") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let recovered_files = match req_str_array(tobj, "recovered_files") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let replaced_drifted_files = match tobj.get("replaced_drifted_files") {
      None => []
      Some(_) =>
        match req_str_array(tobj, "replaced_drifted_files") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
    }
    let unconverged_passing_subset = match
      req_str_array(tobj, "unconverged_passing_subset") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let recovered_zip_sha256 = match req_str(tobj, "recovered_zip_sha256") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let original_exit_code = match req_int(tobj, "original_exit_code") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let original_error_signature = match
      req_str(tobj, "original_error_signature") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let rollback_verified = match req_bool(tobj, "rollback_verified") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let trials_used = match req_int(tobj, "trials_used") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let cold_installs = match req_int(tobj, "cold_installs") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if trials_used < 0 || cold_installs < 0 {
      return Err("negative trial count")
    }
    let repro_commands = match req_str_array(tobj, "repro_commands") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    // Older reports may omit the log. Rebuild removal checks from the
    // recorded trials instead of trusting a separately supplied summary.
    let trial_log : Array[TrialRecord] = match tobj.get("trial_log") {
      None => []
      Some(raw) =>
        @json.from_json(raw) catch {
          e =>
            return Err("invalid trial_log for " + target + ": " + e.to_string())
        }
    }
    if status == Recovered {
      if !rollback_verified {
        return Err("RECOVERED requires rollback_verified: " + target)
      }
      let seen : Map[String, Bool] = Map([])
      for path in recovered_files + replaced_drifted_files {
        if seen.contains(path) {
          return Err("duplicate recovery path: " + path)
        }
        seen[path] = true
      }
    }
    let record : TargetReport = {
      target,
      consumer_cmd,
      consumer_target_verified,
      status,
      detail,
      recovered_files,
      replaced_drifted_files,
      unconverged_passing_subset,
      recovered_zip_sha256,
      original_exit_code,
      original_error_signature,
      rollback_verified,
      trials_used,
      cold_installs,
      repro_commands,
      trial_log,
    }
    if tobj.get("removal_checks") is Some(checks) {
      let expected = Json::array(
        record.removal_checks().map(check => check.to_json_value()),
      )
      if checks != expected || search_strategy != "adaptive" {
        return Err(
          "removal_checks contradicts trial_log or search_strategy: " + target,
        )
      }
    } else if for_replay &&
      schema_version == "1.2" &&
      search_strategy == "adaptive" {
      return Err("missing removal_checks for adaptive target: " + target)
    }
    targets.push(record)
  }
  let report : DiagnosisReport = {
    schema_version,
    tool_version,
    diagnosis_mode,
    search_strategy,
    workspace_warnings,
    scope_note,
    module_name,
    module_version,
    zip_path,
    tree_path,
    consumer_path,
    consumer_tree,
    original_zip_sha256,
    budget,
    repeat,
    missing_candidates,
    content_drifted_paths,
    excluded_noise_paths,
    rejected_unsafe_paths,
    packaging_clues,
    remediation_hints,
    targets,
  }
  if schema_version == "1.2" &&
    (obj.contains("pack_status") || obj.contains("pack_exit_code")) {
    let (code, status) = report.pack_gate_result()
    if req_int(obj, "pack_exit_code") != Ok(code) ||
      req_str(obj, "pack_status") != Ok(status) {
      return Err("pack_status or pack_exit_code contradicts target results")
    }
  }
  // Give a specific command refusal before a generic context mismatch.
  if check_command is Some(check) {
    for t in targets {
      if t.status == Recovered && check(t, schema_version) is Some(reason) {
        return Err(reason)
      }
    }
  }
  if for_replay && schema_version == "1.2" {
    if obj.contains("replay_argv") {
      guard req_str_array(obj, "replay_argv")
        is Ok(["moonpacktrace", "replay", "--report", path]) &&
        !path.is_empty() else {
        return Err("invalid replay_argv")
      }
      for t in targets {
        if t.status == Recovered && t.repro_commands.is_empty() {
          return Err("missing repro_commands for " + t.target)
        }
      }
    }
    if requires_replay_context(report.tool_version) ||
      obj.contains("replay_context_sha256") {
      if req_str(obj, "replay_context_sha256") !=
        Ok(replay_context_digest(report, obj)) {
        return Err(
          "replay_context_sha256: SHA-256 mismatch for original ZIP or run settings, targets, commands and trial_log probe phases",
        )
      }
    }
  }
  Ok(report)
}

///|
pub fn packaging_rule_location(file : String, line : Int32?) -> String {
  match line {
    Some(number) => file + ":" + number.to_string()
    None => file
  }
}

///|
pub fn DiagnosisReport::render_markdown(self : DiagnosisReport) -> String {
  let sb = StringBuilder()
  sb.write_string("# MoonPackTrace Diagnosis Report\n\n")
  sb.write_string(
    "- **Module**: `" + self.module_name + "@" + self.module_version + "`\n",
  )
  sb.write_string("- **Diagnosis Mode**: `" + self.diagnosis_mode + "`\n")
  sb.write_string("- **Search strategy**: `" + self.search_strategy + "`\n")
  if self.consumer_tree is Some(evidence) {
    sb.write_string("- **Consumer tree SHA-256**: `" + evidence.sha256 + "`\n")
  }
  for warning in self.workspace_warnings {
    sb.write_string("- **Workspace warning**: " + warning + "\n")
  }
  sb.write_string(
    "- **Original ZIP SHA-256**: `" + self.original_zip_sha256 + "`\n",
  )
  sb.write_string(
    "- **Missing Candidates**: " +
    self.missing_candidates.length().to_string() +
    "\n",
  )
  let drift_label = if self.diagnosis_mode == "missing-or-drifted" {
    "Content Drifted (eligible for replacement)"
  } else {
    "Content Drifted (not replaced)"
  }
  sb.write_string(
    "- **" +
    drift_label +
    "**: " +
    self.content_drifted_paths.length().to_string() +
    "\n",
  )
  sb.write_string(
    "- **Excluded Noise Paths**: " +
    self.excluded_noise_paths.length().to_string() +
    "\n",
  )
  sb.write_string(
    "- **Rejected Unsafe Paths**: " +
    self.rejected_unsafe_paths.length().to_string() +
    "\n",
  )
  sb.write_string("- **Scope**: " + self.scope_note + "\n\n")
  if !self.content_drifted_paths.is_empty() {
    if self.diagnosis_mode == "missing-or-drifted" {
      sb.write_string(
        "## Content-Drifted Paths (See Per-Target Replacements)\n",
      )
    } else {
      sb.write_string(
        "## Content-Drifted Paths (Negative Control, Not Replaced)\n",
      )
    }
    for p in self.content_drifted_paths {
      sb.write_string("- `" + p + "`\n")
    }
    sb.write_string("\n")
  }
  if !self.rejected_unsafe_paths.is_empty() {
    sb.write_string("## Rejected Unsafe Paths\n")
    for p in self.rejected_unsafe_paths {
      sb.write_string("- `" + p + "`\n")
    }
    sb.write_string("\n")
  }
  sb.write_string("## Per-Target Results\n\n")
  for t in self.targets {
    sb.write_string(
      "### Target `" + t.target + "` — `" + t.status.as_str() + "`\n",
    )
    sb.write_string("- **Command**: `" + t.consumer_cmd + "`\n")
    let verification = if t.consumer_target_verified {
      "verified"
    } else {
      "unverified"
    }
    sb.write_string("- **Consumer target**: " + verification + "\n")
    sb.write_string("- **Detail**: " + t.detail + "\n")
    sb.write_string(
      "- **Trials Used / Cold Installs**: " +
      t.trials_used.to_string() +
      " / " +
      t.cold_installs.to_string() +
      "\n",
    )
    sb.write_string(
      "- **Rollback Verified**: `" + t.rollback_verified.to_string() + "`\n",
    )
    if !t.recovered_zip_sha256.is_empty() {
      sb.write_string(
        "- **Recovered ZIP SHA-256**: `" + t.recovered_zip_sha256 + "`\n",
      )
    }
    if !t.recovered_files.is_empty() {
      sb.write_string("- **Recovered Missing Files**:\n")
      for f in t.recovered_files {
        sb.write_string("  - `" + f + "`\n")
      }
    }
    if !t.replaced_drifted_files.is_empty() {
      sb.write_string("- **Replaced Drifted Files**:\n")
      for f in t.replaced_drifted_files {
        sb.write_string("  - `" + f + "`\n")
      }
    }
    if self.search_strategy == "adaptive" {
      let checks = t.removal_checks()
      if !checks.is_empty() {
        sb.write_string(
          "- **Single-change removal checks** (other recovered changes retained):\n",
        )
        for check in checks {
          let action = if check.drifted {
            "Restoring original bytes for"
          } else {
            "Omitting"
          }
          sb.write_string(
            "  - " +
            action +
            " `" +
            check.path +
            "` failed with exit " +
            check.exit_code.to_string() +
            " (`trial_log[" +
            check.trial_index.to_string() +
            "]`).\n",
          )
        }
      }
    }
    if !t.unconverged_passing_subset.is_empty() {
      sb.write_string("- **Unconverged Passing Subset (Budget Exhausted)**:\n")
      for f in t.unconverged_passing_subset {
        sb.write_string("  - `" + f + "`\n")
      }
    }
    if !t.repro_commands.is_empty() {
      sb.write_string("- **Repro Commands**:\n")
      for cmd in t.repro_commands {
        sb.write_string("  - `" + cmd + "`\n")
      }
    }
    sb.write_string("\n")
  }
  if !self.packaging_clues.is_empty() {
    sb.write_string("## Read-Only Packaging Clues (Heuristic Hints)\n\n")
    for c in self.packaging_clues {
      sb.write_string(
        "- `" +
        c.path +
        "` [" +
        c.clue_kind +
        " via `" +
        packaging_rule_location(c.source_file, c.line) +
        "` rule `" +
        c.rule +
        "`]: " +
        c.note +
        "\n",
      )
    }
    sb.write_string("\n")
  }
  if !self.remediation_hints.is_empty() {
    sb.write_string("## Suggested Packaging Checks\n\n")
    for hint in self.remediation_hints {
      let location = packaging_rule_location(hint.source_file, hint.line)
      sb.write_string(
        "- `" +
        hint.path +
        "` via `" +
        location +
        "`: " +
        hint.suggestion +
        "\n",
      )
    }
    sb.write_string("\n")
  }
  sb.to_string()
}
