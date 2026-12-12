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
      @fs.rmdir(lock) catch {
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
  @fs.rmdir(lock, recursive=true) catch {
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
  let json = report.to_json_value()
  if json is Object(fields) &&
    report.targets.any(t => t.status == @core.TargetStatus::Recovered) {
    fields["replay_argv"] = Json::array([
      Json::string("moonpacktrace"),
      Json::string("replay"),
      Json::string("--report"),
      Json::string(join_path(out_dir, "report.json")),
    ])
  }
  let markdown = report.render_markdown()
  let markdown = if packed is Some(bytes) {
    @fs.write_file(join_path(stage, "packed.zip"), bytes, create_mode=CreateNew) catch {
      e => return Err("failed to write packed.zip: " + e.to_string())
    }
    files.push("packed.zip")
    let (code, status) = report.pack_gate_result()
    if json is Object(fields) {
      fields["pack_status"] = Json::string(status)
      fields["pack_exit_code"] = Json::number(code.to_double())
    }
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
