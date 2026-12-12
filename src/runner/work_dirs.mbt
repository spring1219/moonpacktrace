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
fn strip_win_extended_prefix(p : String) -> String {
  let chars = p.to_array()
  if chars.length() >= 4 &&
    chars[0] == '\\' &&
    chars[1] == '\\' &&
    chars[2] == '?' &&
    chars[3] == '\\' {
    let sb = StringBuilder()
    for i = 4; i < chars.length(); i = i + 1 {
      sb.write_char(chars[i])
    }
    sb.to_string()
  } else {
    p
  }
}

///|
async fn create_work_root(
  work_dir : String?,
  fallback_parent : String,
  prefix : String,
) -> Result[String, String] {
  let raw_dir = match work_dir {
    Some(w) =>
      fresh_work_root(w, prefix) catch {
        e =>
          return Err(
            "failed to create work dir in '" + w + "': " + e.to_string(),
          )
      }
    None =>
      @fs.tmpdir(prefix~) catch {
        primary_error => {
          let base = if !fallback_parent.is_empty() {
            fallback_parent
          } else {
            "."
          }
          let parent = join_path(base, ".mpt_work")
          fresh_work_root(parent, prefix) catch {
            fallback_error =>
              return Err(
                "failed to create system temporary work dir: " +
                primary_error.to_string() +
                "\nfailed to create fallback work dir '" +
                parent +
                "': " +
                fallback_error.to_string(),
              )
          }
        }
      }
  }
  let resolved = @fs.realpath(raw_dir) catch { _ => raw_dir }
  Ok(strip_win_extended_prefix(resolved))
}

///|
async fn resolve_run_dirs(
  cfg : RunConfig,
  tree : ScannedTree,
  command : String,
) -> Result[(String, String, String), (Int32, String)] {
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
        (2, "could not resolve " + command + " directories: " + e.to_string()),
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
          2,
          command +
          " requires --out and --work-dir outside --tree and --consumer",
        ),
      )
    }
  }
  Ok((out_dir, work_parent, consumer))
}
