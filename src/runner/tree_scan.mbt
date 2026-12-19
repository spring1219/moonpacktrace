///|
pub(all) struct ScannedTree {
  root_real : String
  files : Map[String, Bytes]
  directories : Map[String, Bool]
  executable_files : Map[String, Bool]
  noise_paths : Array[String]
  unsafe_paths : Array[String]
}

///|
fn ScannedTree::evidence(
  self : ScannedTree,
  bind_executables~ : Bool,
) -> @core.ConsumerTreeEvidence {
  let modes = if bind_executables { Some(self.executable_files) } else { None }
  @core.ConsumerTreeEvidence::from_bytes(
    self.files,
    self.directories,
    executable_files?=modes,
  )
}

///|

///|
pub async fn safe_rmdir(path : String) -> Unit {
  if (@fs.exists(path) catch { _ => false }) {
    @fs.rmdir(path, recursive=true, allow_missing=true) catch {
      _ => ()
    }
  }
}

///|
pub fn join_path(a : String, b : String) -> String {
  if a.is_empty() {
    return b
  }
  if b.is_empty() {
    return a
  }
  if a.has_suffix("/") || (@async.platform is Windows && a.has_suffix("\\")) {
    a + b
  } else {
    a + "/" + b
  }
}

///|
async fn scan_dir_rec(
  root_real : String,
  abs_dir : String,
  rel_prefix : String,
  files : Map[String, Bytes],
  directories : Map[String, Bool],
  executable_files : Map[String, Bool],
  noise_paths : Array[String],
  unsafe_paths : Array[String],
  visited_dirs : Map[String, Bool],
  for_package~ : Bool,
) -> Unit {
  let entries = @fs.readdir(abs_dir, include_hidden=true, sort=true) catch {
    e => {
      unsafe_paths.push(
        "tree:" + rel_prefix + " (readdir failed: " + e.to_string() + ")",
      )
      return
    }
  }
  for name in entries {
    if name == "." || name == ".." {
      continue
    }
    let rel = if rel_prefix.is_empty() { name } else { rel_prefix + "/" + name }
    let full = join_path(abs_dir, name)
    if @core.is_noise_segment(name) {
      noise_paths.push(rel)
      // Moon can package visible entries such as node_modules, Thumbs.db
      // and nested _build. Let Moon apply its own ignore files to those.
      if !for_package || name.has_prefix(".") || rel == "_build" {
        continue
      }
    }
    let norm = match @core.normalize_rel_path(rel) {
      Ok(p) => p
      Err(reason) => {
        unsafe_paths.push("tree:" + rel + " (" + reason + ")")
        continue
      }
    }
    // A normalized alias would change the file layout in a consumer copy
    // or a recovered ZIP. Never silently move a file into a subdirectory.
    if norm != rel {
      unsafe_paths.push("tree:" + rel + " (cannot preserve path in snapshot)")
      continue
    }
    if files.contains(norm) || directories.contains(norm) {
      unsafe_paths.push("tree:" + rel + " (normalized path collision)")
      continue
    }
    let kind_no_follow = @fs.kind(full, follow_symlink=false) catch {
      e => {
        unsafe_paths.push(
          "tree:" + norm + " (stat failed: " + e.to_string() + ")",
        )
        continue
      }
    }
    match kind_no_follow {
      @fs.FileKind::SymLink => {
        let resolved = @fs.realpath(full) catch {
          _ => {
            unsafe_paths.push(
              "tree:" + norm + " (broken or unresolvable symlink)",
            )
            continue
          }
        }
        if !@core.is_safe_tree_target(root_real, resolved) {
          unsafe_paths.push("tree:" + norm + " (symlink escapes tree root)")
          continue
        }
        let target_kind = @fs.kind(full, follow_symlink=true) catch {
          _ => {
            unsafe_paths.push("tree:" + norm + " (symlink target inaccessible)")
            continue
          }
        }
        match target_kind {
          @fs.FileKind::Directory =>
            if for_package {
              unsafe_paths.push(
                "tree:" +
                norm +
                " (directory symlink cannot be reproduced by check-pack)",
              )
            } else if visited_dirs.contains(resolved) {
              unsafe_paths.push("tree:" + norm + " (directory symlink cycle)")
            } else {
              visited_dirs[resolved] = true
              directories[norm] = true
              scan_dir_rec(
                root_real,
                full,
                norm,
                files,
                directories,
                executable_files,
                noise_paths,
                unsafe_paths,
                visited_dirs,
                for_package~,
              )
              visited_dirs.remove(resolved)
            }
          @fs.FileKind::Regular => {
            let data = @fs.read_file(full) catch {
              e => {
                unsafe_paths.push(
                  "tree:" + norm + " (read failed: " + e.to_string() + ")",
                )
                continue
              }
            }
            files[norm] = data.binary()
            if !(@async.platform is Windows) &&
              (@fs.can_execute(full) catch { _ => false }) {
              executable_files[norm] = true
            }
          }
          _ => ()
        }
      }
      @fs.FileKind::Directory => {
        let resolved = @fs.realpath(full) catch {
          _ => {
            unsafe_paths.push("tree:" + norm + " (dir realpath failed)")
            continue
          }
        }
        if !@core.is_safe_tree_target(root_real, resolved) {
          unsafe_paths.push("tree:" + norm + " (directory escapes tree root)")
          continue
        }
        if !visited_dirs.contains(resolved) {
          visited_dirs[resolved] = true
          directories[norm] = true
          scan_dir_rec(
            root_real,
            full,
            norm,
            files,
            directories,
            executable_files,
            noise_paths,
            unsafe_paths,
            visited_dirs,
            for_package~,
          )
          visited_dirs.remove(resolved)
        }
      }
      @fs.FileKind::Regular => {
        let resolved = @fs.realpath(full) catch {
          _ => {
            unsafe_paths.push("tree:" + norm + " (file realpath failed)")
            continue
          }
        }
        if !@core.is_safe_tree_target(root_real, resolved) {
          unsafe_paths.push("tree:" + norm + " (file escapes tree root)")
          continue
        }
        let data = @fs.read_file(full) catch {
          e => {
            unsafe_paths.push(
              "tree:" + norm + " (read failed: " + e.to_string() + ")",
            )
            continue
          }
        }
        files[norm] = data.binary()
        if !(@async.platform is Windows) &&
          (@fs.can_execute(full) catch { _ => false }) {
          executable_files[norm] = true
        }
      }
      _ => ()
    }
  }
}

///|
pub async fn scan_source_tree(tree_dir : String) -> Result[ScannedTree, String] {
  scan_tree(tree_dir, for_package=false)
}

///|
async fn scan_tree(
  tree_dir : String,
  for_package~ : Bool,
) -> Result[ScannedTree, String] {
  let root_real = @fs.realpath(tree_dir) catch {
    e =>
      return Err(
        "failed to resolve tree path '" + tree_dir + "': " + e.to_string(),
      )
  }
  let root_kind = @fs.kind(root_real, follow_symlink=true) catch {
    e => return Err("failed to inspect tree path: " + e.to_string())
  }
  if root_kind != @fs.FileKind::Directory {
    return Err("tree path is not a directory: " + tree_dir)
  }
  let files : Map[String, Bytes] = Map([])
  let directories : Map[String, Bool] = Map([])
  let executable_files : Map[String, Bool] = Map([])
  let noise_paths : Array[String] = []
  let unsafe_paths : Array[String] = []
  let visited_dirs : Map[String, Bool] = Map([])
  visited_dirs[root_real] = true
  scan_dir_rec(
    root_real,
    root_real,
    "",
    files,
    directories,
    executable_files,
    noise_paths,
    unsafe_paths,
    visited_dirs,
    for_package~,
  )
  @core.sort_strings_lex(noise_paths)
  @core.sort_strings_lex(unsafe_paths)
  Ok({
    root_real,
    files,
    directories,
    executable_files,
    noise_paths,
    unsafe_paths,
  })
}

///|
async fn has_workspace_manifest(path : String) -> Bool {
  let mut dir = @path.Path(@fs.realpath(path) catch { _ => return false })
  while true {
    if (try (
        @fs.kind(join_path(dir.to_string(), "moon.work"))
        is @fs.FileKind::Regular
      ) catch {
        _ => false
      }) {
      return true
    }
    let parent = dir.dirname()
    if parent == dir {
      return false
    }
    dir = parent
  }
  false
}

///|
async fn write_tree_snapshot(tree : ScannedTree, dst : String) -> Unit {
  @fs.mkdir(dst, recursive=true, allow_exist=true)
  for path, _ in tree.directories {
    @fs.mkdir(join_path(dst, path), recursive=true, allow_exist=true)
  }
  for path, bytes in tree.files {
    // Snapshots are disposable. Closing each file makes it available to the
    // consumer without forcing a disk flush for every file in every trial.
    let file = join_path(dst, path)
    // A normalized separator in a POSIX filename can introduce a new parent.
    if path.rev_find("/") is Some(i) {
      let parent = path[:i].to_owned()
      if !tree.directories.contains(parent) {
        @fs.mkdir(join_path(dst, parent), recursive=true, allow_exist=true)
      }
    }
    @fs.write_file(file, bytes, create_mode=CreateNew, sync=NoSync)
    if !(@async.platform is Windows) && tree.executable_files.contains(path) {
      @fs.chmod(file, 0o755)
    }
  }
}

///|
async fn read_consumer_tree(
  path : String,
) -> Result[ScannedTree, (Int32, String)] {
  let snapshot = match scan_source_tree(path) {
    Ok(tree) => tree
    Err(e) => return Err((2, e))
  }
  if !snapshot.unsafe_paths.is_empty() {
    return Err((15, "unsafe consumer input: " + snapshot.unsafe_paths[0]))
  }
  Ok(snapshot)
}
