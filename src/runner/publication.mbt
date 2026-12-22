///|
fn replay_command(path : String) -> String {
  let escaped = match @async.platform {
    Windows => path.replace_all(old="'", new="''") // PowerShell
    _ => path.replace_all(old="'", new="'\\''") // POSIX shell
  }
  "moonpacktrace replay --report '" + escaped + "'"
}

///|
let mixed_output_error : String = "diagnose output already contains packed.zip; choose a separate --out directory"

///|
// Check the actual files, including inputs reached through a directory alias.
// Repeat under the publication lock before backing up any old reports.
async fn check_diagnosis_outputs(out_dir : String, zip_path : String) -> Unit {
  if @fs.exists(join_path(out_dir, "packed.zip")) {
    fail(mixed_output_error)
  }
  let input = @fs.realpath(zip_path)
  for name in ["report.json", "report.md"] {
    let dst = join_path(out_dir, name)
    if !@fs.exists(dst) {
      continue
    }
    let resolved = @fs.realpath(dst)
    if resolved == input ||
      (@async.platform is Windows && resolved.to_lower() == input.to_lower()) {
      fail(
        "--zip conflicts with output " +
        name +
        "; choose a separate --out directory",
      )
    }
  }
}

///|
// Windows can briefly retain a directory entry after a successful rename or
// unlink. Retry only cleanup operations on entries we own, never acquisition,
// installation or rollback. A persistent error must still reach the caller.
async fn retry_publication_cleanup(op : async () -> Unit) -> Unit {
  for attempt = 0; ; attempt = attempt + 1 {
    op() catch {
      e => {
        if !(@async.platform is Windows) || attempt >= 5 {
          raise e
        }
        @async.sleep(10 * (attempt + 1))
        continue
      }
    }
    return
  }
}

///|
async fn publish_files(
  stage : String,
  out_dir : String,
  files : Array[String],
  input_zip? : String,
) -> Result[Unit, String] {
  let lock = join_path(out_dir, ".mpt-publish")
  @fs.mkdir(lock, permission=0o700) catch {
    e =>
      return Err(
        "could not acquire publication directory '" +
        lock +
        "': " +
        e.to_string(),
      )
  }
  let backups : Array[String] = []
  let installed : Array[String] = []
  try {
    // Test under the publication lock, before moving any existing reports.
    if input_zip is Some(path) {
      check_diagnosis_outputs(out_dir, path)
    }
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
          return Err(
            "publication failed: " +
            publish_error.to_string() +
            "; restore failed: " +
            restore_error.to_string() +
            "; inspect " +
            lock,
          )
      }
      retry_publication_cleanup(() => @fs.rmdir(lock)) catch {
        e =>
          return Err(
            "publication failed: " +
            publish_error.to_string() +
            "; could not release " +
            lock +
            ": " +
            e.to_string(),
          )
      }
      return Err("publication failed: " + publish_error.to_string())
    }
  }
  // Drop only our recorded backups. Never recursively remove an unknown
  // entry that appeared in the shared lock directory.
  try {
    for file in backups {
      retry_publication_cleanup(() => @fs.remove(join_path(lock, file)))
    }
    retry_publication_cleanup(() => @fs.rmdir(lock))
  } catch {
    e =>
      return Err(
        "outputs published, but could not remove " + lock + ": " + e.to_string(),
      )
  }
  Ok(())
}

///|
async fn write_report_outputs(
  out_dir : String,
  report : @core.DiagnosisReport,
  packed? : Bytes,
) -> Result[Unit, String] {
  if out_dir.is_empty() {
    return Ok(())
  }
  let stage = fresh_work_root(out_dir, "mpt-p-") catch {
    e =>
      return Err(
        "failed to stage outputs in '" + out_dir + "': " + e.to_string(),
      )
  }
  defer @async.protect_from_cancel(() => safe_rmdir(stage))
  let files : Array[String] = []
  let argv = if report.targets.any(t => {
      t.status == @core.TargetStatus::Recovered
    }) {
    Some([
      "moonpacktrace",
      "replay",
      "--report",
      join_path(out_dir, "report.json"),
    ])
  } else {
    None
  }
  let json = report.to_json_value(replay_argv?=argv, packed=packed is Some(_))
  let markdown = report.render_markdown()
  let markdown = if packed is Some(bytes) {
    @fs.write_file(join_path(stage, "packed.zip"), bytes, create_mode=CreateNew) catch {
      e => return Err("failed to write packed.zip: " + e.to_string())
    }
    files.push("packed.zip")
    let (code, status) = report.pack_gate_result()
    "**Pack gate:** " +
    status +
    " (exit " +
    code.to_string() +
    ")\n\n" +
    markdown
  } else {
    markdown
  }
  let json_path = join_path(stage, "report.json")
  @fs.write_file(
    json_path,
    json.stringify(indent=2) + "\n",
    create_mode=CreateNew,
  ) catch {
    e => return Err("failed to write report.json: " + e.to_string())
  }
  let md_path = join_path(stage, "report.md")
  @fs.write_file(md_path, markdown, create_mode=CreateNew) catch {
    e => return Err("failed to write report.md: " + e.to_string())
  }
  files.push("report.md")
  files.push("report.json")
  // Finish the short replacement/rollback sequence even if the caller cancels.
  @async.protect_from_cancel(() => {
    let input_zip = if packed is None { Some(report.zip_path) } else { None }
    publish_files(stage, out_dir, files, input_zip?)
  })
}
