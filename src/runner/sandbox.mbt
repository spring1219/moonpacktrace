///|
pub(all) struct RunConfig {
  zip_path : String
  tree_path : String
  consumer_path : String
  targets : Array[String]
  consumer_cmd_template : String
  budget : Int
  repeat : Int
  upstream_url : String
  upstream_cache_dir : String?
  work_dir : String?
  out_dir : String
  timeout_ms : Int
  strict_unsafe_paths : Bool
  keep_work : Bool
  allow_drift_replace : Bool
}

///|
pub(all) struct TrialOutcome {
  exit_code : Int
  passed : Bool
  stdout : String
  stderr : String
  signature : String
  legacy_signatures : Array[String]
  target_zip_fetches : Int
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
    Some(h) => if !h.is_empty() { return Some(join_path(join_path(h, ".moon"), "registry")) }
    None => ()
  }
  match @env.get_env_var("USERPROFILE") {
    Some(up) => if !up.is_empty() { return Some(join_path(join_path(up, ".moon"), "registry")) }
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
    match (try Some(@json.parse(line)) catch { _ => None }) {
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
async fn seed_transitive_indices(
  trial_index_user_dir : String,
  upstream_cache_dir : String?,
  initial_deps : Array[String],
  target_mod_name : String,
) -> Unit {
  let cache_root = match upstream_cache_dir {
    Some(r) => r
    None => return
  }
  let src_index_user = join_path(join_path(cache_root, "index"), "user")
  if !(@fs.exists(src_index_user) catch { _ => false }) {
    return
  }
  let queue : Array[String] = []
  let visited : Map[String, Bool] = Map([])
  visited[target_mod_name] = true
  for dep in initial_deps {
    if !visited.contains(dep) {
      visited[dep] = true
      queue.push(dep)
    }
  }
  let mut head = 0
  let max_nodes = 128
  while head < queue.length() && head < max_nodes {
    let mod_name = queue[head]
    head = head + 1
    let (owner, pkg) = match @core.split_module_name(mod_name) {
      Ok(pair) => pair
      Err(_) => continue
    }
    let src_file = join_path(join_path(src_index_user, owner), pkg + ".index")
    if !(@fs.exists(src_file) catch { _ => false }) {
      continue
    }
    let content = try Some(@fs.read_file(src_file).text()) catch { _ => None }
    match content {
      None => ()
      Some(text) => {
        let dst_owner_dir = join_path(trial_index_user_dir, owner)
        ignore(
          try Some(@fs.mkdir(dst_owner_dir, recursive=true, allow_exist=true)) catch {
            _ => None
          },
        )
        let dst_file = join_path(dst_owner_dir, pkg + ".index")
        ignore(
          try Some(@fs.write_file(dst_file, text, create_mode=CreateOrTruncate)) catch {
            _ => None
          },
        )
        for next_dep in parse_deps_from_index_jsonl(text) {
          if !visited.contains(next_dep) {
            visited[next_dep] = true
            queue.push(next_dep)
          }
        }
      }
    }
  }
}

///|
async fn read_consumer_imports(consumer_dir : String) -> Array[String] {
  let out : Array[String] = []
  let mod_path = join_path(consumer_dir, "moon.mod")
  let txt = if (@fs.exists(mod_path) catch { _ => false }) {
    try Some(@fs.read_file(mod_path).text()) catch { _ => None }
  } else {
    let json_path = join_path(consumer_dir, "moon.mod.json")
    if (@fs.exists(json_path) catch { _ => false }) {
      try Some(@fs.read_file(json_path).text()) catch { _ => None }
    } else {
      None
    }
  }
  match txt {
    Some(s) =>
      match @core.parse_moon_mod(s) {
        Ok(m) =>
          for pair in m.imports {
            out.push(pair.0)
          }
        Err(_) => ()
      }
    None => ()
  }
  out
}

///|
fn build_config_json(port : Int) -> String {
  let base = "http://127.0.0.1:" + port.to_string()
  let obj : Map[String, Json] = Map([
    ("api", Json::string(base)),
    ("index", Json::string(base + "/git/index")),
    ("download", Json::string(base)),
  ])
  Json::object(obj).stringify()
}

///|
pub async fn run_isolated_trial(
  work_root : String,
  trial_id : Int,
  port : Int,
  registry : LoopbackRegistry,
  manifest : @core.ModManifest,
  trial_zip_bytes : Bytes,
  trial_zip_sha256 : String,
  consumer_src_dir : String,
  consumer_cmd : String,
  upstream_cache_dir : String?,
  timeout_ms : Int,
  keep_work : Bool,
  target~ : String,
  legacy_replay? : Bool = false,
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
  let trial_moon_home = join_path(trial_dir, "moon_home")
  let trial_index_user = join_path(
    join_path(join_path(trial_moon_home, "registry"), "index"),
    "user",
  )
  let target_owner_dir = join_path(trial_index_user, owner)
  @fs.mkdir(target_owner_dir, recursive=true, allow_exist=true) catch {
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
  let initial_deps : Array[String] = []
  for pair in manifest.imports {
    initial_deps.push(pair.0)
  }
  for dep in read_consumer_imports(consumer_src_dir) {
    initial_deps.push(dep)
  }
  seed_transitive_indices(
    trial_index_user,
    upstream_cache_dir,
    initial_deps,
    manifest.name,
  )
  // Also preserve any existing versions in host index for target module while overriding target version checksum
  let existing_target_idx : String? = match upstream_cache_dir {
    Some(cr) => {
      let p = join_path(
        join_path(join_path(join_path(cr, "index"), "user"), owner),
        pkg + ".index",
      )
      if (@fs.exists(p) catch { _ => false }) {
        try Some(@fs.read_file(p).text()) catch { _ => None }
      } else {
        None
      }
    }
    None => None
  }
  let target_idx_content = @core.patch_index_jsonl(
    existing_target_idx,
    manifest,
    trial_zip_sha256,
  )
  let target_idx_path = join_path(target_owner_dir, pkg + ".index")
  @fs.write_file(target_idx_path, target_idx_content, create_mode=CreateOrTruncate) catch {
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
        infra_error: "failed to write target index: " + e.to_string(),
      }
  }
  let cfg_path = join_path(trial_moon_home, "config.json")
  @fs.write_file(
    cfg_path,
    build_config_json(port),
    create_mode=CreateOrTruncate,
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
  match copy_dir_clean(consumer_src_dir, trial_consumer) {
    Ok(_) => ()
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
        infra_error: "failed to copy consumer: " + e,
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
  let extra_env : Map[String, String] = Map([
    ("MOON_HOME", trial_moon_home),
    ("MOONCAKES_REGISTRY", base_url),
    ("MOON_REGISTRY_API", "0"),
    ("NO_PROXY", "127.0.0.1,localhost"),
    ("no_proxy", "127.0.0.1,localhost"),
    ("NO_COLOR", "1"),
    ("TMPDIR", trial_tmp),
    ("TMP", trial_tmp),
    ("TEMP", trial_tmp),
  ])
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
  let run_res = try
    Ok(
      @async.with_timeout(timeout_ms, async fn() {
        @process.collect_output(
          prog,
          argv,
          extra_env=extra_env,
          inherit_env=true,
          cwd=trial_consumer,
          no_console_window=true,
        )
      }),
    )
  catch {
    e => Err(e.to_string())
  }
  let fetches = registry.target_zip_fetches
  let served_sha = registry.last_served_sha256
  // Resolve real paths before cleanup so temp path normalization strips both logical and canonical paths
  let strip_paths : Array[String] = [trial_consumer, trial_moon_home, trial_dir]
  match (try Some(@fs.realpath(trial_consumer)) catch { _ => None }) {
    Some(rp) => strip_paths.push(rp)
    None => ()
  }
  match (try Some(@fs.realpath(trial_moon_home)) catch { _ => None }) {
    Some(rp) => strip_paths.push(rp)
    None => ()
  }
  match (try Some(@fs.realpath(trial_dir)) catch { _ => None }) {
    Some(rp) => strip_paths.push(rp)
    None => ()
  }
  if !keep_work {
    safe_rmdir(trial_dir)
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
    Ok((code, out_data, err_data)) => {
      let stdout = out_data.text() catch { _ => "" }
      let stderr = err_data.text() catch { _ => "" }
      let sig = @core.extract_error_signature(code, stdout, stderr, strip_paths)
      let mut infra_err = ""
      if fetches <= 0 {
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
      } else if target == "js" &&
        code != 0 &&
        stderr.contains("Failed to spawn command") &&
        stderr.contains("\"node\"") {
        infra_err = "Node.js could not be started for target js; put node on PATH or use moon check for compile-only validation"
      } else if stderr.contains("Checksum mismatch for ") {
        infra_err = "registry checksum mismatch reported by moon toolchain"
      } else if stderr.contains("corrupt deflate stream") {
        infra_err = "corrupt archive stream reported by moon toolchain during install"
      }
      {
        exit_code: code,
        passed: code == 0 && infra_err.is_empty(),
        stdout,
        stderr,
        signature: sig,
        legacy_signatures: if legacy_replay && code != 0 {
          @core.legacy_error_signatures(code, stdout, stderr, strip_paths)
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
