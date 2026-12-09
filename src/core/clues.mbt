///|
#derive(Debug, Eq)
pub(all) struct PackagingClue {
  path : String
  clue_kind : String
  source_file : String
  rule : String
  note : String
}

///|
fn glob_match_chars(
  pat : Array[Char],
  pi : Int,
  txt : Array[Char],
  ti : Int,
) -> Bool {
  let plen = pat.length()
  let tlen = txt.length()
  let mut p = pi
  let mut t = ti
  while p < plen {
    let pc = pat[p]
    if pc == '*' {
      // Handle `**` (crosses `/`) vs single `*` (does not cross `/`)
      let is_double = p + 1 < plen && pat[p + 1] == '*'
      if is_double {
        let mut next_p = p + 2
        if next_p < plen && pat[next_p] == '/' {
          next_p = next_p + 1
        }
        let mut k = t
        while k <= tlen {
          if glob_match_chars(pat, next_p, txt, k) {
            return true
          }
          k = k + 1
        }
        return false
      } else {
        let next_p = p + 1
        let mut k = t
        while k <= tlen {
          if glob_match_chars(pat, next_p, txt, k) {
            return true
          }
          if k < tlen && txt[k] == '/' {
            break
          }
          k = k + 1
        }
        return false
      }
    } else if pc == '?' {
      if t >= tlen || txt[t] == '/' {
        return false
      }
      p = p + 1
      t = t + 1
    } else {
      if t >= tlen || txt[t] != pc {
        return false
      }
      p = p + 1
      t = t + 1
    }
  }
  t == tlen
}

///|
fn glob_match(pattern : String, text : String) -> Bool {
  glob_match_chars(pattern.to_array(), 0, text.to_array(), 0)
}

///|
fn parent_dir_of(path : String) -> String {
  let chars = path.to_array()
  let mut last_slash = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '/' {
      last_slash = i
    }
  }
  if last_slash < 0 {
    return ""
  }
  let sb = StringBuilder()
  for i = 0; i < last_slash; i = i + 1 {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

///|
fn basename_of(path : String) -> String {
  let chars = path.to_array()
  let mut last_slash = -1
  for i = 0; i < chars.length(); i = i + 1 {
    if chars[i] == '/' {
      last_slash = i
    }
  }
  let sb = StringBuilder()
  for i = last_slash + 1; i < chars.length(); i = i + 1 {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

///|
fn strip_dir_prefix(dir : String, path : String) -> String? {
  if dir.is_empty() {
    return Some(path)
  }
  let prefix = dir + "/"
  if !path.has_prefix(prefix) {
    return None
  }
  let chars = path.to_array()
  let p_len = prefix.to_array().length()
  let sb = StringBuilder()
  for i = p_len; i < chars.length(); i = i + 1 {
    sb.write_char(chars[i])
  }
  Some(sb.to_string())
}

///|
fn ignore_rule_matches(rule_raw : String, rel_path : String) -> Bool {
  let mut rule = rule_raw
  let anchored = rule.has_prefix("/")
  if anchored {
    let chars = rule.to_array()
    let sb = StringBuilder()
    for i = 1; i < chars.length(); i = i + 1 {
      sb.write_char(chars[i])
    }
    rule = sb.to_string()
  }
  let dir_only = rule.has_suffix("/")
  if dir_only {
    let chars = rule.to_array()
    let sb = StringBuilder()
    for i = 0; i < chars.length() - 1; i = i + 1 {
      sb.write_char(chars[i])
    }
    rule = sb.to_string()
    if rule.is_empty() {
      return false
    }
    // Check if any ancestor directory of rel_path matches `rule`
    let parts : Array[String] = []
    for seg in rel_path.split("/") {
      parts.push(seg.to_owned())
    }
    if parts.length() < 2 {
      return false
    }
    let acc = StringBuilder()
    for i = 0; i < parts.length() - 1; i = i + 1 {
      if i > 0 {
        acc.write_char('/')
      }
      acc.write_string(parts[i])
      let cur_dir = acc.to_string()
      if anchored || rule.contains("/") {
        if glob_match(rule, cur_dir) {
          return true
        }
      } else if glob_match(rule, parts[i]) {
        return true
      }
    }
    return false
  }
  if rule.is_empty() {
    return false
  }
  if anchored || rule.contains("/") {
    glob_match(rule, rel_path)
  } else {
    glob_match(rule, basename_of(rel_path)) || glob_match(rule, rel_path)
  }
}

///|
fn eval_ignore_file(ignore_text : String, rel_path : String) -> String? {
  let mut matched_rule : String? = None
  for raw in ignore_text.split("\n") {
    let line = raw.trim().to_owned()
    if line.is_empty() || line.has_prefix("#") {
      continue
    }
    if line.has_prefix("!") {
      let chars = line.to_array()
      let sb = StringBuilder()
      for i = 1; i < chars.length(); i = i + 1 {
        sb.write_char(chars[i])
      }
      let neg_rule = sb.to_string()
      if !neg_rule.is_empty() && ignore_rule_matches(neg_rule, rel_path) {
        matched_rule = None
      }
    } else if ignore_rule_matches(line, rel_path) {
      matched_rule = Some(line)
    }
  }
  matched_rule
}

///|
fn target_suffix_clue(path : String) -> PackagingClue? {
  if path.has_suffix(".native.mbt") || path.has_suffix(".c") || path.has_suffix(".h") {
    Some({
      path,
      clue_kind: "target_specific_file",
      source_file: path,
      rule: "native/C file suffix",
      note: "clue: native/C-related file; single-target wasm-gc checks may not exercise it",
    })
  } else if path.has_suffix(".wasm.mbt") || path.has_suffix(".wasm-gc.mbt") {
    Some({
      path,
      clue_kind: "target_specific_file",
      source_file: path,
      rule: "wasm target suffix",
      note: "clue: wasm-specific file; native-only checks may not exercise it",
    })
  } else if path.has_suffix(".js.mbt") || path.has_suffix(".js") {
    Some({
      path,
      clue_kind: "target_specific_file",
      source_file: path,
      rule: "js target suffix",
      note: "clue: js-specific file; non-js target checks may not exercise it",
    })
  } else {
    None
  }
}

///|
priv struct ConfigToken {
  text : String
  quoted : Bool
}

///|
fn config_tokens(text : String) -> Array[ConfigToken] {
  let tokens : Array[ConfigToken] = []
  let chars = text.to_array()
  let mut cursor = 0
  while cursor < chars.length() {
    let ch = chars[cursor]
    if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' {
      cursor = cursor + 1
      continue
    }
    if ch == '/' && cursor + 1 < chars.length() && chars[cursor + 1] == '/' {
      while cursor < chars.length() && chars[cursor] != '\n' {
        cursor = cursor + 1
      }
      continue
    }
    if ch == '"' {
      let value = StringBuilder()
      cursor = cursor + 1
      while cursor < chars.length() && chars[cursor] != '"' {
        let c = chars[cursor]
        value.write_char(c)
        if c == '\\' && cursor + 1 < chars.length() {
          cursor = cursor + 1
          value.write_char(chars[cursor])
        }
        cursor = cursor + 1
      }
      cursor = cursor + 1
      let raw = value.to_string()
      let decoded = match (try Some(@json.parse("\"" + raw + "\"")) catch { _ => None }) {
        Some(String(decoded)) => decoded
        _ => raw
      }
      tokens.push({ text: decoded, quoted: true })
      continue
    }
    if is_ident_char(ch) || ch == '-' {
      let word = StringBuilder()
      while cursor < chars.length() &&
        (is_ident_char(chars[cursor]) || chars[cursor] == '-') {
        word.write_char(chars[cursor])
        cursor = cursor + 1
      }
      tokens.push({ text: word.to_string(), quoted: false })
    } else {
      tokens.push({ text: ch.to_string(), quoted: false })
      cursor = cursor + 1
    }
  }
  tokens
}

///|
fn config_values(tokens : Array[ConfigToken], key : String, from? : Int = 0) -> Array[ConfigToken]? {
  for i = from; i + 2 < tokens.length(); i = i + 1 {
    if tokens[i].text != key || tokens[i + 1].quoted ||
      (tokens[i + 1].text != "=" && tokens[i + 1].text != ":") {
      continue
    }
    let start = tokens[i + 2]
    if start.quoted {
      return Some([start])
    }
    if start.text != "[" && start.text != "{" {
      continue
    }
    let items : Array[ConfigToken] = []
    let mut depth = 1
    for j = i + 3; j < tokens.length(); j = j + 1 {
      let token = tokens[j]
      if !token.quoted {
        match token.text {
          "[" | "{" => depth = depth + 1
          "]" | "}" => depth = depth - 1
          _ => ()
        }
      }
      if depth == 0 {
        return Some(items)
      }
      items.push(token)
    }
  }
  None
}

///|
fn quoted_values(tokens : Array[ConfigToken]) -> Array[String] {
  tokens.filter(token => token.quoted).map(token => token.text)
}

///|
priv struct PackageClues {
  file : String
  directory : String
  stubs : Array[String]
  outputs : Array[String]
  targets : Array[ConfigToken]
}

///|
fn read_package_clues(file : String, text : String) -> PackageClues {
  let tokens = config_tokens(text)
  let stubs = config_values(tokens, "native-stub").unwrap_or(
    config_values(tokens, "native_stub").unwrap_or([]),
  )
  let prebuild = config_values(tokens, "pre-build").unwrap_or(
    config_values(tokens, "pre_build").unwrap_or([]),
  )
  let outputs : Array[String] = []
  for i = 0; i + 2 < prebuild.length(); i = i + 1 {
    if prebuild[i].text == "output" || prebuild[i].text == "outputs" {
      for value in quoted_values(config_values(prebuild, prebuild[i].text, from=i).unwrap_or([])) {
        if !outputs.contains(value) {
          outputs.push(value)
        }
      }
    }
  }
  {
    file,
    directory: parent_dir_of(file),
    stubs: quoted_values(stubs),
    outputs,
    targets: config_values(tokens, "targets").unwrap_or([]),
  }
}

///|
fn scan_module_rules(
  file : String,
  tokens : Array[ConfigToken],
  path : String,
  clues : Array[PackagingClue],
) -> Unit {
  if config_values(tokens, "source") is Some(values) && values.get(0) is Some(source) &&
    normalize_rel_path(source.text) is Ok(source_dir) {
    clues.push({
      path, clue_kind: "module_source", source_file: file, rule: source_dir,
      note: if strip_dir_prefix(source_dir, path) is Some(_) {
        "path is under the declared module source directory"
      } else {
        "path is outside the declared module source directory; auxiliary assets may still be packaged"
      },
    })
  }
  if config_values(tokens, "include") is Some(rules) {
    let mut included = false
    for rule in quoted_values(rules) {
      let pattern = if rule.has_prefix("!") { rule[1:].to_owned() } else { rule }
      if ignore_rule_matches(pattern, path) || path.has_prefix(pattern + "/") {
        included = !rule.has_prefix("!")
      }
    }
    if !included {
      clues.push({
        path, clue_kind: "module_include_omission", source_file: file, rule: "include",
        note: "path is outside the legacy module include allowlist",
      })
    }
  } else if config_values(tokens, "exclude") is Some(rules) {
    if eval_ignore_file(quoted_values(rules).join("\n"), path) is Some(rule) {
      clues.push({
        path, clue_kind: "module_exclude", source_file: file, rule,
        note: "path matches a legacy module exclude rule",
      })
    }
  }
}

///|
pub fn collect_packaging_clues(
  tree_files : Map[String, Bytes],
  target_paths : Array[String],
) -> Array[PackagingClue] {
  let clues : Array[PackagingClue] = []
  let ignore_files : Array[(String, String, String)] = []
  let pkg_manifests : Array[PackageClues] = []
  let module_file = if tree_files.contains("moon.mod") { "moon.mod" } else { "moon.mod.json" }
  let module_tokens = match tree_files.get(module_file) {
    Some(bytes) => config_tokens(@utf8.decode_lossy(bytes[:]))
    None => []
  }
  let keys : Array[String] = []
  for k, _ in tree_files {
    keys.push(k)
  }
  sort_strings_lex(keys)
  for k in keys {
    let base = basename_of(k)
    if base == ".gitignore" || base == ".moonignore" {
      let text = @utf8.decode_lossy(tree_files[k][:])
      ignore_files.push((k, parent_dir_of(k), text))
    } else if base == "moon.pkg" || base == "moon.pkg.json" {
      let text = @utf8.decode_lossy(tree_files[k][:])
      pkg_manifests.push(read_package_clues(k, text))
    }
  }
  let sorted_targets = target_paths.copy()
  sort_strings_lex(sorted_targets)
  for path in sorted_targets {
    // 1. Check .gitignore / .moonignore rules in ancestor directories
    for entry in ignore_files {
      let src_file = entry.0
      let dir = entry.1
      let text = entry.2
      match strip_dir_prefix(dir, path) {
        None => ()
        Some(rel) =>
          match eval_ignore_file(text, rel) {
            None => ()
            Some(rule) => {
              let is_moonignore = basename_of(src_file) == ".moonignore"
              clues.push({
                path,
                clue_kind: if is_moonignore {
                  "moonignore_match"
                } else {
                  "gitignore_match"
                },
                source_file: src_file,
                rule,
                note: "clue: path matches ignore rule '" +
                rule +
                "' in " +
                src_file +
                " (read-only hint; does not assert upstream root cause)",
              })
            }
          }
      }
    }
    scan_module_rules(module_file, module_tokens, path, clues)
    for pkg in pkg_manifests {
      guard strip_dir_prefix(pkg.directory, path) is Some(relative) else { continue }
      if pkg.outputs.contains(relative) || pkg.outputs.contains(path) {
        clues.push({
          path, clue_kind: "pre_build_output", source_file: pkg.file, rule: "pre-build",
          note: "declared pre-build output; registry dependency builds do not run this step",
        })
      }
      if pkg.stubs.contains(relative) || pkg.stubs.contains(path) {
        clues.push({
          path, clue_kind: "native_stub", source_file: pkg.file, rule: "native-stub",
          note: "referenced in the package native-stub declaration",
        })
      }
      if config_values(pkg.targets, relative) is Some(expressions) {
        for name in quoted_values(expressions) {
          if name == "native" || name == "js" || name == "wasm" || name == "wasm-gc" || name == "llvm" {
            clues.push({
              path, clue_kind: "package_target", source_file: pkg.file, rule: name,
              note: "target named in the package file's conditional compilation expression",
            })
          }
        }
      }
    }
    // 3. Target-specific suffix hint
    match target_suffix_clue(path) {
      Some(c) => clues.push(c)
      None => ()
    }
  }
  clues
}
