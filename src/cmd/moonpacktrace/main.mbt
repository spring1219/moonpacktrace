///|
fn print_help() -> Unit {
  println(
    "MoonPackTrace " +
    @core.tool_version +
    " — MoonBit dependency-consumption missing-file diagnostic tool",
  )
  println("")
  println(
    "SECURITY NOTICE: `check-pack`, `diagnose` and `replay` execute consumer commands in isolated temp dirs.",
  )
  println(
    "check-pack also runs moon package and its build commands. Only use trusted sources, consumers and reports.",
  )
  println("")
  println("Usage:")
  println(
    "  moonpacktrace diagnose --zip <zip> --tree <dir> --consumer <dir> --target <wasm-gc|native|js|wasm> [--target ...]",
  )
  println(
    "                         [--mode <missing-only|missing-or-drifted>] [--strategy <ddmin|guided|adaptive>]",
  )
  println(
    "                         [--consumer-cmd <cmd>] [--budget <N>] [--repeat <K>]",
  )
  println(
    "                         [--upstream <url|offline>] [--upstream-cache <dir>]",
  )
  println(
    "                         [--work-dir <dir>] [--timeout-ms <ms>] [--keep-work]",
  )
  println("                         [--github-annotations] --out <dir>")
  println(
    "  moonpacktrace check-pack --tree <dir> --consumer <dir> --target <wasm-gc|native|js> [--target ...] --out <dir>",
  )
  println(
    "                         accepts the same optional flags as diagnose. Only --target may repeat. Comma lists must have no empty items.",
  )
  println(
    "                         For moon test, run the whole consumer module without filters, indices, package selectors or paths.",
  )
  println(
    "  moonpacktrace replay   --report <report.json> [--repeat <K>] [--trust-report-cmd]",
  )
  println(
    "                         [--zip <zip>] [--tree <dir>] [--consumer <dir>] [--allow-consumer-change]",
  )
  println(
    "                         [--upstream <url|offline>] [--upstream-cache <dir>] [--work-dir <dir>]",
  )
  println("                         [--timeout-ms <ms>]")
  println("  moonpacktrace diff     --zip <zip> --tree <dir> [--json]")
  println("  moonpacktrace --version | --help")
  println("")
  println("Exit codes:")
  println(
    "  0  PACK_VERIFIED (check-pack) / RECOVERED (diagnose) / replay of recovered targets or diff OK",
  )
  println(
    "  10 ORIGINAL_ALREADY_PASSES (diagnose: at least one target passed as-is, others may be RECOVERED)",
  )
  println(
    "     Inspect report.json targets. For release decisions use check-pack: only 0 passes, mixed recovery blocks with 20.",
  )
  println("  11 FULL_BACKFILL_FAILED")
  println("  12 BUDGET_EXHAUSTED")
  println("  13 FLAKY_ORACLE")
  println("  14 ROLLBACK_CHECK_FAILED")
  println("  15 UNSAFE_PATH_REJECTED")
  println(
    "  20 PACK_DEFECT_DIAGNOSED (check-pack: recovery verified, original ZIP blocked)",
  )
  println("  2  CLI/config/digest/infrastructure/unconsumed-target error")
}

///|
fn parse_positive_int(s : String, flag : String) -> Result[Int32, String] {
  let chars = s.to_array()
  if chars.is_empty() {
    return Err("empty integer for " + flag)
  }
  let max_value = 2147483647
  let mut v = 0
  for c in chars {
    if c < '0' || c > '9' {
      return Err("invalid non-negative integer for " + flag + ": " + s)
    }
    let digit = c.to_int() - '0'.to_int()
    if v > (max_value - digit) / 10 {
      return Err(
        "integer out of range for \{flag}: \{s} (maximum \{max_value})",
      )
    }
    v = v * 10 + digit
  }
  if v <= 0 {
    return Err(flag + " must be > 0")
  }
  Ok(v)
}

///|
fn validate_target(t : String) -> Result[String, String] {
  if t == "wasm-gc" || t == "native" || t == "wasm" || t == "js" {
    Ok(t)
  } else {
    Err(
      "unsupported --target value: " +
      t +
      " (expected wasm-gc, native, js, or wasm)",
    )
  }
}

///|
fn duplicate_option(seen : Map[String, Bool], flag : String) -> Bool {
  if flag != "--target" && seen.contains(flag) {
    println("Error: duplicate option " + flag)
    return true
  }
  seen[flag] = true
  false
}

///|
async fn cmd_diff(args : Array[String]) -> Int32 {
  let mut zip_path = ""
  let mut tree_path = ""
  let mut as_json = false
  let seen : Map[String, Bool] = Map([])
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a == "--zip" && i + 1 < args.length() {
      zip_path = args[i + 1]
      i = i + 2
    } else if a == "--tree" && i + 1 < args.length() {
      tree_path = args[i + 1]
      i = i + 2
    } else if a == "--json" {
      as_json = true
      i = i + 1
    } else {
      println("Error: unknown or incomplete argument: " + a)
      return 2
    }
    if duplicate_option(seen, a) {
      return 2
    }
  }
  if zip_path.is_empty() || tree_path.is_empty() {
    println("Error: `diff` requires --zip <zip> and --tree <dir>")
    return 2
  }
  let zip_bytes = (@fs.read_file(zip_path) catch {
    e => {
      println("Error: cannot read zip: " + e.to_string())
      return 2
    }
  }).binary()
  let snap = match @core.inspect_zip_bytes(zip_bytes) {
    Ok(s) => s
    Err(e) => {
      println("Error: " + e)
      return 2
    }
  }
  let tree = match @runner.scan_source_tree(tree_path) {
    Ok(t) => t
    Err(e) => {
      println("Error: " + e)
      return 2
    }
  }
  let diff = @core.compute_tree_diff(
    snap,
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
  let clues = @core.collect_packaging_clues(tree.files, clue_targets)
  if as_json {
    let to_arr = fn(xs : Array[String]) -> Json {
      let out : Array[Json] = []
      for x in xs {
        out.push(Json::string(x))
      }
      Json::array(out)
    }
    let hints = @core.collect_remediation_hints(clues)
    let obj : Map[String, Json] = Map([
      ("zip_sha256", Json::string(snap.sha256)),
      ("missing_candidates", to_arr(diff.missing_candidates)),
      ("content_drifted_paths", to_arr(diff.content_drifted_paths)),
      ("identical_paths", to_arr(diff.identical_paths)),
      ("excluded_noise_paths", to_arr(diff.excluded_noise_paths)),
      ("rejected_unsafe_paths", to_arr(diff.rejected_unsafe_paths)),
      ("zip_only_paths", to_arr(diff.zip_only_paths)),
      ("packaging_clues", Json::array(clues.map(clue => clue.to_json_value()))),
      (
        "remediation_hints",
        Json::array(hints.map(hint => hint.to_json_value())),
      ),
    ])
    println(Json::object(obj).stringify(indent=2))
  } else {
    println("ZIP SHA-256: " + snap.sha256)
    println(
      "Missing candidates (" +
      diff.missing_candidates.length().to_string() +
      "):",
    )
    for p in diff.missing_candidates {
      println("  + " + p)
    }
    println(
      "Content drifted (" +
      diff.content_drifted_paths.length().to_string() +
      "):",
    )
    for p in diff.content_drifted_paths {
      println("  ~ " + p)
    }
    println(
      "Excluded noise (" + diff.excluded_noise_paths.length().to_string() + "):",
    )
    for p in diff.excluded_noise_paths {
      println("  - " + p)
    }
    println(
      "Rejected unsafe (" +
      diff.rejected_unsafe_paths.length().to_string() +
      "):",
    )
    for p in diff.rejected_unsafe_paths {
      println("  ! " + p)
    }
    println("Packaging clues (" + clues.length().to_string() + "):")
    for c in clues {
      let location = @core.packaging_rule_location(c.source_file, c.line)
      println(
        "  ? " +
        c.path +
        " [" +
        c.clue_kind +
        " via " +
        location +
        ": " +
        c.rule +
        "]",
      )
    }
  }
  if !diff.rejected_unsafe_paths.is_empty() {
    15
  } else {
    0
  }
}

///|
async fn cmd_diagnose(args : Array[String], pack_gate~ : Bool = false) -> Int32 {
  let mut zip_path = ""
  let mut tree_path = ""
  let mut consumer_path = ""
  let targets : Array[String] = []
  let mut consumer_cmd = "moon test --target {target}"
  let mut budget = 40
  let mut repeat = 2
  let mut upstream_url = "https://download.mooncakes.io"
  let mut upstream_cache : String? = @runner.detect_default_registry_cache()
  let mut work_dir : String? = None
  let mut out_dir = ""
  let mut timeout_ms = 120000
  let mut keep_work = false
  let mut allow_drift_replace = false
  let mut strategy : @runner.SearchStrategy = Ddmin
  let mut github_annotations = false
  let seen : Map[String, Bool] = Map([])
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a == "--zip" && !pack_gate && i + 1 < args.length() {
      zip_path = args[i + 1]
      i = i + 2
    } else if a == "--tree" && i + 1 < args.length() {
      tree_path = args[i + 1]
      i = i + 2
    } else if a == "--consumer" && i + 1 < args.length() {
      consumer_path = args[i + 1]
      i = i + 2
    } else if a == "--target" && i + 1 < args.length() {
      for part in args[i + 1].split(",") {
        let t = part.trim().to_owned()
        if t.is_empty() {
          println("Error: empty --target value or list item")
          return 2
        }
        if pack_gate && t == "wasm" {
          println("Error: check-pack --target supports wasm-gc, native, or js")
          return 2
        }
        match validate_target(t) {
          Ok(vt) => targets.push(vt)
          Err(e) => {
            println("Error: " + e)
            return 2
          }
        }
      }
      i = i + 2
    } else if a == "--consumer-cmd" && i + 1 < args.length() {
      consumer_cmd = args[i + 1]
      i = i + 2
    } else if a == "--budget" && i + 1 < args.length() {
      match parse_positive_int(args[i + 1], "--budget") {
        Ok(v) => budget = v
        Err(e) => {
          println("Error: " + e)
          return 2
        }
      }
      i = i + 2
    } else if a == "--repeat" && i + 1 < args.length() {
      match parse_positive_int(args[i + 1], "--repeat") {
        Ok(v) => repeat = v
        Err(e) => {
          println("Error: " + e)
          return 2
        }
      }
      i = i + 2
    } else if a == "--upstream" && i + 1 < args.length() {
      upstream_url = args[i + 1]
      i = i + 2
    } else if a == "--upstream-cache" && i + 1 < args.length() {
      upstream_cache = Some(args[i + 1])
      i = i + 2
    } else if a == "--work-dir" && i + 1 < args.length() {
      work_dir = Some(args[i + 1])
      i = i + 2
    } else if a == "--out" && i + 1 < args.length() {
      out_dir = args[i + 1]
      i = i + 2
    } else if a == "--timeout-ms" && i + 1 < args.length() {
      match parse_positive_int(args[i + 1], "--timeout-ms") {
        Ok(v) => timeout_ms = v
        Err(e) => {
          println("Error: " + e)
          return 2
        }
      }
      i = i + 2
    } else if a == "--strategy" && i + 1 < args.length() {
      match args[i + 1] {
        "ddmin" => strategy = Ddmin
        "guided" => strategy = Guided
        "adaptive" => strategy = Adaptive
        _ => {
          println("Error: --strategy must be ddmin, guided or adaptive")
          return 2
        }
      }
      i = i + 2
    } else if a == "--mode" && i + 1 < args.length() {
      let m = args[i + 1]
      if m == "missing-only" {
        allow_drift_replace = false
      } else if m == "missing-or-drifted" {
        allow_drift_replace = true
      } else {
        println(
          "Error: unsupported --mode value: " +
          m +
          " (expected missing-only or missing-or-drifted)",
        )
        return 2
      }
      i = i + 2
    } else if a == "--github-annotations" {
      github_annotations = true
      i = i + 1
    } else if a == "--keep-work" {
      keep_work = true
      i = i + 1
    } else {
      println("Error: unknown or incomplete argument: " + a)
      return 2
    }
    if duplicate_option(seen, a) {
      return 2
    }
  }
  if (!pack_gate && zip_path.is_empty()) ||
    tree_path.is_empty() ||
    consumer_path.is_empty() ||
    out_dir.is_empty() ||
    targets.is_empty() {
    if pack_gate {
      println(
        "Error: `check-pack` requires --tree, --consumer, --target (at least one), and --out",
      )
    } else {
      println(
        "Error: `diagnose` requires --zip, --tree, --consumer, --target (at least one), and --out",
      )
    }
    return 2
  }
  let cfg : @runner.RunConfig = {
    zip_path,
    tree_path,
    consumer_path,
    targets,
    consumer_cmd_template: consumer_cmd,
    budget,
    repeat,
    upstream_url,
    upstream_cache_dir: upstream_cache,
    work_dir,
    out_dir,
    timeout_ms,
    strict_unsafe_paths: true,
    keep_work,
    allow_drift_replace,
  }
  let result = if pack_gate {
    @runner.run_check_pack(cfg, strategy~)
  } else {
    @runner.run_diagnose_with_code(cfg, strategy~)
  }
  match result {
    Err((code, e)) => {
      if github_annotations {
        print_github_annotation("error", e)
      } else {
        println("Error: " + e)
      }
      code
    }
    Ok(report) => {
      println("Module: " + report.module_name + "@" + report.module_version)
      println("Mode: " + report.diagnosis_mode)
      println("Search strategy: " + report.search_strategy)
      for warning in report.workspace_warnings {
        println("Warning: " + warning)
      }
      println("Original ZIP SHA-256: " + report.original_zip_sha256)
      for t in report.targets {
        println(
          "Target " +
          t.target +
          ": " +
          t.status.as_str() +
          " (trials=" +
          t.trials_used.to_string() +
          ", cold_installs=" +
          t.cold_installs.to_string() +
          ", rollback=" +
          t.rollback_verified.to_string() +
          ")",
        )
        let verification = if t.consumer_target_verified {
          "verified"
        } else {
          "unverified"
        }
        println("  Consumer target: " + verification)
        if !t.recovered_files.is_empty() || !t.replaced_drifted_files.is_empty() {
          if !t.recovered_files.is_empty() {
            println("  Recovered missing files:")
            for f in t.recovered_files {
              println("    - " + f)
            }
          }
          if !t.replaced_drifted_files.is_empty() {
            println("  Replaced drifted files:")
            for f in t.replaced_drifted_files {
              println("    ~ " + f)
            }
          }
          println("  Recovered ZIP SHA-256: " + t.recovered_zip_sha256)
        } else {
          println("  Detail: " + t.detail)
        }
      }
      println("Report written to: " + @runner.join_path(out_dir, "report.json"))
      if github_annotations {
        let tree_prefix = github_tree_prefix(tree_path)
        print_report_annotations(report, pack_gate, tree_prefix)
      }
      if pack_gate {
        let (code, status) = report.pack_gate_result()
        println("Pack gate: " + status)
        code
      } else {
        report.overall_exit_code()
      }
    }
  }
}

///|
async fn cmd_replay(args : Array[String]) -> Int32 {
  let mut report_path = ""
  let mut zip_override : String? = None
  let mut tree_override : String? = None
  let mut consumer_override : String? = None
  let mut repeat_override : Int32? = None
  let mut upstream_url = "https://download.mooncakes.io"
  let mut upstream_cache : String? = @runner.detect_default_registry_cache()
  let mut work_dir : String? = None
  let mut timeout_ms = 120000
  let mut trust_report_cmd = false
  let mut allow_consumer_change = false
  let seen : Map[String, Bool] = Map([])
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a == "--report" && i + 1 < args.length() {
      report_path = args[i + 1]
      i = i + 2
    } else if a == "--zip" && i + 1 < args.length() {
      zip_override = Some(args[i + 1])
      i = i + 2
    } else if a == "--tree" && i + 1 < args.length() {
      tree_override = Some(args[i + 1])
      i = i + 2
    } else if a == "--consumer" && i + 1 < args.length() {
      consumer_override = Some(args[i + 1])
      i = i + 2
    } else if a == "--repeat" && i + 1 < args.length() {
      match parse_positive_int(args[i + 1], "--repeat") {
        Ok(v) => repeat_override = Some(v)
        Err(e) => {
          println("Error: " + e)
          return 2
        }
      }
      i = i + 2
    } else if a == "--upstream" && i + 1 < args.length() {
      upstream_url = args[i + 1]
      i = i + 2
    } else if a == "--upstream-cache" && i + 1 < args.length() {
      upstream_cache = Some(args[i + 1])
      i = i + 2
    } else if a == "--work-dir" && i + 1 < args.length() {
      work_dir = Some(args[i + 1])
      i = i + 2
    } else if a == "--timeout-ms" && i + 1 < args.length() {
      match parse_positive_int(args[i + 1], "--timeout-ms") {
        Ok(v) => timeout_ms = v
        Err(e) => {
          println("Error: " + e)
          return 2
        }
      }
      i = i + 2
    } else if a == "--allow-consumer-change" {
      allow_consumer_change = true
      i = i + 1
    } else if a == "--trust-report-cmd" {
      trust_report_cmd = true
      i = i + 1
    } else {
      println("Error: unknown or incomplete argument: " + a)
      return 2
    }
    if duplicate_option(seen, a) {
      return 2
    }
  }
  if report_path.is_empty() {
    println("Error: `replay` requires --report <report.json>")
    return 2
  }
  let (code, msg) = @runner.run_replay(
    report_path,
    repeat_override,
    upstream_url,
    upstream_cache,
    work_dir,
    timeout_ms,
    trust_report_cmd~,
    zip_override?,
    tree_override?,
    consumer_override?,
    allow_consumer_change~,
  )
  println(msg)
  code
}

///|
async fn main {
  let raw_args = @env.args()
  let args : Array[String] = []
  for i = 1; i < raw_args.length(); i = i + 1 {
    args.push(raw_args[i])
  }
  if args.is_empty() ||
    args[0] == "--help" ||
    args[0] == "-h" ||
    args[0] == "help" {
    print_help()
    return
  }
  if args[0] == "--version" || args[0] == "-V" {
    println("moonpacktrace " + @core.tool_version)
    return
  }
  let sub = args[0]
  let rest : Array[String] = []
  for i = 1; i < args.length(); i = i + 1 {
    rest.push(args[i])
  }
  let code = if sub == "diagnose" {
    cmd_diagnose(rest)
  } else if sub == "check-pack" {
    cmd_diagnose(rest, pack_gate=true)
  } else if sub == "replay" {
    cmd_replay(rest)
  } else if sub == "diff" {
    cmd_diff(rest)
  } else {
    println(
      "Error: unknown subcommand '" +
      sub +
      "' (expected diagnose, check-pack, replay, or diff)",
    )
    2
  }
  if code != 0 {
    @env.exit(code)
  }
}
