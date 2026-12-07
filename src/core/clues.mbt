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
pub fn collect_packaging_clues(
  tree_files : Map[String, Bytes],
  target_paths : Array[String],
) -> Array[PackagingClue] {
  let clues : Array[PackagingClue] = []
  let ignore_files : Array[(String, String, String)] = []
  let pkg_manifests : Array[(String, String, String)] = []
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
      pkg_manifests.push((k, parent_dir_of(k), text))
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
    // 2. Check moon.pkg / moon.pkg.json pre-build & native-stub declarations
    let base = basename_of(path)
    for entry in pkg_manifests {
      let pkg_file = entry.0
      let pkg_dir = entry.1
      let text = entry.2
      match strip_dir_prefix(pkg_dir, path) {
        None => ()
        Some(rel_in_pkg) => {
          let mentions_file = text.contains("\"" + rel_in_pkg + "\"") ||
            text.contains("\"" + base + "\"")
          if mentions_file {
            if text.contains("pre-build") || text.contains("pre_build") {
              clues.push({
                path,
                clue_kind: "pre_build_output",
                source_file: pkg_file,
                rule: "pre-build",
                note: "clue: referenced in " +
                pkg_file +
                " alongside pre-build; moon does not execute pre-build steps for registry dependencies",
              })
            }
            if text.contains("native-stub") || text.contains("native_stub") {
              clues.push({
                path,
                clue_kind: "native_stub",
                source_file: pkg_file,
                rule: "native-stub",
                note: "clue: referenced in " +
                pkg_file +
                " alongside native-stub declaration",
              })
            }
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
