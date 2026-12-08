///|
pub(all) struct ScannedTree {
  root_real : String
  files : Map[String, Bytes]
  noise_paths : Array[String]
  unsafe_paths : Array[String]
}

///|
///|
pub async fn safe_rmdir(path : String) -> Unit {
  if (@fs.exists(path) catch { _ => false }) {
    try @fs.rmdir(path, recursive=true, allow_missing=true) catch {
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
  if a.has_suffix("/") || a.has_suffix("\\") {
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
  noise_paths : Array[String],
  unsafe_paths : Array[String],
  visited_dirs : Map[String, Bool],
) -> Unit {
  let entries = @fs.readdir(abs_dir, include_hidden=true, sort=true) catch {
    e => {
      unsafe_paths.push("tree:" + rel_prefix + " (readdir failed: " + e.to_string() + ")")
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
      continue
    }
    let norm = match @core.normalize_rel_path(rel) {
      Ok(p) => p
      Err(reason) => {
        unsafe_paths.push("tree:" + rel + " (" + reason + ")")
        continue
      }
    }
    let kind_no_follow = @fs.kind(full, follow_symlink=false) catch {
      e => {
        unsafe_paths.push("tree:" + norm + " (stat failed: " + e.to_string() + ")")
        continue
      }
    }
    match kind_no_follow {
      @fs.FileKind::SymLink => {
        let resolved = @fs.realpath(full) catch {
          _ => {
            unsafe_paths.push("tree:" + norm + " (broken or unresolvable symlink)")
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
            if visited_dirs.contains(resolved) {
              unsafe_paths.push("tree:" + norm + " (directory symlink cycle)")
            } else {
              visited_dirs[resolved] = true
              scan_dir_rec(
                root_real,
                full,
                norm,
                files,
                noise_paths,
                unsafe_paths,
                visited_dirs,
              )
              visited_dirs.remove(resolved)
            }
          @fs.FileKind::Regular => {
            let data = @fs.read_file(full) catch {
              e => {
                unsafe_paths.push("tree:" + norm + " (read failed: " + e.to_string() + ")")
                continue
              }
            }
            files[norm] = data.binary()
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
          scan_dir_rec(
            root_real,
            full,
            norm,
            files,
            noise_paths,
            unsafe_paths,
            visited_dirs,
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
            unsafe_paths.push("tree:" + norm + " (read failed: " + e.to_string() + ")")
            continue
          }
        }
        files[norm] = data.binary()
      }
      _ => ()
    }
  }
}

///|
pub async fn scan_source_tree(tree_dir : String) -> Result[ScannedTree, String] {
  let root_real = @fs.realpath(tree_dir) catch {
    e => return Err("failed to resolve tree path '" + tree_dir + "': " + e.to_string())
  }
  let root_kind = @fs.kind(root_real, follow_symlink=true) catch {
    e => return Err("failed to inspect tree path: " + e.to_string())
  }
  if root_kind != @fs.FileKind::Directory {
    return Err("tree path is not a directory: " + tree_dir)
  }
  let files : Map[String, Bytes] = Map([])
  let noise_paths : Array[String] = []
  let unsafe_paths : Array[String] = []
  let visited_dirs : Map[String, Bool] = Map([])
  visited_dirs[root_real] = true
  scan_dir_rec(
    root_real,
    root_real,
    "",
    files,
    noise_paths,
    unsafe_paths,
    visited_dirs,
  )
  @core.sort_strings_lex(noise_paths)
  @core.sort_strings_lex(unsafe_paths)
  Ok({ root_real, files, noise_paths, unsafe_paths })
}

///|
async fn has_workspace_manifest(path : String) -> Bool {
  let mut dir = @path.Path(@fs.realpath(path) catch { _ => return false })
  while true {
    if (try @fs.kind(join_path(dir.to_string(), "moon.work")) is @fs.FileKind::Regular catch { _ => false }) {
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
pub async fn copy_dir_clean(src : String, dst : String) -> Result[Unit, String] {
  let root = @fs.realpath(src) catch {
    e => return Err("cannot resolve consumer root: " + e.to_string())
  }
  copy_dir_clean_rec(root, dst, root, Map([(root, true)]))
}

///|
async fn copy_dir_clean_rec(
  src : String,
  dst : String,
  root : String,
  ancestors : Map[String, Bool],
) -> Result[Unit, String] {
  @fs.mkdir(dst, recursive=true, allow_exist=true) catch {
    e => return Err("mkdir failed for '" + dst + "': " + e.to_string())
  }
  let entries = @fs.readdir(src, include_hidden=true, sort=true) catch {
    e => return Err("readdir failed for '" + src + "': " + e.to_string())
  }
  for name in entries {
    if name == "." || name == ".." || @core.is_noise_segment(name) {
      continue
    }
    let s = join_path(src, name)
    let d = join_path(dst, name)
    let resolved = @fs.realpath(s) catch {
      e => return Err("cannot resolve consumer input '" + s + "': " + e.to_string())
    }
    if !@core.is_safe_tree_target(root, resolved) {
      return Err("consumer entry escapes its root: " + s)
    }
    let k = @fs.kind(s, follow_symlink=true) catch {
      e => return Err("stat failed for '" + s + "': " + e.to_string())
    }
    match k {
      @fs.FileKind::Directory => {
        if ancestors.contains(resolved) {
          return Err("consumer directory symlink cycle: " + s)
        }
        ancestors[resolved] = true
        let copied = copy_dir_clean_rec(resolved, d, root, ancestors)
        ancestors.remove(resolved)
        if copied is Err(e) { return Err(e) }
      }
      @fs.FileKind::Regular => {
        let data = @fs.read_file(s) catch {
          e => return Err("read failed for '" + s + "': " + e.to_string())
        }
        @fs.write_file(d, data.binary(), create_mode=CreateOrTruncate) catch {
          e => return Err("write failed for '" + d + "': " + e.to_string())
        }
      }
      _ => ()
    }
  }
  Ok(())
}
