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
async fn pack_work_root(parent : String) -> String {
  @fs.mkdir(parent, recursive=true, allow_exist=true)
  let prefix = "moonpacktrace-pack-" + @env.now().to_string() + "-"
  for index = 0; index < 32; index = index + 1 {
    let candidate = join_path(parent, prefix + index.to_string())
    @fs.mkdir(candidate, permission=0o700) catch {
      e => if @fs.exists(candidate) { continue } else { raise e }
    }
    return candidate
  }
  fail("could not allocate a fresh pack workspace")
}

///|
async fn package_snapshot(
  tree : ScannedTree,
  work_root : String,
  timeout_ms : Int32,
) -> Result[Bytes, String] {
  try {
    let source = join_path(work_root, "source")
    @fs.mkdir(source)
    // The packager inspects parent Git ignore rules up to the nearest .git.
    @fs.mkdir(join_path(source, ".git"))
    for path, bytes in tree.files {
      let file = @path.Path(join_path(source, path))
      @fs.mkdir(file.dirname().to_string(), recursive=true, allow_exist=true)
      @fs.write_file(file.to_string(), bytes, create_mode=CreateNew)
    }
    let build = join_path(work_root, "build")
    let tmp = join_path(work_root, "tmp")
    @fs.mkdir(tmp)
    let (code, stdout, stderr) = @async.with_timeout(timeout_ms, async fn() {
      @process.collect_output(
        "moon",
        ["package", "--target-dir", build],
        cwd=source,
        extra_env=Map([
          ("TEMP", tmp), ("TMP", tmp), ("TMPDIR", tmp),
          ("MOON_WORK", "off"), ("MOON_NO_WORKSPACE", "1"),
        ]),
        inherit_env=true,
        no_console_window=true,
      )
    })
    if code != 0 {
      let out = stdout.text() catch { _ => "" }
      let err = stderr.text() catch { _ => "" }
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
async fn export_pack_outputs(
  out_dir : String,
  packed : Bytes,
  report : @core.DiagnosisReport,
) -> Result[Unit, String] {
  let stage = pack_work_root(out_dir) catch {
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
      Ok(_) => {
        // Stage in the output directory so each rename stays on the same volume.
        for file in ["packed.zip", "report.md", "report.json"] {
          @fs.rename(join_path(stage, file), join_path(out_dir, file))
        }
        Ok(())
      }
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
  let work_root = pack_work_root(work_parent) catch {
    e =>
      return Err(
        (2, "could not create isolated pack workspace: " + e.to_string()),
      )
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
    work_dir: Some(work_root),
  }
  match diagnose_archive(cfg, bytes, zip, tree, guided~) {
    Err(e) => Err((2, e))
    Ok(report) =>
      match export_pack_outputs(out_dir, bytes, report) {
        Err(e) => Err((2, e))
        Ok(_) => Ok(report)
      }
  }
}
