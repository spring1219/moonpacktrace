///|
pub fn is_standard_moon_cmd(cmd : String) -> Bool {
  if cmd.contains("\n") ||
    cmd.contains("\r") ||
    cmd.contains("\u{0000}") ||
    has_unquoted_shell_ops(cmd) ||
    cmd.contains("$") ||
    cmd.contains("`") {
    return false
  }
  match parse_command_argv(cmd) {
    ["moon" | "moon.exe", "run" | "test" | "check" | "build", ..] => true
    _ => false
  }
}

///|
fn moon_option_has_value(option : String) -> Bool {
  match option {
    "--warn-list"
    | "--alert-list"
    | "--jobs"
    | "-j"
    | "--render-no-loc"
    | "--diagnostic-limit"
    | "--wasm-policy"
    | "--target-dir"
    | "--patch-file"
    | "--package"
    | "-p"
    | "--package-path"
    | "--index"
    | "-i"
    | "--doc-index"
    | "--limit"
    | "-l"
    | "--filter"
    | "-f"
    | "-Z"
    | "--unstable-feature" => true
    _ => false
  }
}

///|
fn is_moon_run_option(token : String) -> Bool {
  let name = token.split("=").next().unwrap_or(token[:]).to_owned()
  match name {
    "-g"
    | "--debug"
    | "--release"
    | "--strip"
    | "--no-strip"
    | "--enable-coverage"
    | "--sort-input"
    | "--output-wat"
    | "-d"
    | "--deny-warn"
    | "--no-render"
    | "--output-json"
    | "--frozen"
    | "--profile"
    | "-q"
    | "--quiet"
    | "-v"
    | "-vv"
    | "--verbose"
    | "--trace" => true
    _ => moon_option_has_value(name)
  }
}

///|
fn is_non_executing_moon_option(subcommand : String, token : String) -> Bool {
  match token {
    "--dry-run" | "-h" | "--help" | "-V" | "--version" => true
    "--build-only" => subcommand == "run" || subcommand == "test"
    "--outline" => subcommand == "test"
    "-w" | "--watch" => subcommand == "check" || subcommand == "build"
    _ => false
  }
}

///|
fn is_standard_moon_test_cmd(cmd : String) -> Bool {
  is_standard_moon_cmd(cmd) &&
  (match parse_command_argv(cmd) {
    [_, "test", ..] => true
    _ => false
  })
}

///|
fn parse_nonneg_int_strict(text : String) -> Int32? {
  let chars = text.trim().to_array()
  if chars.is_empty() {
    return None
  }
  let max_value = 2147483647
  let mut value = 0
  for c in chars {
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
fn parse_moon_test_summary_line(line : String) -> (Int32, Int32, Int32)? {
  let mut trimmed = line.trim().to_owned()
  if trimmed.has_suffix(".") {
    trimmed = trimmed[:trimmed.length() - 1].to_owned()
  }
  if !trimmed.has_prefix("Total tests:") {
    return None
  }
  let rest = trimmed[12:].to_owned()
  let parts : Array[String] = []
  for seg in rest.split(",") {
    parts.push(seg.trim().to_owned())
  }
  if parts.length() < 3 {
    return None
  }
  let total = match parse_nonneg_int_strict(parts[0]) {
    Some(n) => n
    None => return None
  }
  let mut passed : Int32? = None
  let mut failed : Int32? = None
  for i = 1; i < parts.length(); i = i + 1 {
    let seg = parts[i]
    if seg.has_prefix("passed:") {
      passed = parse_nonneg_int_strict(seg[7:].to_owned())
    } else if seg.has_prefix("failed:") {
      failed = parse_nonneg_int_strict(seg[7:].to_owned())
    }
  }
  match (passed, failed) {
    (Some(p), Some(f)) => Some((total, p, f))
    _ => None
  }
}

///|
fn find_moon_test_summary(output : String) -> (Int32, Int32, Int32)? {
  let mut found : (Int32, Int32, Int32)? = None
  for raw in output.split("\n") {
    match parse_moon_test_summary_line(raw.to_owned()) {
      Some(summary) => found = Some(summary)
      None => ()
    }
  }
  found
}

///|
fn verify_moon_test_execution(stdout : String, stderr : String) -> String? {
  let summary = match find_moon_test_summary(stdout) {
    Some(s) => Some(s)
    None => find_moon_test_summary(stderr)
  }
  match summary {
    None =>
      Some(
        "moon test exited 0 without verifiable test execution summary (expected 'Total tests: <N>, passed: <P>, failed: 0.'; do not suppress output with -q/--quiet, or use moon check/build for compile-only validation)",
      )
    Some((total, passed, failed)) =>
      if failed > 0 {
        Some(
          "moon test reported " +
          failed.to_string() +
          " failed test(s) despite exit 0",
        )
      } else if total <= 0 || passed <= 0 {
        Some(
          "moon test executed 0 passing tests (Total tests: " +
          total.to_string() +
          ", passed: " +
          passed.to_string() +
          ", failed: " +
          failed.to_string() +
          "); ensure consumer defines tests matching any --filter, or use moon check/build for compile-only validation",
        )
      } else {
        None
      }
  }
}

///|
// Short test switches can be grouped (-vu). A value-taking switch ends
// the group, e.g. the 'u' in -funit belongs to the filter.
fn updates_snapshot(token : String) -> Bool {
  if token.has_prefix("--") {
    return token == "--update" || token.has_prefix("--update=")
  }
  if !token.has_prefix("-") {
    return false
  }
  for c in token {
    match c {
      'u' => return true
      'j' | 'p' | 'i' | 'l' | 'f' | 'Z' => return false
      _ => ()
    }
  }
  false
}

///|
// Reject test selectors at the gate only. A passing filtered test and a
// compiled dependency can come from different tests in the same file.
fn selects_tests(token : String) -> Bool {
  if token.has_prefix("--") {
    match token.split("=").next().unwrap_or(token[:]).to_owned() {
      "--filter" | "--index" | "--doc-index" | "--package" | "--package-path" =>
        true
      _ => false
    }
  } else if token.has_prefix("-") {
    for c in token {
      match c {
        'f' | 'i' | 'p' => return true
        'j' | 'l' | 'Z' => return false
        _ => ()
      }
    }
    false
  } else {
    true // a positional path restricts execution to a package or file
  }
}

///|
fn validate_consumer_command(
  cmd : String,
  target : String,
  gate~ : Bool = false,
) -> Result[Bool, String] {
  if target != "wasm" &&
    target != "wasm-gc" &&
    target != "native" &&
    target != "js" {
    return Err("unsupported declared consumer target '" + target + "'")
  }
  if !is_standard_moon_cmd(cmd) {
    return Ok(false)
  }
  let tokens = parse_command_argv(cmd)
  let is_run = tokens[1] == "run"
  let mut run_input_seen = false
  let mut found : String? = None
  let mut cursor = 2
  while cursor < tokens.length() {
    let token = tokens[cursor]
    cursor = cursor + 1
    if gate &&
      tokens[1] == "test" &&
      (selects_tests(token) || (token == "--" && cursor < tokens.length())) {
      return Err(
        "check-pack requires an unfiltered moon test for the whole consumer module; remove test selectors and paths or use diagnose for selected tests",
      )
    }
    if token == "--" {
      break
    }
    if tokens[1] == "test" &&
      (
        updates_snapshot(token) ||
        token == "--patch-file" ||
        token.has_prefix("--patch-file=")
      ) {
      return Err(
        "moon test must use the original assertions without --update, -u or --patch-file",
      )
    }
    if token == "--target-dir" || token.has_prefix("--target-dir=") {
      return Err(
        "consumer command must use the isolated build directory, omit --target-dir",
      )
    }
    if is_non_executing_moon_option(tokens[1], token) {
      return Err(
        "consumer command option '" +
        token +
        "' previews or does not execute target validation",
      )
    }
    let selected = if token == "--target" {
      if cursor >= tokens.length() || tokens[cursor].has_prefix("-") {
        return Err("consumer command has --target without a target value")
      }
      let value = tokens[cursor]
      cursor = cursor + 1
      Some(value)
    } else if token.has_prefix("--target=") {
      Some(token[9:].to_owned())
    } else {
      if is_run && token.has_prefix("-e") {
        if token == "-e" {
          cursor = cursor + 1
        }
        run_input_seen = true
      } else if moon_option_has_value(token) {
        cursor = cursor + 1
      } else if is_run && !is_moon_run_option(token) {
        // An unknown token after the run input may begin program arguments, even with a hyphen.
        // Preserve options with attached values where their interpretation is explicit.
        if run_input_seen {
          break
        }
        if token.has_prefix("-") && token != "-" {
          return Err(
            "cannot establish the consumer target for Moon run option '" +
            token +
            "'",
          )
        }
        run_input_seen = true
      }
      None
    }
    if selected is Some(value) {
      if found is Some(_) {
        return Err("consumer command contains multiple --target options")
      }
      found = Some(value)
    }
  }
  match found {
    None =>
      Err(
        "consumer command must select --target " +
        target +
        " (use --target {target} in the template)",
      )
    Some(actual) if actual != target =>
      Err(
        "declared target '" +
        target +
        "' differs from consumer command target '" +
        actual +
        "'",
      )
    Some(_) => Ok(true)
  }
}

///|
fn validate_consumer_targets(
  cfg : RunConfig,
  require_verified~ : Bool,
) -> Result[Unit, String] {
  let seen : Map[String, Bool] = Map([])
  for target in cfg.targets {
    if seen.contains(target) {
      return Err("duplicate declared --target: " + target)
    }
    seen[target] = true
    let cmd = substitute_target(cfg.consumer_cmd_template, target)
    match validate_consumer_command(cmd, target, gate=require_verified) {
      Err(e) => return Err(e)
      Ok(false) if require_verified =>
        return Err(
          "check-pack requires a direct Moon command with an explicit target; custom command target is unverified",
        )
      _ => ()
    }
  }
  Ok(())
}
