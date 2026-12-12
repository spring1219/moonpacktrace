///|
#derive(Debug, Eq)
pub(all) struct ConsumerTreeEvidence {
  sha256 : String
  files : Map[String, String]
  directories : Array[String]
  executable_files : Array[String]
  binds_executables : Bool
}

///|
fn consumer_tree_digest(
  files : Map[String, String],
  directories : Array[String],
  executable_files : Array[String],
) -> String {
  let dirs = directories.copy()
  sort_strings_lex(dirs)
  let paths : Array[String] = []
  for path, _ in files {
    paths.push(path)
  }
  sort_strings_lex(paths)
  let execs = executable_files.copy()
  sort_strings_lex(execs)
  let records = StringBuilder()
  for path in dirs {
    records.write_string("D\u{0000}" + path + "\n")
  }
  for path in paths {
    records.write_string("F\u{0000}" + path + "\u{0000}" + files[path] + "\n")
  }
  for path in execs {
    records.write_string("X\u{0000}" + path + "\n")
  }
  sha256_hex(@utf8.encode(records.to_string()[:]))
}

///|
pub fn ConsumerTreeEvidence::from_bytes(
  snapshot : Map[String, Bytes],
  directories : Map[String, Bool],
  executable_files? : Map[String, Bool],
) -> ConsumerTreeEvidence {
  let paths : Array[String] = []
  for path, _ in snapshot {
    paths.push(path)
  }
  sort_strings_lex(paths)
  let dirs : Array[String] = []
  for path, _ in directories {
    dirs.push(path)
  }
  sort_strings_lex(dirs)
  let files : Map[String, String] = Map([])
  for path in paths {
    files[path] = sha256_hex(snapshot[path])
  }
  let execs : Array[String] = []
  for path in paths {
    if executable_files is Some(modes) && modes.contains(path) {
      execs.push(path)
    }
  }
  {
    sha256: consumer_tree_digest(files, dirs, execs),
    files,
    directories: dirs,
    executable_files: execs,
    binds_executables: executable_files is Some(_),
  }
}

///|
fn is_sha256(text : String) -> Bool {
  text.length() == 64 &&
  text.to_array().all(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))
}

///|
fn evidence_path_valid(path : String) -> Bool {
  normalize_rel_path(path) is Ok(normalized) &&
  normalized == path &&
  !is_noise_path(path)
}

///|
fn ConsumerTreeEvidence::files_json(self : ConsumerTreeEvidence) -> Json {
  let files : Map[String, Json] = Map([])
  for path, sha in self.files {
    files[path] = Json::string(sha)
  }
  Json::object(files)
}

///|
fn parse_consumer_tree_evidence(
  fields : Map[String, Json],
) -> Result[ConsumerTreeEvidence, String] {
  guard fields.get("consumer_tree_sha256") is Some(String(sha)) &&
    fields.get("consumer_tree_files") is Some(Object(digests)) else {
    return Err("invalid consumer_tree evidence")
  }
  let files : Map[String, String] = Map([])
  for path, value in digests {
    guard value is String(digest) &&
      evidence_path_valid(path) &&
      is_sha256(digest) else {
      return Err("invalid consumer_tree file evidence")
    }
    files[path] = digest
  }
  let directories = match req_str_array(fields, "consumer_tree_directories") {
    Ok(paths) => paths
    Err(e) => return Err(e)
  }
  let seen : Map[String, Bool] = Map([])
  for path in directories {
    if !evidence_path_valid(path) || files.contains(path) || seen.contains(path) {
      return Err("invalid consumer_tree directory evidence")
    }
    seen[path] = true
  }
  let executable_files = if fields.contains("consumer_tree_executables") {
    match req_str_array(fields, "consumer_tree_executables") {
      Ok(paths) => paths
      Err(e) => return Err(e)
    }
  } else {
    []
  }
  let seen_exec : Map[String, Bool] = Map([])
  for path in executable_files {
    if !evidence_path_valid(path) ||
      !files.contains(path) ||
      seen_exec.contains(path) {
      return Err("invalid consumer_tree executable evidence")
    }
    seen_exec[path] = true
  }
  if sha != consumer_tree_digest(files, directories, executable_files) {
    return Err("consumer_tree evidence SHA-256 mismatch")
  }
  Ok({
    sha256: sha,
    files,
    directories,
    executable_files,
    binds_executables: fields.contains("consumer_tree_executables"),
  })
}
