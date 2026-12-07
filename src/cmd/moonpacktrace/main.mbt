///|
let tool_version : String = "0.1.0"

///|
fn print_help() -> Unit {
  println("MoonPackTrace " + tool_version + " — MoonBit dependency-consumption missing-file diagnostic tool")
  println("")
  println("SECURITY NOTICE: `diagnose` and `replay` execute consumer commands in isolated temp dirs.")
  println("Only run trusted consumer code and trusted reports.")
  println("")
  println("Usage:")
  println("  moonpacktrace diagnose --zip <zip> --tree <dir> --consumer <dir> --target <wasm-gc|native> [--target ...]")
  println("                         [--consumer-cmd <cmd>] [--budget <N>] [--repeat <K>]")
  println("                         [--upstream <url|offline>] [--upstream-cache <dir>]")
  println("                         [--work-dir <dir>] [--timeout-ms <ms>] [--keep-work] --out <dir>")
  println("  moonpacktrace replay   --report <report.json> [--repeat <K>] [--trust-report-cmd]")
  println("                         [--upstream <url|offline>] [--upstream-cache <dir>] [--work-dir <dir>]")
  println("  moonpacktrace diff     --zip <zip> --tree <dir> [--json]")
  println("  moonpacktrace --version | --help")
  println("")
  println("Exit codes:")
  println("  0  RECOVERED (all targets verified via repeat + rollback) / replay or diff OK")
  println("  10 ORIGINAL_ALREADY_PASSES")
  println("  11 FULL_BACKFILL_FAILED")
  println("  12 BUDGET_EXHAUSTED")
  println("  13 FLAKY_ORACLE")
  println("  14 ROLLBACK_CHECK_FAILED")
  println("  15 UNSAFE_PATH_REJECTED")
  println("  2  CLI/config/digest/infrastructure/unconsumed-target error")
}

///|
fn parse_positive_int(s : String, flag : String) -> Result[Int, String] {
  let chars = s.to_array()
  if chars.is_empty() {
    return Err("empty integer for " + flag)
  }
  let mut v = 0
  for c in chars {
    if c < '0' || c > '9' {
      return Err("invalid non-negative integer for " + flag + ": " + s)
    }
    v = v * 10 + (c.to_int() - '0'.to_int())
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
    Err("unsupported --target value: " + t + " (expected wasm-gc or native)")
  }
}

///|
async fn cmd_diff(args : Array[String]) -> Int {
  let mut zip_path = ""
  let mut tree_path = ""
  let mut as_json = false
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
  if as_json {
    let to_arr = fn(xs : Array[String]) -> Json {
      let out : Array[Json] = []
      for x in xs {
        out.push(Json::string(x))
      }
      Json::array(out)
    }
    let obj : Map[String, Json] = Map([
      ("zip_sha256", Json::string(snap.sha256)),
      ("missing_candidates", to_arr(diff.missing_candidates)),
      ("content_drifted_paths", to_arr(diff.content_drifted_paths)),
      ("identical_paths", to_arr(diff.identical_paths)),
      ("excluded_noise_paths", to_arr(diff.excluded_noise_paths)),
      ("rejected_unsafe_paths", to_arr(diff.rejected_unsafe_paths)),
      ("zip_only_paths", to_arr(diff.zip_only_paths)),
    ])
    println(Json::object(obj).stringify(indent=2))
  } else {
    println("ZIP SHA-256: " + snap.sha256)
    println("Missing candidates (" + diff.missing_candidates.length().to_string() + "):")
    for p in diff.missing_candidates {
      println("  + " + p)
    }
    println("Content drifted (not replaced in Phase 1) (" + diff.content_drifted_paths.length().to_string() + "):")
    for p in diff.content_drifted_paths {
      println("  ~ " + p)
    }
    println("Excluded noise (" + diff.excluded_noise_paths.length().to_string() + "):")
    for p in diff.excluded_noise_paths {
      println("  - " + p)
    }
    println("Rejected unsafe (" + diff.rejected_unsafe_paths.length().to_string() + "):")
    for p in diff.rejected_unsafe_paths {
      println("  ! " + p)
    }
  }
  if !diff.rejected_unsafe_paths.is_empty() {
    15
  } else {
    0
  }
}

///|
async fn cmd_diagnose(args : Array[String]) -> Int {
  let mut zip_path = ""
  let mut tree_path = ""
  let mut consumer_path = ""
  let targets : Array[String] = []
  let mut consumer_cmd = "moon test --target {target}"
  let mut budget = 40
  let mut repeat = 2
  let mut upstream_url = "https://mooncakes.io"
  let mut upstream_cache : String? = @runner.detect_default_registry_cache()
  let mut work_dir : String? = None
  let mut out_dir = ""
  let mut timeout_ms = 120000
  let mut keep_work = false
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a == "--zip" && i + 1 < args.length() {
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
        if !t.is_empty() {
          match validate_target(t) {
            Ok(vt) => targets.push(vt)
            Err(e) => {
              println("Error: " + e)
              return 2
            }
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
    } else if a == "--keep-work" {
      keep_work = true
      i = i + 1
    } else {
      println("Error: unknown or incomplete argument: " + a)
      return 2
    }
  }
  if zip_path.is_empty() ||
    tree_path.is_empty() ||
    consumer_path.is_empty() ||
    out_dir.is_empty() ||
    targets.is_empty() {
    println(
      "Error: `diagnose` requires --zip, --tree, --consumer, --target (at least one), and --out",
    )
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
  }
  match @runner.run_diagnose(cfg) {
    Err(e) => {
      println("Error: " + e)
      2
    }
    Ok(report) => {
      println("Module: " + report.module_name + "@" + report.module_version)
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
        if !t.recovered_files.is_empty() {
          println("  Recovered files:")
          for f in t.recovered_files {
            println("    - " + f)
          }
          println("  Recovered ZIP SHA-256: " + t.recovered_zip_sha256)
        } else {
          println("  Detail: " + t.detail)
        }
      }
      println("Report written to: " + @runner.join_path(out_dir, "report.json"))
      report.overall_exit_code()
    }
  }
}

///|
async fn cmd_replay(args : Array[String]) -> Int {
  let mut report_path = ""
  let mut repeat_override : Int? = None
  let mut upstream_url = "https://mooncakes.io"
  let mut upstream_cache : String? = @runner.detect_default_registry_cache()
  let mut work_dir : String? = None
  let mut timeout_ms = 120000
  let mut trust_report_cmd = false
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if a == "--report" && i + 1 < args.length() {
      report_path = args[i + 1]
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
    } else if a == "--trust-report-cmd" {
      trust_report_cmd = true
      i = i + 1
    } else {
      println("Error: unknown or incomplete argument: " + a)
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
  if args.is_empty() || args[0] == "--help" || args[0] == "-h" || args[0] == "help" {
    print_help()
    return
  }
  if args[0] == "--version" || args[0] == "-V" {
    println("moonpacktrace " + tool_version)
    return
  }
  let sub = args[0]
  let rest : Array[String] = []
  for i = 1; i < args.length(); i = i + 1 {
    rest.push(args[i])
  }
  let code = if sub == "diagnose" {
    cmd_diagnose(rest)
  } else if sub == "replay" {
    cmd_replay(rest)
  } else if sub == "diff" {
    cmd_diff(rest)
  } else {
    println("Error: unknown subcommand '" + sub + "' (expected diagnose, replay, or diff)")
    2
  }
  if code != 0 {
    @env.exit(code)
  }
}
