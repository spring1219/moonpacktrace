///|
/// Resolve existing ancestors before writing to a user-supplied directory.
async fn resolve_output_dir(path : @path.Path) -> @path.Path {
  @path.Path(@fs.realpath(path.to_string())) catch {
    e => {
      if @fs.exists(path.to_string()) {
        raise e
      }
      let parent = path.dirname()
      if parent == path {
        raise e
      }
      resolve_output_dir(parent).join(@path.Path(path.basename().to_owned()))
    }
  }
}

///|
async fn fresh_work_root(parent : String, prefix : String) -> String {
  @fs.mkdir(parent, recursive=true, allow_exist=true)
  let prefix = prefix + @env.now().to_string() + "-"
  for index = 0; index < 32; index = index + 1 {
    let candidate = join_path(parent, prefix + index.to_string())
    @fs.mkdir(candidate, permission=0o700) catch {
      e => if @fs.exists(candidate) { continue } else { raise e }
    }
    return candidate
  }
  fail("could not allocate a fresh workspace")
}

///|
///|
async fn find_git_ancestors(tree_root_real : String) -> (String?, Array[String]) {
  let mut dir = @path.Path(tree_root_real)
  let rev_segments : Array[String] = []
  while true {
    let dir_str = dir.to_string()
    let git_entry = join_path(dir_str, ".git")
    if (@fs.exists(git_entry) catch { _ => false }) {
      let segments : Array[String] = []
      let mut i = rev_segments.length() - 1
      while i >= 0 {
        segments.push(rev_segments[i])
        i = i - 1
      }
      return (Some(dir_str), segments)
    }
    let parent = dir.dirname()
    if parent == dir {
      return (None, [])
    }
    rev_segments.push(dir.basename().to_owned())
    dir = parent
  }
  (None, [])
}

///|
async fn copy_optional_regular_file(src : String, dst : String) -> Unit {
  let is_reg = try @fs.kind(src, follow_symlink=true) is @fs.FileKind::Regular catch {
    _ => false
  }
  if is_reg {
    let bytes = @fs.read_file(src).binary()
    let target = @path.Path(dst)
    @fs.mkdir(target.dirname().to_string(), recursive=true, allow_exist=true)
    @fs.write_file(dst, bytes, create_mode=CreateOrTruncate)
  }
}

///|
async fn copy_git_info_exclude(git_root : String, dst_git_dir : String) -> Unit {
  let git_entry = join_path(git_root, ".git")
  let kind = try @fs.kind(git_entry, follow_symlink=true) catch {
    _ => return
  }
  match kind {
    @fs.FileKind::Directory =>
      copy_optional_regular_file(
        join_path(join_path(git_entry, "info"), "exclude"),
        join_path(join_path(dst_git_dir, "info"), "exclude"),
      )
    @fs.FileKind::Regular => {
      let content = @fs.read_file(git_entry).text() catch { _ => return }
      let trimmed = content.trim().to_owned()
      if trimmed.has_prefix("gitdir:") {
        let raw_dir = trimmed[7:].trim().to_owned()
        if !raw_dir.is_empty() {
          let resolved_gitdir = @path.Path(git_root).join(@path.Path(raw_dir)).to_string()
          let common_file = join_path(resolved_gitdir, "commondir")
          let common_dir = if @fs.exists(common_file) {
            let relative = @fs.read_file(common_file).text().trim().to_owned()
            @path.Path(resolved_gitdir).join(@path.Path(relative)).to_string()
          } else {
            resolved_gitdir
          }
          copy_optional_regular_file(
            join_path(join_path(common_dir, "info"), "exclude"),
            join_path(join_path(dst_git_dir, "info"), "exclude"),
          )
        }
      }
    }
    _ => ()
  }
}

///|
async fn package_snapshot(
  tree : ScannedTree,
  work_root : String,
  timeout_ms : Int32,
) -> Result[Bytes, String] {
  try {
    let source_root = join_path(work_root, "source")
    @fs.mkdir(source_root, recursive=true, allow_exist=true)
    let dst_git = join_path(source_root, ".git")
    // Stop ancestor Git ignore traversal at source_root while preserving real
    // enclosing Git root relative path and ancestor ignore rules.
    @fs.mkdir(dst_git, recursive=true, allow_exist=true)
    let (git_root_opt, rel_segments) = find_git_ancestors(tree.root_real)
    let module_dir = match git_root_opt {
      Some(git_root) => {
        copy_git_info_exclude(git_root, dst_git)
        let mut cur_real = git_root
        let mut cur_dst = source_root
        for seg in rel_segments {
          for ignore_name in [".gitignore", ".ignore", ".moonignore"] {
            copy_optional_regular_file(
              join_path(cur_real, ignore_name),
              join_path(cur_dst, ignore_name),
            )
          }
          cur_real = join_path(cur_real, seg)
          cur_dst = join_path(cur_dst, seg)
          @fs.mkdir(cur_dst, recursive=true, allow_exist=true)
        }
        cur_dst
      }
      None => source_root
    }
    write_tree_snapshot(tree, module_dir)
    let build = join_path(work_root, "build")
    let tmp = join_path(work_root, "tmp")
    @fs.mkdir(tmp)
    let (extra_env, inherit_env) = isolated_workspace_env(Map([
      ("TEMP", tmp), ("TMP", tmp), ("TMPDIR", tmp),
    ]))
    let (code, stdout, stderr) = @async.with_timeout(timeout_ms, async fn() {
      @process.collect_output(
        "moon",
        ["package", "--target-dir", build],
        cwd=module_dir,
        extra_env~,
        inherit_env~,
        no_console_window=true,
      )
    })
    if code != 0 {
      let out = stdout.text() catch { _ => "" }
      let err = stderr.text() catch { _ => "" }
      if @async.platform is Windows &&
        (windows_build_path_failure(err, build) || windows_build_path_failure(out, build)) {
        return Err(windows_build_path_message)
      }
      return Err(
        "moon package failed (exit " + code.to_string() + "):\n" + out + err,
      )
    }
    let publish = join_path(build, "publish")
    let archives = @fs.readdir(publish).filter(name => name.has_suffix(".zip"))
    if archives.length() != 1 {
      return Err(
        "moon package did not produce exactly one ZIP under build/publish",
      )
    }
    Ok(@fs.read_file(join_path(publish, archives[0])).binary())
  } catch {
    e => Err("could not package isolated source snapshot: " + e.to_string())
  }
}

///|
async fn publish_pack_files(stage : String, out_dir : String) -> Result[Unit, String] {
  let lock = join_path(out_dir, ".mpt-publish")
  @fs.mkdir(lock, permission=0o700) catch {
    e => return Err("could not acquire publication directory '" + lock + "': " + e.to_string())
  }
  let files = ["packed.zip", "report.md", "report.json"]
  let backups : Array[String] = []
  let installed : Array[String] = []
  try {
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
async fn export_pack_outputs(
  out_dir : String,
  packed : Bytes,
  report : @core.DiagnosisReport,
) -> Result[Unit, String] {
  let stage = fresh_work_root(out_dir, "mpt-p-") catch {
    e => return Err("could not stage pack outputs: " + e.to_string())
  }
  let result = try {
    @fs.write_file(
      join_path(stage, "packed.zip"),
      packed,
      create_mode=CreateNew,
    )
    match write_report_outputs(stage, report, pack_gate=true) {
      Err(e) => Err(e)
      Ok(_) => publish_pack_files(stage, out_dir)
    }
  } catch {
    e => Err("could not publish pack outputs: " + e.to_string())
  }
  safe_rmdir(stage)
  result
}

///|
pub async fn run_check_pack(
  cfg : RunConfig,
  guided? : Bool = false,
) -> Result[@core.DiagnosisReport, (Int32, String)] {
  if validate_consumer_targets(cfg, require_verified=true) is Err(e) {
    return Err((2, e))
  }
  let tree = match scan_source_tree(cfg.tree_path) {
    Ok(tree) => tree
    Err(e) => return Err((2, e))
  }
  if !tree.unsafe_paths.is_empty() {
    return Err((15, "unsafe path in source tree: " + tree.unsafe_paths[0]))
  }
  if !tree.files.contains("moon.mod") && !tree.files.contains("moon.mod.json") {
    return Err((2, "check-pack requires --tree to be a MoonBit module root"))
  }
  let (out_dir, work_parent, consumer) = try {
    let out = resolve_output_dir(@path.Path(cfg.out_dir).resolve()).to_string()
    let work = match cfg.work_dir {
      Some(dir) => resolve_output_dir(@path.Path(dir).resolve()).to_string()
      None => out
    }
    (out, work, @fs.realpath(cfg.consumer_path))
  } catch {
    e =>
      return Err(
        (2, "could not resolve check-pack directories: " + e.to_string()),
      )
  }
  let out_dir = strip_win_extended_prefix(out_dir)
  let work_parent = strip_win_extended_prefix(work_parent)
  for source in [tree.root_real, consumer] {
    let source = strip_win_extended_prefix(source)
    if @core.is_safe_tree_target(source, out_dir) ||
      @core.is_safe_tree_target(source, work_parent) {
      return Err(
        (
          2, "check-pack requires --out and --work-dir outside --tree and --consumer",
        ),
      )
    }
  }
  let work_root = if cfg.work_dir is Some(_) {
    fresh_work_root(work_parent, "mpt-p-") catch {
      e => return Err((2, "could not create isolated pack workspace: " + e.to_string()))
    }
  } else {
    let candidate = match create_work_root(None, out_dir, "mpt-p") {
      Ok(root) => root
      Err(e) => return Err((2, "could not create isolated pack workspace: " + e))
    }
    let source = strip_win_extended_prefix(tree.root_real)
    let consumer_root = strip_win_extended_prefix(consumer)
    if @core.is_safe_tree_target(source, candidate) ||
      @core.is_safe_tree_target(consumer_root, candidate) {
      safe_rmdir(candidate)
      fresh_work_root(out_dir, "mpt-p-") catch {
        e => return Err((2, "could not create isolated pack workspace: " + e.to_string()))
      }
    } else {
      candidate
    }
  }
  let result = check_packed_snapshot(cfg, tree, consumer, work_root, out_dir, guided~)
  if !cfg.keep_work {
    safe_rmdir(work_root)
  }
  result
}

///|
async fn check_packed_snapshot(
  cfg : RunConfig,
  tree : ScannedTree,
  consumer : String,
  work_root : String,
  out_dir : String,
  guided~ : Bool,
) -> Result[@core.DiagnosisReport, (Int32, String)] {
  let bytes = match package_snapshot(tree, work_root, cfg.timeout_ms) {
    Ok(bytes) => bytes
    Err(e) => return Err((2, e))
  }
  let zip = match @core.inspect_zip_bytes(bytes) {
    Ok(zip) => zip
    Err(e) => return Err((2, e))
  }
  if !zip.unsafe_paths.is_empty() {
    return Err((15, "unsafe path in packaged ZIP: " + zip.unsafe_paths[0]))
  }
  let cfg = {
    ..cfg,
    zip_path: join_path(out_dir, "packed.zip"),
    tree_path: strip_win_extended_prefix(tree.root_real),
    consumer_path: strip_win_extended_prefix(consumer),
    out_dir,
  }
  match diagnose_archive(cfg, bytes, zip, tree, guided~, pack_work_root=work_root) {
    Err(e) => Err((2, e))
    Ok(report) =>
      match export_pack_outputs(out_dir, bytes, report) {
        Err(e) => Err((2, e))
        Ok(_) => Ok(report)
      }
  }
}
