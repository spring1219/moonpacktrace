///|
pub(all) struct ZipSnapshot {
  entries : Map[String, Bytes]
  unsafe_paths : Array[String]
  sha256 : String
}

///|
#derive(Debug, Eq)
pub(all) struct DiffReport {
  missing_candidates : Array[String]
  content_drifted_paths : Array[String]
  identical_paths : Array[String]
  excluded_noise_paths : Array[String]
  rejected_unsafe_paths : Array[String]
  zip_only_paths : Array[String]
}

///|
// bobzhang/zip 0.1.4 stores members in a last-write-wins map. Read the
// same classic ZIP footer as the decoder to detect entries it collapsed.
fn zip_entry_count(bytes : Bytes) -> Int32? {
  let start = (bytes.length() - 65557).max(0)
  for i = bytes.length() - 22; i >= start; i = i - 1 {
    if bytes[i:]
      is [
        0x50,
        0x4b,
        0x05,
        0x06,
        u32le(_),
        u16le(_),
        u16le(count),
        u32le(_),
        u32le(_),
        u16le(comment_len),
        .. rest,
      ] &&
      comment_len.reinterpret_as_int() == rest.length() {
      return Some(count.reinterpret_as_int())
    }
  }
  None
}

///|
pub fn inspect_zip_bytes(
  zip_bytes : Bytes,
  expected_sha256? : String,
) -> Result[ZipSnapshot, String] {
  let sha256 = sha256_hex(zip_bytes)
  if expected_sha256 is Some(expected) && expected != sha256 {
    return Err(
      "original ZIP SHA-256 mismatch (expected " +
      expected +
      ", got " +
      sha256 +
      ")",
    )
  }
  let archive = @zip.Archive::of_bytes(zip_bytes) catch {
    e => return Err("failed to decode zip archive: " + e.to_string())
  }
  let members = archive.to_array()
  if members.is_empty() {
    return Err("ZIP archive has no entries")
  }
  let entries : Map[String, Bytes] = Map([])
  let unsafe_paths : Array[String] = []
  if zip_entry_count(zip_bytes) != Some(members.length()) {
    unsafe_paths.push("zip: duplicate member names in central directory")
  }
  // A package is portable between targets. Do not let a second entry
  // overwrite the first on a case-insensitive consumer filesystem.
  let seen : Map[String, String] = Map([])
  for m in members {
    let raw = m.path().to_string()
    let norm = match normalize_rel_path(raw) {
      Err(reason) => {
        unsafe_paths.push("zip:" + raw + " (" + reason + ")")
        continue
      }
      Ok(path) => path
    }
    let key = archive_path_key(norm)
    if seen.get(key) is Some(first) {
      unsafe_paths.push(
        "zip:" +
        raw +
        " (duplicate or normalized-path collision with " +
        first +
        ")",
      )
      continue
    }
    seen[key] = raw
    if (m.mode().to_int() & 0o170000) == 0o120000 {
      unsafe_paths.push("zip:" + raw + " (symbolic link)")
      continue
    }
    if m.kind() is @member.MemberKind::File(f) {
      let content = f.to_bytes() catch {
        e =>
          return Err(
            "failed to extract zip entry '" + norm + "': " + e.to_string(),
          )
      }
      entries[norm] = content
    }
  }
  sort_strings_lex(unsafe_paths)
  Ok({ entries, unsafe_paths, sha256, })
}

///|
pub fn extract_manifest_from_zip(
  zip : ZipSnapshot,
) -> Result[ModManifest, String] {
  module_manifest(zip.entries, "zip archive")
}

///|
fn module_manifest(
  files : Map[String, Bytes],
  origin : String,
) -> Result[ModManifest, String] {
  let bytes = match files.get("moon.mod") {
    Some(bytes) => bytes
    None =>
      match files.get("moon.mod.json") {
        Some(bytes) => bytes
        None => return Err(origin + " missing moon.mod and moon.mod.json")
      }
  }
  parse_moon_mod(@utf8.decode_lossy(bytes[:]))
}

///|
pub fn verify_source_identity(
  files : Map[String, Bytes],
  original : ModManifest,
) -> Result[Unit, String] {
  match module_manifest(files, "source tree") {
    Err(e) => Err("cannot verify source module: " + e)
    Ok(tree) if tree.name != original.name || tree.version != original.version =>
      Err(
        "source tree " +
        tree.name +
        "@" +
        tree.version +
        " differs from ZIP " +
        original.name +
        "@" +
        original.version +
        ". Supply the matching source tree",
      )
    Ok(_) => Ok(())
  }
}

///|
fn dedup_sorted(items : Array[String]) -> Array[String] {
  let sorted = items.copy()
  sort_strings_lex(sorted)
  let out : Array[String] = []
  for item in sorted {
    if out.is_empty() || out[out.length() - 1] != item {
      out.push(item)
    }
  }
  out
}

///|
pub fn compute_tree_diff(
  zip : ZipSnapshot,
  tree_files : Map[String, Bytes],
  tree_noise : Array[String],
  tree_unsafe : Array[String],
) -> DiffReport {
  let missing_candidates : Array[String] = []
  let content_drifted_paths : Array[String] = []
  let identical_paths : Array[String] = []
  let zip_only_paths : Array[String] = []
  let tree_keys : Array[String] = []
  for k, _ in tree_files {
    tree_keys.push(k)
  }
  sort_strings_lex(tree_keys)
  for path in tree_keys {
    let tbytes = tree_files[path]
    match zip.entries.get(path) {
      None => missing_candidates.push(path)
      Some(zbytes) =>
        if zbytes == tbytes {
          identical_paths.push(path)
        } else {
          content_drifted_paths.push(path)
        }
    }
  }
  for k, _ in zip.entries {
    if !tree_files.contains(k) {
      zip_only_paths.push(k)
    }
  }
  sort_strings_lex(zip_only_paths)
  let all_unsafe : Array[String] = []
  for u in zip.unsafe_paths {
    all_unsafe.push(u)
  }
  for u in tree_unsafe {
    all_unsafe.push(u)
  }
  {
    missing_candidates,
    content_drifted_paths,
    identical_paths,
    excluded_noise_paths: dedup_sorted(tree_noise),
    rejected_unsafe_paths: dedup_sorted(all_unsafe),
    zip_only_paths,
  }
}

///|
/// Keeps checked original entries and reuses their STORE members across trials.
pub struct ZipPatcher {
  priv original : ZipSnapshot
  priv stored : Map[String, @member.Member]
  priv original_paths : Array[String]
  priv original_keys : Map[String, Bool]
}

///|
pub fn ZipPatcher::new(original : ZipSnapshot) -> ZipPatcher {
  { original, stored: Map([]), original_paths: [], original_keys: Map([]), }
}

///|
fn stored_member(path : String, data : Bytes) -> Result[@member.Member, String] {
  let file = @file.File::stored_of_bytes(data, 0, data.length()) catch {
    e => return Err("failed to store '" + path + "': " + e.to_string())
  }
  let entry = @member.Member::make(
    @fpath.Fpath(path),
    @member.MemberKind::File(file),
    mtime=@member.dos_epoch,
  ) catch {
    e => return Err("failed to build entry '" + path + "': " + e.to_string())
  }
  Ok(entry)
}

///|
pub fn ZipPatcher::build(
  self : ZipPatcher,
  additions : Array[(String, Bytes)],
  replacements : Array[(String, Bytes)],
) -> Result[(Bytes, String), String] {
  if !self.original.unsafe_paths.is_empty() {
    return Err("original zip contains unsafe paths")
  }
  let changed : Map[String, Bytes] = Map([])
  // Delay the initial sort until the first failed baseline actually needs a patch.
  if self.original_paths.is_empty() {
    for path, _ in self.original.entries {
      self.original_paths.push(path)
      self.original_keys[archive_path_key(path)] = true
    }
    sort_strings_lex(self.original_paths)
  }
  let added_paths : Array[String] = []
  let added_keys : Map[String, Bool] = Map([])
  for pair in additions {
    let path = match normalize_rel_path(pair.0) {
      Ok(path) => path
      Err(e) => return Err("unsafe addition path '" + pair.0 + "': " + e)
    }
    if self.original.entries.contains(path) {
      return Err(
        "refusing to overwrite existing archive entry via additions: " + path,
      )
    }
    let key = archive_path_key(path)
    if self.original_keys.contains(key) || added_keys.contains(key) {
      return Err("duplicate or case-colliding addition: " + path)
    }
    added_keys[key] = true
    added_paths.push(path)
    changed[path] = pair.1
  }
  for pair in replacements {
    let path = match normalize_rel_path(pair.0) {
      Ok(path) => path
      Err(e) => return Err("unsafe replacement path '" + pair.0 + "': " + e)
    }
    if !self.original.entries.contains(path) {
      return Err("refusing to replace non-existent archive entry: " + path)
    }
    changed[path] = pair.1
  }
  sort_strings_lex(added_paths)
  let archive = @zip.Archive::empty()
  let mut original = 0
  let mut added = 0
  while original < self.original_paths.length() || added < added_paths.length() {
    let path = if added < added_paths.length() &&
      (
        original == self.original_paths.length() ||
        lex_compare(added_paths[added], self.original_paths[original]) < 0
      ) {
      added += 1
      added_paths[added - 1]
    } else {
      original += 1
      self.original_paths[original - 1]
    }
    let entry = match changed.get(path) {
      Some(bytes) => stored_member(path, bytes)
      None =>
        match self.stored.get(path) {
          Some(entry) => Ok(entry)
          None => {
            let result = stored_member(path, self.original.entries[path])
            if result is Ok(entry) {
              self.stored[path] = entry
            }
            result
          }
        }
    }
    match entry {
      Ok(entry) => archive.add(entry)
      Err(e) => return Err(e)
    }
  }
  let bytes = archive.to_bytes() catch {
    e => return Err("failed to encode patched zip: " + e.to_string())
  }
  Ok((bytes, sha256_hex(bytes)))
}

///|
pub fn build_patched_zip(
  orig_zip_bytes : Bytes,
  additions : Array[(String, Bytes)],
) -> Result[(Bytes, String), String] {
  build_patched_zip_with_replacements(orig_zip_bytes, additions, [])
}

///|
pub fn build_patched_zip_with_replacements(
  orig_zip_bytes : Bytes,
  additions : Array[(String, Bytes)],
  replacements : Array[(String, Bytes)],
) -> Result[(Bytes, String), String] {
  if additions.is_empty() && replacements.is_empty() {
    return Ok((orig_zip_bytes, sha256_hex(orig_zip_bytes)))
  }
  match inspect_zip_bytes(orig_zip_bytes) {
    Ok(snapshot) => ZipPatcher::new(snapshot).build(additions, replacements)
    Err(e) => Err(e)
  }
}

///|
pub fn build_zip_from_entries(
  entries : Array[(String, Bytes)],
) -> Result[(Bytes, String), String] {
  let out_archive = @zip.Archive::empty()
  for pair in entries {
    match stored_member(pair.0, pair.1) {
      Ok(entry) => out_archive.add(entry)
      Err(e) => return Err(e)
    }
  }
  let out_bytes = out_archive.to_bytes() catch {
    e => return Err("failed to encode zip: " + e.to_string())
  }
  Ok((out_bytes, sha256_hex(out_bytes)))
}
