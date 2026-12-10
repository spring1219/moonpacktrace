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
    | "--build-only"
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
    "--outline" => subcommand == "test"
    "-w" | "--watch" => subcommand == "check" || subcommand == "build"
    _ => false
  }
}

///|
fn validate_consumer_command(
  cmd : String,
  target : String,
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
    if token == "--" {
      break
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
    match validate_consumer_command(cmd, target) {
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
