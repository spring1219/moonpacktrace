///|
let windows_build_path_message : String = "Windows MoonBit could not write a build artifact at a path of 260 or more characters. Use a shorter --work-dir or TEMP path."

///|
/// Some Windows MoonBit versions report paths beyond MAX_PATH as missing files.
fn windows_build_path_failure(stderr : String, build_root : String) -> Bool {
  let prefix = strip_win_extended_prefix(build_root).replace_all(
      old="\\",
      new="/",
    ) +
    "/"
  let marker = "Sys_error(\""
  let suffix = ": No such file or directory\")"
  for raw in stderr.split("\n") {
    let line = raw.trim().to_owned()
    let error = if line.has_prefix("Error: ") {
      line[7:].to_owned()
    } else {
      line
    }
    if !error.has_prefix(marker) || !error.has_suffix(suffix) {
      continue
    }
    let path = error[marker.length():error.length() - suffix.length()]
      .to_owned()
      .replace_all(old="\\\\", new="\\")
    let path = strip_win_extended_prefix(path).replace_all(old="\\", new="/")
    if path.length() >= 260 && path.has_prefix(prefix) {
      return true
    }
  }
  false
}

///|
pub(all) struct RunConfig {
  zip_path : String
  tree_path : String
  consumer_path : String
  targets : Array[String]
  consumer_cmd_template : String
  budget : Int32
  repeat : Int32
  upstream_url : String
  upstream_cache_dir : String?
  work_dir : String?
  out_dir : String
  timeout_ms : Int32
  strict_unsafe_paths : Bool
  keep_work : Bool
  allow_drift_replace : Bool
}

///|
pub(all) struct TrialOutcome {
  exit_code : Int32
  passed : Bool
  stdout : String
  stderr : String
  signature : String
  legacy_signatures : Array[String]
  target_zip_fetches : Int32
  served_sha256 : String
  infra_error : String
}

///|
pub fn detect_default_registry_cache() -> String? {
  match @env.get_env_var("MOON_HOME") {
    Some(mh) => if !mh.is_empty() { return Some(join_path(mh, "registry")) }
    None => ()
  }
  match @env.get_env_var("HOME") {
    Some(h) =>
      if !h.is_empty() {
        return Some(join_path(join_path(h, ".moon"), "registry"))
      }
    None => ()
  }
  match @env.get_env_var("USERPROFILE") {
    Some(up) =>
      if !up.is_empty() {
        return Some(join_path(join_path(up, ".moon"), "registry"))
      }
    None => ()
  }
  None
}

///|
pub fn substitute_target(cmd_template : String, target : String) -> String {
  let parts : Array[String] = []
  for p in cmd_template.split("{target}") {
    parts.push(p.to_owned())
  }
  let sb = StringBuilder()
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(target)
    }
    sb.write_string(parts[i])
  }
  sb.to_string()
}

///|
fn has_unquoted_shell_ops(cmd : String) -> Bool {
  let chars = cmd.to_array()
  let mut in_single = false
  let mut in_double = false
  for c in chars {
    if c == '\'' && !in_double {
      in_single = !in_single
    } else if c == '"' && !in_single {
      in_double = !in_double
    } else if !in_single && !in_double {
      if c == '&' || c == '|' || c == ';' || c == '>' || c == '<' {
        return true
      }
    }
  }
  false
}

///|
pub fn parse_command_argv(cmd : String) -> Array[String] {
  let out : Array[String] = []
  let cur = StringBuilder()
  let mut has_token = false
  let mut in_single = false
  let mut in_double = false
  let chars = cmd.to_array()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if in_single {
      if c == '\'' {
        in_single = false
      } else {
        cur.write_char(c)
      }
    } else if in_double {
      if c == '"' {
        in_double = false
      } else if c == '\\' && i + 1 < chars.length() && chars[i + 1] == '"' {
        i = i + 1
        cur.write_char('"')
      } else {
        cur.write_char(c)
      }
    } else if c == '\'' {
      in_single = true
      has_token = true
    } else if c == '"' {
      in_double = true
      has_token = true
    } else if c == ' ' || c == '\t' {
      if has_token {
        out.push(cur.to_string())
        cur.reset()
        has_token = false
      }
    } else {
      cur.write_char(c)
      has_token = true
    }
    i = i + 1
  }
  if has_token {
    out.push(cur.to_string())
  }
  out
}

///|
fn parse_deps_from_index_jsonl(jsonl : String) -> Array[String] {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for raw in jsonl.split("\n") {
    let line = raw.trim().to_owned()
    if line.is_empty() {
      continue
    }
    match (Some(@json.parse(line)) catch { _ => None }) {
      Some(Object(obj)) =>
        match obj.get("deps") {
          Some(Object(deps)) =>
            for k, _ in deps {
              if !seen.contains(k) {
                seen[k] = true
                out.push(k)
              }
            }
          _ => ()
        }
      _ => ()
    }
  }
  out
}

///|
priv struct RegistryIndexSnapshot {
  dependencies : Array[(String, String, String)]
  previous_target_index : String?
}

///|
async fn prepare_registry_index(
  upstream_cache_dir : String?,
  consumer_files : Map[String, Bytes],
  manifest : @core.ModManifest,
  owner : String,
  pkg : String,
) -> RegistryIndexSnapshot {
  let entries : Array[(String, String, String)] = []
  guard upstream_cache_dir is Some(root) else {
    return { dependencies: entries, previous_target_index: None, }
  }
  let src = join_path(join_path(root, "index"), "user")
  let previous = Some(
    @fs.read_file(join_path(join_path(src, owner), pkg + ".index")).text(),
  ) catch {
    _ => None
  }
  let queue = read_consumer_imports(consumer_files)
  for dep in manifest.imports {
    queue.push(dep.0)
  }
  let visited : Map[String, Bool] = Map([(manifest.name, true)])
  for head = 0; head < queue.length(); head = head + 1 {
    let name = queue[head]
    if visited.contains(name) {
      continue
    }
    visited[name] = true
    guard @core.split_module_name(name) is Ok((dep_owner, dep_pkg)) else {
      continue
    }
    let file = join_path(join_path(src, dep_owner), dep_pkg + ".index")
    let content = @fs.read_file(file).text() catch { _ => continue }
    entries.push((dep_owner, dep_pkg, content))
    for dep in parse_deps_from_index_jsonl(content) {
      if !visited.contains(dep) {
        queue.push(dep)
      }
    }
  }
  { dependencies: entries, previous_target_index: previous, }
}

///|
async fn seed_transitive_indices(
  trial_index_user_dir : String,
  snapshot : RegistryIndexSnapshot,
) -> Unit {
  for entry in snapshot.dependencies {
    let index = join_path(
      join_path(trial_index_user_dir, entry.0),
      entry.1 + ".index",
    )
    @fs.mkdir(
      @path.Path(index).dirname().to_string(),
      recursive=true,
      allow_exist=true,
    )
    @fs.write_file(index, entry.2, create_mode=CreateOrTruncate, sync=NoSync)
  }
}

///|
fn read_consumer_imports(consumer_files : Map[String, Bytes]) -> Array[String] {
  let manifest = match consumer_files.get("moon.mod") {
    Some(bytes) => Some(bytes)
    None => consumer_files.get("moon.mod.json")
  }
  guard manifest is Some(bytes) else { return [] }
  match @core.parse_consumer_imports(@utf8.decode_lossy(bytes[:])) {
    Ok(names) => names
    Err(_) => []
  }
}

///|
fn build_config_json(port : Int32) -> String {
  let base = "http://127.0.0.1:" + port.to_string()
  let obj : Map[String, Json] = Map([
    ("api", Json::string(base)),
    ("index", Json::string(base + "/git/index")),
    ("download", Json::string(base)),
  ])
  Json::object(obj).stringify()
}

///|
fn node_spawn_failed(stderr : String) -> Bool {
  for line in stderr.split("\n") {
    let fields = line.split("Failed to spawn command ").collect()
    if fields.length() != 2 {
      continue
    }
    let cmd = fields[1].strip_prefix("Command { std: ").unwrap_or(fields[1])
    // Rust includes the working directory in Unix Command debug output.
    let program = if cmd.has_prefix("cd \"") {
      let parts = cmd.split("\" && ").collect()
      guard parts.length() == 2 else { continue }
      parts[1]
    } else {
      cmd
    }
    if program.has_prefix("\"node\"") || program.has_prefix("\"node.exe\"") {
      return true
    }
  }
  false
}

///|
// collect_output uses the default 5-second graceful cancellation. Keep
// draining both pipes concurrently, but stop the timed-out child at once.
async fn collect_with_deadline(
  prog : String,
  argv : Array[String],
  cwd~ : String,
  extra_env~ : Map[String, String],
  inherit_env~ : Bool,
  timeout_ms : Int32,
) -> (Int32, String, String) {
  @async.with_timeout(timeout_ms, async fn() {
    for retries = 0; retries <= 3; retries = retries + 1 {
      // Keep both handles open until the task group has finished cancelling
      // pending reads, including overlapped I/O on Windows.
      let (out, out_writer) = @process.read_from_process()
      defer out.close()
      let (err, err_writer) = @process.read_from_process()
      defer err.close()
      let result = @async.with_task_group(async fn(group) {
        let child = @process.spawn(
          group,
          prog,
          argv,
          extra_env~,
          inherit_env~,
          cwd~,
          stdout=out_writer,
          stderr=err_writer,
          no_console_window=true,
          cancel_handler=@process.hard_cancel(),
        ) catch {
          e => {
            // A just-copied executable may still be open for writing on Linux.
            // Retry only an exec failure, never an already-started command.
            if retries >= 3 ||
              !e.to_string().contains("@process.spawn(): Text file busy") {
              raise e
            }
            return None
          }
        }
        let stdout = group.spawn(() => out.read_all())
        let stderr = group.spawn(() => err.read_all())
        let code = child.wait()
        let out_data = stdout.wait()
        let err_data = stderr.wait()
        let out_text = out_data.text() catch { _ => "" }
        let err_text = err_data.text() catch { _ => "" }
        Some((code, out_text, err_text))
      })
      if result is Some(output) {
        break output
      }
      @async.sleep(10 * (retries + 1))
    } nobreak {
      fail("consumer launch retry limit exceeded")
    }
  })
}

///|
fn isolated_workspace_env(
  overrides : Map[String, String],
) -> (Map[String, String], Bool) {
  overrides["MOON_WORK"] = "off"
  if @env.get_env_var("MOON_NO_WORKSPACE") is None {
    return (overrides, true)
  }
  // Inheriting both flags prints a deprecation warning into the full error fingerprint.
  let env : Map[String, String] = Map([])
  for key, value in @env.get_env_vars() {
    let canonical = if @async.platform is Windows {
      key.to_upper()
    } else {
      key
    }
    if canonical != "MOON_NO_WORKSPACE" && canonical != "MOON_WORK" {
      env[key] = value
    }
  }
  for key, value in overrides {
    env[key] = value
  }
  (env, false)
}

///|
// Moon resolves every declared module, even if no package imports it.
// Look for an actual compiler interface under this fresh build's dependency
// directory. all_pkgs.json alone also lists packages that were never built.
async fn compiled_dependency(
  consumer : String,
  target : String,
  command : String,
  module_name : String,
) -> Bool {
  let mode = match command {
    "run" => "build"
    _ => command
  }
  let build = join_path(consumer, "_build/" + target)
  for profile in ["debug", "release"] {
    let dir = join_path(build, profile + "/" + mode)
    let root = join_path(dir, ".mooncakes/" + module_name)
    // A nested module can share the directory prefix with its parent.
    // Bind each materialized interface to its exact module in Moon's build plan.
    let plan = @json.parse(
      @fs.read_file(join_path(dir, "all_pkgs.json")).text(),
    ) catch {
      _ => continue
    }
    guard plan is Object(obj) && obj.get("packages") is Some(Array(packages)) else {
      continue
    }
    for entry in packages {
      guard entry is Object(item) &&
        item.get("root") is Some(String(name)) &&
        name == module_name &&
        item.get("artifact") is Some(String(file)) &&
        file.has_suffix(".mi") else {
        continue
      }
      let exists = (@fs.kind(file, follow_symlink=false)
      is @fs.FileKind::Regular) catch {
        _ => false
      }
      if exists &&
        @core.is_safe_tree_target(
          strip_win_extended_prefix(root),
          strip_win_extended_prefix(file),
        ) {
        return true
      }
    }
  }
  false
}

///|
async fn run_isolated_trial(
  work_root : String,
  trial_id : Int32,
  port : Int32,
  registry : LoopbackRegistry,
  manifest : @core.ModManifest,
  trial_zip_bytes : Bytes,
  trial_zip_sha256 : String,
  consumer : ScannedTree,
  consumer_cmd : String,
  index_snapshot : RegistryIndexSnapshot,
  timeout_ms : Int32,
  keep_work : Bool,
  target~ : String,
  legacy_replay~ : Bool = false,
  replay_signature? : String,
  legacy_workspace~ : Bool = false,
) -> TrialOutcome {
  let (owner, pkg) = match @core.split_module_name(manifest.name) {
    Ok(pair) => pair
    Err(e) =>
      return {
        exit_code: 2,
        passed: false,
        stdout: "",
        stderr: "",
        signature: "",
        legacy_signatures: [],
        target_zip_fetches: 0,
        served_sha256: "",
        infra_error: e,
      }
  }
  let trial_dir = join_path(work_root, "trial_" + trial_id.to_string())
  safe_rmdir(trial_dir)
  @fs.mkdir(trial_dir, recursive=true, allow_exist=true) catch {
    e =>
      return {
        exit_code: 2,
        passed: false,
        stdout: "",
        stderr: "",
        signature: "",
        legacy_signatures: [],
        target_zip_fetches: 0,
        served_sha256: "",
        infra_error: "failed to create trial dir: " + e.to_string(),
      }
  }
  defer (if !keep_work {
    @async.protect_from_cancel(() => safe_rmdir(trial_dir))
  })
  let trial_moon_home = join_path(trial_dir, "moon_home")
  let trial_index_user = join_path(
    join_path(join_path(trial_moon_home, "registry"), "index"),
    "user",
  )
  let target_idx_path = join_path(
    join_path(trial_index_user, owner),
    pkg + ".index",
  )
  @fs.mkdir(
    @path.Path(target_idx_path).dirname().to_string(),
    recursive=true,
    allow_exist=true,
  ) catch {
    e =>
      return {
        exit_code: 2,
        passed: false,
        stdout: "",
        stderr: "",
        signature: "",
        legacy_signatures: [],
        target_zip_fetches: 0,
        served_sha256: "",
        infra_error: "failed to create trial index dir: " + e.to_string(),
      }
  }
  let target_idx_content = @core.patch_index_jsonl(
    index_snapshot.previous_target_index,
    manifest,
    trial_zip_sha256,
  )
  try {
    seed_transitive_indices(trial_index_user, index_snapshot)
    @fs.write_file(
      target_idx_path,
      target_idx_content,
      create_mode=CreateOrTruncate,
      sync=NoSync,
    )
  } catch {
    e =>
      return {
        exit_code: 2,
        passed: false,
        stdout: "",
        stderr: "",
        signature: "",
        legacy_signatures: [],
        target_zip_fetches: 0,
        served_sha256: "",
        infra_error: "failed to seed trial registry index: " + e.to_string(),
      }
  }
  let cfg_path = join_path(trial_moon_home, "config.json")
  @fs.write_file(
    cfg_path,
    build_config_json(port),
    create_mode=CreateOrTruncate,
    sync=NoSync,
  ) catch {
    e =>
      return {
        exit_code: 2,
        passed: false,
        stdout: "",
        stderr: "",
        signature: "",
        legacy_signatures: [],
        target_zip_fetches: 0,
        served_sha256: "",
        infra_error: "failed to write config.json: " + e.to_string(),
      }
  }
  let trial_consumer = join_path(trial_dir, "consumer")
  write_tree_snapshot(consumer, trial_consumer) catch {
    e =>
      return {
        exit_code: 2,
        passed: false,
        stdout: "",
        stderr: "",
        signature: "",
        legacy_signatures: [],
        target_zip_fetches: 0,
        served_sha256: "",
        infra_error: "failed to copy consumer: " + e.to_string(),
      }
  }
  let trial_tmp = join_path(trial_dir, "tmp")
  @fs.mkdir(trial_tmp, recursive=true, allow_exist=true) catch {
    e =>
      return {
        exit_code: 2,
        passed: false,
        stdout: "",
        stderr: "",
        signature: "",
        legacy_signatures: [],
        target_zip_fetches: 0,
        served_sha256: "",
        infra_error: "failed to create trial tmp dir: " + e.to_string(),
      }
  }
  registry.set_trial_zip(trial_zip_bytes, trial_zip_sha256)
  let base_url = "http://127.0.0.1:" + port.to_string()
  let (extra_env, inherit_env) = isolated_workspace_env(
    Map([
      ("MOON_HOME", trial_moon_home),
      ("MOONCAKES_REGISTRY", base_url),
      ("MOON_REGISTRY_API", "0"),
      ("NO_PROXY", "127.0.0.1,localhost"),
      ("no_proxy", "127.0.0.1,localhost"),
      ("NO_COLOR", "1"),
      ("TMPDIR", trial_tmp),
      ("TMP", trial_tmp),
      ("TEMP", trial_tmp),
    ]),
  )
  if legacy_workspace {
    extra_env["MOON_NO_WORKSPACE"] = "1"
  }
  let (prog, argv) : (String, Array[String]) = if has_unquoted_shell_ops(
      consumer_cmd,
    ) {
    match @async.platform {
      Windows => ("cmd.exe", ["/C", consumer_cmd])
      _ => ("/bin/sh", ["-c", consumer_cmd])
    }
  } else {
    let tokens = parse_command_argv(consumer_cmd)
    if tokens.is_empty() {
      return {
        exit_code: 2,
        passed: false,
        stdout: "",
        stderr: "",
        signature: "",
        legacy_signatures: [],
        target_zip_fetches: 0,
        served_sha256: "",
        infra_error: "empty consumer command",
      }
    }
    let rest : Array[String] = []
    for i = 1; i < tokens.length(); i = i + 1 {
      rest.push(tokens[i])
    }
    (tokens[0], rest)
  }
  let run_res = Ok(
    collect_with_deadline(
      prog,
      argv,
      cwd=trial_consumer,
      extra_env~,
      inherit_env~,
      timeout_ms,
    ),
  ) catch {
    e => Err(e.to_string())
  }
  let fetches = registry.target_zip_fetches
  let served_sha = registry.last_served_sha256
  // Resolve real paths before cleanup so temp path normalization strips both logical and canonical paths
  let strip_paths : Array[String] = [trial_consumer, trial_moon_home, trial_dir]
  match (Some(@fs.realpath(trial_consumer)) catch { _ => None }) {
    Some(rp) => strip_paths.push(rp)
    None => ()
  }
  match (Some(@fs.realpath(trial_moon_home)) catch { _ => None }) {
    Some(rp) => strip_paths.push(rp)
    None => ()
  }
  match (Some(@fs.realpath(trial_dir)) catch { _ => None }) {
    Some(rp) => strip_paths.push(rp)
    None => ()
  }
  match run_res {
    Err(err_msg) =>
      {
        exit_code: 2,
        passed: false,
        stdout: "",
        stderr: err_msg,
        signature: "",
        legacy_signatures: [],
        target_zip_fetches: fetches,
        served_sha256: served_sha,
        infra_error: "consumer process execution failed: " + err_msg,
      }
    Ok((code, stdout, stderr)) => {
      let native_moon = target == "native" && is_standard_moon_cmd(consumer_cmd)
      let sig = @core.extract_error_signature(
        code,
        stdout,
        stderr,
        strip_paths,
        native_moon~,
      )
      let mut infra_err = ""
      if code != 0 &&
        @async.platform is Windows &&
        windows_build_path_failure(stderr, join_path(trial_consumer, "_build")) {
        infra_err = windows_build_path_message
      } else if !registry.upstream_error.is_empty() {
        infra_err = registry.upstream_error
      } else if fetches <= 0 &&
        code != 0 &&
        stderr.contains("Failed to resolve the module dependency graph") {
        let root = registry.upstream_cache_dir.unwrap_or("<registry>")
        let mut location = join_path(root, "index/user")
        let mut reason = "Failed to resolve the module dependency graph"
        for line in stderr.split("\n") {
          if line.contains("Failed to resolve registry dependency") {
            reason = line.trim().to_owned()
            // Moon names the dependency that actually failed resolution.
            // Other versions in the index may reference unused modules.
            let parts = reason.split("`").collect()
            if parts.length() >= 3 &&
              @core.split_module_name(parts[1].to_owned()) is Ok((owner, pkg)) {
              location = join_path(join_path(location, owner), pkg + ".index")
            }
            break
          }
        }
        infra_err = reason +
          ". Check the file index at " +
          location +
          " (run MOON_REGISTRY_API=0 moon update or point --upstream-cache at a registry with an index). ZIP downloads alone cannot resolve dependencies."
      } else if fetches <= 0 {
        infra_err = "target package " +
          manifest.name +
          "@" +
          manifest.version +
          " was NOT fetched from loopback registry (consumer did not consume target package as a registry dependency)"
      } else if served_sha != trial_zip_sha256 {
        infra_err = "served ZIP digest mismatch: expected " +
          trial_zip_sha256 +
          ", served " +
          served_sha
      } else if target == "js" && code != 0 && node_spawn_failed(stderr) {
        infra_err = "Node.js could not be started for target js; put node on PATH or use moon check for compile-only validation"
      } else if stderr.contains("Checksum mismatch for ") {
        infra_err = "registry checksum mismatch reported by moon toolchain"
      } else if stderr.contains("corrupt deflate stream") {
        infra_err = "corrupt archive stream reported by moon toolchain during install"
      } else if code == 0 && is_standard_moon_test_cmd(consumer_cmd) {
        if verify_moon_test_execution(stdout, stderr) is Some(reason) {
          infra_err = reason
        }
      }
      if code == 0 &&
        infra_err.is_empty() &&
        is_standard_moon_cmd(consumer_cmd) &&
        !compiled_dependency(trial_consumer, target, argv[0], manifest.name) {
        infra_err = "downloaded " +
          manifest.name +
          " but found no compiled dependency interface for " +
          target +
          " in the isolated build; import the package in the selected consumer"
      }
      {
        exit_code: code,
        passed: code == 0 && infra_err.is_empty(),
        stdout,
        stderr,
        signature: sig,
        legacy_signatures: if code != 0 &&
          (legacy_replay || replay_signature is Some(_)) {
          @core.legacy_error_signatures(
            code,
            stdout,
            stderr,
            strip_paths,
            recorded?=replay_signature,
            legacy_paths=legacy_replay,
            native_workspace=legacy_workspace && native_moon,
            native_moon~,
          )
        } else {
          []
        },
        target_zip_fetches: fetches,
        served_sha256: served_sha,
        infra_error: infra_err,
      }
    }
  }
}
