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
pub fn inspect_zip_bytes(zip_bytes : Bytes) -> Result[ZipSnapshot, String] {
  let sha256 = sha256_hex(zip_bytes)
  let archive = @zip.Archive::of_bytes(zip_bytes) catch {
    e => return Err("failed to decode zip archive: " + e.to_string())
  }
  let entries : Map[String, Bytes] = Map([])
  let unsafe_paths : Array[String] = []
  for m in archive.to_array() {
    let raw = m.path().to_string()
    if m.is_dir() {
      match normalize_rel_path(raw) {
        Ok(_) => ()
        Err(reason) => unsafe_paths.push("zip:" + raw + " (" + reason + ")")
      }
      continue
    }
    match normalize_rel_path(raw) {
      Err(reason) => unsafe_paths.push("zip:" + raw + " (" + reason + ")")
      Ok(norm) =>
        match m.kind() {
          @member.MemberKind::File(f) => {
            if entries.contains(norm) {
              unsafe_paths.push(
                "zip:" +
                raw +
                " (duplicate or normalized-path collision -> " +
                norm +
                ")",
              )
              continue
            }
            let content = f.to_bytes() catch {
              e =>
                return Err(
                  "failed to extract zip entry '" +
                  norm +
                  "': " +
                  e.to_string(),
                )
            }
            entries[norm] = content
          }
          @member.MemberKind::Dir => ()
        }
    }
  }
  sort_strings_lex(unsafe_paths)
  Ok({ entries, unsafe_paths, sha256 })
}

///|
pub fn extract_manifest_from_zip(
  zip : ZipSnapshot,
) -> Result[ModManifest, String] {
  match zip.entries.get("moon.mod") {
    Some(bytes) => {
      let text = @utf8.decode_lossy(bytes[:])
      parse_moon_mod(text)
    }
    None =>
      match zip.entries.get("moon.mod.json") {
        Some(bytes) => {
          let text = @utf8.decode_lossy(bytes[:])
          parse_moon_mod(text)
        }
        None => Err("zip archive missing moon.mod and moon.mod.json")
      }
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
        if sha256_hex(zbytes) == sha256_hex(tbytes) {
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
pub fn build_patched_zip(
  orig_zip_bytes : Bytes,
  additions : Array[(String, Bytes)],
) -> Result[(Bytes, String), String] {
  if additions.is_empty() {
    return Ok((orig_zip_bytes, sha256_hex(orig_zip_bytes)))
  }
  let orig = match inspect_zip_bytes(orig_zip_bytes) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  if !orig.unsafe_paths.is_empty() {
    return Err("original zip contains unsafe paths")
  }
  let combined : Map[String, Bytes] = Map([])
  for k, v in orig.entries {
    combined[k] = v
  }
  for pair in additions {
    let norm = match normalize_rel_path(pair.0) {
      Ok(p) => p
      Err(e) => return Err("unsafe addition path '" + pair.0 + "': " + e)
    }
    if orig.entries.contains(norm) {
      return Err(
        "refusing to overwrite existing archive entry (missing-only mode): " +
        norm,
      )
    }
    combined[norm] = pair.1
  }
  let keys : Array[String] = []
  for k, _ in combined {
    keys.push(k)
  }
  sort_strings_lex(keys)
  let out_archive = @zip.Archive::empty()
  for k in keys {
    let data = combined[k]
    let f = @file.File::stored_of_bytes(data, 0, data.length()) catch {
      e => return Err("failed to store '" + k + "': " + e.to_string())
    }
    let m = @member.Member::make(
      @fpath.Fpath(k),
      @member.MemberKind::File(f),
      mtime=@member.dos_epoch,
    ) catch {
      e => return Err("failed to build member '" + k + "': " + e.to_string())
    }
    out_archive.add(m)
  }
  let out_bytes = out_archive.to_bytes() catch {
    e => return Err("failed to encode patched zip: " + e.to_string())
  }
  Ok((out_bytes, sha256_hex(out_bytes)))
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
  let orig = match inspect_zip_bytes(orig_zip_bytes) {
    Ok(s) => s
    Err(e) => return Err(e)
  }
  if !orig.unsafe_paths.is_empty() {
    return Err("original zip contains unsafe paths")
  }
  let combined : Map[String, Bytes] = Map([])
  for k, v in orig.entries {
    combined[k] = v
  }
  for pair in additions {
    let norm = match normalize_rel_path(pair.0) {
      Ok(p) => p
      Err(e) => return Err("unsafe addition path '" + pair.0 + "': " + e)
    }
    if orig.entries.contains(norm) {
      return Err(
        "refusing to overwrite existing archive entry via additions: " + norm,
      )
    }
    combined[norm] = pair.1
  }
  for pair in replacements {
    let norm = match normalize_rel_path(pair.0) {
      Ok(p) => p
      Err(e) => return Err("unsafe replacement path '" + pair.0 + "': " + e)
    }
    if !orig.entries.contains(norm) {
      return Err(
        "refusing to replace non-existent archive entry: " + norm,
      )
    }
    combined[norm] = pair.1
  }
  let keys : Array[String] = []
  for k, _ in combined {
    keys.push(k)
  }
  sort_strings_lex(keys)
  let out_archive = @zip.Archive::empty()
  for k in keys {
    let data = combined[k]
    let f = @file.File::stored_of_bytes(data, 0, data.length()) catch {
      e => return Err("failed to store '" + k + "': " + e.to_string())
    }
    let m = @member.Member::make(
      @fpath.Fpath(k),
      @member.MemberKind::File(f),
      mtime=@member.dos_epoch,
    ) catch {
      e => return Err("failed to build member '" + k + "': " + e.to_string())
    }
    out_archive.add(m)
  }
  let out_bytes = out_archive.to_bytes() catch {
    e => return Err("failed to encode patched zip: " + e.to_string())
  }
  Ok((out_bytes, sha256_hex(out_bytes)))
}

///|
pub fn build_zip_from_entries(
  entries : Array[(String, Bytes)],
) -> Result[(Bytes, String), String] {
  let out_archive = @zip.Archive::empty()
  for pair in entries {
    let data = pair.1
    let f = @file.File::stored_of_bytes(data, 0, data.length()) catch {
      e => return Err("failed to store '" + pair.0 + "': " + e.to_string())
    }
    let m = @member.Member::make(
      @fpath.Fpath(pair.0),
      @member.MemberKind::File(f),
      mtime=@member.dos_epoch,
    ) catch {
      e => return Err("failed to build member '" + pair.0 + "': " + e.to_string())
    }
    out_archive.add(m)
  }
  let out_bytes = out_archive.to_bytes() catch {
    e => return Err("failed to encode zip: " + e.to_string())
  }
  Ok((out_bytes, sha256_hex(out_bytes)))
}
