///|
#derive(Debug, Eq)
pub(all) struct ModManifest {
  name : String
  version : String
  imports : Array[(String, String)]
}

///|
pub fn validate_ident_segment(seg : String) -> Result[String, String] {
  if seg.is_empty() {
    return Err("empty identifier segment")
  }
  if seg == "." || seg == ".." || seg.has_prefix(".") {
    return Err("invalid dot segment: " + seg)
  }
  for c in seg.to_array() {
    let ok = (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '_' ||
      c == '-' ||
      c == '.'
    if !ok {
      return Err("invalid character in segment: " + seg)
    }
  }
  Ok(seg)
}

///|
pub fn validate_version_str(ver : String) -> Result[String, String] {
  if ver.is_empty() || ver == "." || ver == ".." || ver.has_prefix(".") {
    return Err("invalid version: " + ver)
  }
  if ver.contains("..") {
    return Err("invalid version containing '..': " + ver)
  }
  for c in ver.to_array() {
    let ok = (c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '.' ||
      c == '-' ||
      c == '+' ||
      c == '_'
    if !ok {
      return Err("invalid character in version: " + ver)
    }
  }
  Ok(ver)
}

///|
fn strip_line_comment(line : String) -> String {
  let chars = line.to_array()
  let sb = StringBuilder()
  let mut in_str = false
  let mut escaped = false
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if in_str {
      sb.write_char(c)
      if escaped {
        escaped = false
      } else if c == '\\' {
        escaped = true
      } else if c == '"' {
        in_str = false
      }
      i = i + 1
    } else if c == '"' {
      in_str = true
      sb.write_char(c)
      i = i + 1
    } else if c == '/' && i + 1 < chars.length() && chars[i + 1] == '/' {
      break
    } else {
      sb.write_char(c)
      i = i + 1
    }
  }
  sb.to_string()
}

///|
fn extract_first_quoted(s : String) -> String? {
  let chars = s.to_array()
  let mut i = 0
  while i < chars.length() && chars[i] != '"' {
    i = i + 1
  }
  if i >= chars.length() {
    return None
  }
  i = i + 1
  let sb = StringBuilder()
  while i < chars.length() && chars[i] != '"' {
    if chars[i] == '\\' && i + 1 < chars.length() {
      i = i + 1
    }
    sb.write_char(chars[i])
    i = i + 1
  }
  if i >= chars.length() {
    None
  } else {
    Some(sb.to_string())
  }
}

///|
fn extract_all_quoted(s : String) -> Array[String] {
  let out : Array[String] = []
  let chars = s.to_array()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '"' {
      i = i + 1
      let sb = StringBuilder()
      while i < chars.length() && chars[i] != '"' {
        if chars[i] == '\\' && i + 1 < chars.length() {
          i = i + 1
        }
        sb.write_char(chars[i])
        i = i + 1
      }
      if i < chars.length() {
        out.push(sb.to_string())
        i = i + 1
      }
    } else {
      i = i + 1
    }
  }
  out
}

///|
fn split_import_spec(spec : String) -> Result[(String, String), String] {
  let chars = spec.to_array()
  let mut at_pos = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '@' {
      at_pos = i
      break
    }
  }
  if at_pos <= 0 || at_pos + 1 >= chars.length() {
    return Err("invalid import spec: " + spec)
  }
  let name_sb = StringBuilder()
  for i = 0; i < at_pos; i = i + 1 {
    name_sb.write_char(chars[i])
  }
  let ver_sb = StringBuilder()
  for i = at_pos + 1; i < chars.length(); i = i + 1 {
    ver_sb.write_char(chars[i])
  }
  let dep_name = name_sb.to_string()
  let dep_ver = ver_sb.to_string()
  match split_module_name(dep_name) {
    Err(e) => return Err("invalid dependency module name: " + e)
    Ok(_) => ()
  }
  match validate_version_str(dep_ver) {
    Err(e) => return Err("invalid dependency version: " + e)
    Ok(_) => ()
  }
  Ok((dep_name, dep_ver))
}

///|
pub fn parse_moon_mod(content : String) -> Result[ModManifest, String] {
  let trimmed_all = content.trim()
  if trimmed_all.has_prefix("{") {
    return parse_moon_mod_json(content)
  }
  let mut name = ""
  let mut version = ""
  let imports : Array[(String, String)] = []
  let mut in_import_block = false
  for raw_line in content.split("\n") {
    let line = strip_line_comment(raw_line.to_owned()).trim().to_owned()
    if line.is_empty() {
      continue
    }
    if in_import_block {
      for q in extract_all_quoted(line) {
        match split_import_spec(q) {
          Ok(pair) => imports.push(pair)
          Err(e) => return Err(e)
        }
      }
      if line.contains("}") {
        in_import_block = false
      }
      continue
    }
    if line.has_prefix("name") && line.contains("=") {
      match extract_first_quoted(line) {
        Some(v) => name = v
        None => ()
      }
    } else if line.has_prefix("version") && line.contains("=") {
      match extract_first_quoted(line) {
        Some(v) => version = v
        None => ()
      }
    } else if line.has_prefix("import") && line.contains("{") {
      for q in extract_all_quoted(line) {
        match split_import_spec(q) {
          Ok(pair) => imports.push(pair)
          Err(e) => return Err(e)
        }
      }
      if !line.contains("}") {
        in_import_block = true
      }
    }
  }
  if name.is_empty() || version.is_empty() {
    return Err("moon.mod missing required name or version")
  }
  match split_module_name(name) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match validate_version_str(version) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  Ok({ name, version, imports, })
}

///|
fn parse_moon_mod_json(content : String) -> Result[ModManifest, String] {
  let parsed = @json.parse(content) catch {
    e => return Err("invalid moon.mod.json: " + e.to_string())
  }
  match parsed {
    Object(obj) => {
      let name = match obj.get("name") {
        Some(String(s)) => s
        _ => return Err("moon.mod.json missing string name")
      }
      let version = match obj.get("version") {
        Some(String(s)) => s
        _ => return Err("moon.mod.json missing string version")
      }
      match split_module_name(name) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      match validate_version_str(version) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      let imports : Array[(String, String)] = []
      match obj.get("deps") {
        Some(Object(deps)) =>
          for k, v in deps {
            match v {
              String(ver) => {
                match split_module_name(k) {
                  Err(e) =>
                    return Err("invalid dep name in moon.mod.json: " + e)
                  Ok(_) => ()
                }
                match validate_version_str(ver) {
                  Err(e) =>
                    return Err("invalid dep version in moon.mod.json: " + e)
                  Ok(_) => ()
                }
                imports.push((k, ver))
              }
              _ => ()
            }
          }
        _ => ()
      }
      Ok({ name, version, imports, })
    }
    _ => Err("moon.mod.json root must be object")
  }
}

///|
pub fn split_module_name(mod_name : String) -> Result[(String, String), String] {
  if mod_name.contains("\\") || mod_name.contains("\u{0000}") {
    return Err("invalid module name: " + mod_name)
  }
  let parts : Array[String] = []
  for p in mod_name.split("/") {
    parts.push(p.to_owned())
  }
  if parts.length() != 2 {
    return Err("invalid module name (expected owner/pkg): " + mod_name)
  }
  let owner = match validate_ident_segment(parts[0]) {
    Ok(v) => v
    Err(e) => return Err("invalid module owner in '" + mod_name + "': " + e)
  }
  let pkg = match validate_ident_segment(parts[1]) {
    Ok(v) => v
    Err(e) => return Err("invalid module package in '" + mod_name + "': " + e)
  }
  Ok((owner, pkg))
}

///|
pub fn validate_registry_zip_rel_path(
  rel_zip : String,
) -> Result[(String, String, String), String] {
  if !rel_zip.has_suffix(".zip") || rel_zip.contains("\\") {
    return Err("invalid registry zip path: " + rel_zip)
  }
  let parts : Array[String] = []
  for p in rel_zip.split("/") {
    parts.push(p.to_owned())
  }
  if parts.length() != 3 {
    return Err("expected owner/pkg/version.zip, got: " + rel_zip)
  }
  let owner = match validate_ident_segment(parts[0]) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let pkg = match validate_ident_segment(parts[1]) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let fname = parts[2]
  if fname.length() <= 4 || !fname.has_suffix(".zip") {
    return Err("invalid zip filename: " + fname)
  }
  let chars = fname.to_array()
  let ver_sb = StringBuilder()
  for i = 0; i < chars.length() - 4; i = i + 1 {
    ver_sb.write_char(chars[i])
  }
  let ver = match validate_version_str(ver_sb.to_string()) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  Ok((owner, pkg, ver))
}

///|
pub fn build_index_line(manifest : ModManifest, checksum : String) -> String {
  let deps_map : Map[String, Json] = Map([])
  for pair in manifest.imports {
    deps_map[pair.0] = Json::string(pair.1)
  }
  let obj : Map[String, Json] = Map([])
  if !deps_map.is_empty() {
    obj["deps"] = Json::object(deps_map)
  }
  obj["name"] = Json::string(manifest.name)
  obj["version"] = Json::string(manifest.version)
  obj["checksum"] = Json::string(checksum)
  obj["yanked"] = Json::boolean(false)
  obj["license"] = Json::string("Apache-2.0")
  obj["keywords"] = Json::array([])
  obj["created_at"] = Json::string("2026-12-06T00:00:00.000000+00:00")
  obj["description"] = Json::string("moonpacktrace isolated trial package")
  obj["yanked_reason"] = Json::null()
  Json::object(obj).stringify()
}

///|
pub fn patch_index_jsonl(
  existing_jsonl : String?,
  manifest : ModManifest,
  checksum : String,
) -> String {
  let new_line = build_index_line(manifest, checksum)
  match existing_jsonl {
    None => new_line + "\n"
    Some(text) => {
      let out = StringBuilder()
      let mut replaced = false
      for raw in text.split("\n") {
        let line = raw.trim().to_owned()
        if line.is_empty() {
          continue
        }
        let matches_ver = match (Some(@json.parse(line)) catch { _ => None }) {
          Some(Object(o)) =>
            match o.get("version") {
              Some(String(v)) => v == manifest.version
              _ => false
            }
          _ => false
        }
        if matches_ver {
          out.write_string(new_line)
          out.write_char('\n')
          replaced = true
        } else {
          out.write_string(line)
          out.write_char('\n')
        }
      }
      if !replaced {
        out.write_string(new_line)
        out.write_char('\n')
      }
      out.to_string()
    }
  }
}
