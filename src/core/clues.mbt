///|
#derive(Debug, Eq)
pub(all) struct PackagingClue {
  path : String
  clue_kind : String
  source_file : String
  line : Int32?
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
      // Handle `**` (directory-bounded crosses `/`) vs single `*` (does not cross `/`)
      let is_double = p + 1 < plen && pat[p + 1] == '*'
      if is_double {
        let at_start = p == 0 || pat[p - 1] == '/'
        let has_slash_after = p + 2 < plen && pat[p + 2] == '/'
        let at_end = p + 2 == plen
        if at_start && has_slash_after {
          let next_p = p + 3
          if glob_match_chars(pat, next_p, txt, t) {
            return true
          }
          let mut k = t
          while k < tlen {
            if txt[k] == '/' && glob_match_chars(pat, next_p, txt, k + 1) {
              return true
            }
            k = k + 1
          }
          return false
        } else if at_start && at_end {
          return true
        } else {
          let mut next_p = p + 2
          while next_p < plen && pat[next_p] == '*' {
            next_p = next_p + 1
          }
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
fn read_ignore_rules(text : String) -> Array[ConfigToken] {
  let rules : Array[ConfigToken] = []
  let mut line = 0
  for raw in text.split("\n") {
    line += 1
    rules.push({ text: raw.trim().to_owned(), quoted: false, line, })
  }
  rules
}

///|
fn eval_ignore_rules(
  rules : Array[ConfigToken],
  rel_path : String,
) -> ConfigToken? {
  let mut matched : ConfigToken? = None
  for token in rules {
    let rule = token.text.trim().to_owned()
    if rule.is_empty() || rule.has_prefix("#") {
      continue
    }
    if rule.has_prefix("!") {
      if ignore_rule_matches(rule[1:].to_owned(), rel_path) {
        matched = None
      }
    } else if ignore_rule_matches(rule, rel_path) {
      matched = Some({ ..token, text: rule, })
    }
  }
  matched
}

///|
/// Evaluate each path component before descending. Git does not read ignore
/// files inside an excluded directory, even if they would re-include a file.
fn effective_gitignore_rule(
  files : Map[String, Array[ConfigToken]],
  path : String,
) -> (String, ConfigToken)? {
  if files.is_empty() {
    return None
  }
  let active : Array[(String, Array[ConfigToken])] = []
  let mut dir = ""
  for segment in path.split("/") {
    if files.get(dir) is Some(rules) {
      active.push((dir, rules))
    }
    let entry = if dir.is_empty() { segment.to_owned() } else { dir + "/" + segment.to_owned() }
    let directory = entry != path
    let mut excluded : (String, ConfigToken)? = None
    for (base, rules) in active {
      let relative = if base.is_empty() { entry } else { entry[base.length() + 1:].to_owned() }
      for token in rules {
        let rule = token.text
        guard !rule.is_empty() && !rule.has_prefix("#") else { continue }
        let negated = rule.has_prefix("!")
        let pattern = if negated { rule[1:].to_owned() } else { rule }
        let dir_only = pattern.has_suffix("/")
        guard !dir_only || directory else { continue }
        let pattern = if dir_only { pattern[:pattern.length() - 1].to_owned() } else { pattern }
        if ignore_rule_matches(pattern, relative) {
          let source = if base.is_empty() { ".gitignore" } else { base + "/.gitignore" }
          excluded = if negated { None } else { Some((source, token)) }
        }
      }
    }
    if excluded is Some(_) {
      return excluded
    }
    dir = entry
  }
  None
}

///|
fn ignore_file_clue(
  path : String,
  source : String,
  kind : String,
  rule : ConfigToken,
) -> PackagingClue {
  {
    path,
    clue_kind: kind,
    source_file: source,
    line: Some(rule.line),
    rule: rule.text,
    note: "clue: path matches ignore rule '" +
      rule.text +
      "' in " +
      source +
      " (read-only hint; does not assert upstream root cause)",
  }
}

///|
fn target_suffix_clue(path : String) -> PackagingClue? {
  if path.has_suffix(".native.mbt") || path.has_suffix(".c") || path.has_suffix(".h") {
    Some({
      path,
      clue_kind: "target_specific_file",
      source_file: path,
      line: None,
      rule: "native/C file suffix",
      note: "clue: native/C-related file; single-target wasm-gc checks may not exercise it",
    })
  } else if path.has_suffix(".wasm.mbt") || path.has_suffix(".wasm-gc.mbt") {
    Some({
      path,
      clue_kind: "target_specific_file",
      source_file: path,
      line: None,
      rule: "wasm target suffix",
      note: "clue: wasm-specific file; native-only checks may not exercise it",
    })
  } else if path.has_suffix(".js.mbt") || path.has_suffix(".js") {
    Some({
      path,
      clue_kind: "target_specific_file",
      source_file: path,
      line: None,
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
  line : Int32
}

///|
fn config_tokens(text : String) -> Array[ConfigToken] {
  let tokens : Array[ConfigToken] = []
  let chars = text.to_array()
  let mut cursor = 0
  let mut line = 1
  while cursor < chars.length() {
    let ch = chars[cursor]
    if ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n' {
      if ch == '\n' {
        line += 1
      }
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
      let start_line = line
      cursor = cursor + 1
      while cursor < chars.length() && chars[cursor] != '"' {
        let c = chars[cursor]
        value.write_char(c)
        if c == '\\' && cursor + 1 < chars.length() {
          cursor = cursor + 1
          value.write_char(chars[cursor])
        }
        if chars[cursor] == '\n' {
          line += 1
        }
        cursor = cursor + 1
      }
      cursor = cursor + 1
      let raw = value.to_string()
      let decoded = match (try Some(@json.parse("\"" + raw + "\"")) catch { _ => None }) {
        Some(String(decoded)) => decoded
        _ => raw
      }
      tokens.push({ text: decoded, quoted: true, line: start_line, })
      continue
    }
    if is_ident_char(ch) || ch == '-' {
      let word = StringBuilder()
      while cursor < chars.length() &&
        (is_ident_char(chars[cursor]) || chars[cursor] == '-') {
        word.write_char(chars[cursor])
        cursor = cursor + 1
      }
      tokens.push({ text: word.to_string(), quoted: false, line, })
    } else {
      tokens.push({ text: ch.to_string(), quoted: false, line, })
      cursor = cursor + 1
    }
  }
  tokens
}

///|
priv struct ConfigField {
  key : ConfigToken
  values : Array[ConfigToken]
}

///|
fn config_field_at(tokens : Array[ConfigToken], i : Int32) -> ConfigField? {
  let key = tokens[i]
  let sep = tokens[i + 1]
  let start = tokens[i + 2]
  if sep.quoted || (sep.text != "=" && sep.text != ":") {
    return None
  }
  if start.quoted {
    return Some({ key, values: [start], })
  }
  if start.text != "[" && start.text != "{" {
    return None
  }
  let items : Array[ConfigToken] = []
  let mut depth = 1
  for j = i + 3; j < tokens.length(); j = j + 1 {
    let token = tokens[j]
    if !token.quoted {
      match token.text {
        "[" | "{" => depth += 1
        "]" | "}" => depth -= 1
        _ => ()
      }
    }
    if depth == 0 {
      return Some({ key, values: items, })
    }
    items.push(token)
  }
  None
}

///|
fn config_field(tokens : Array[ConfigToken], key : String) -> ConfigField? {
  for i = 0; i + 2 < tokens.length(); i = i + 1 {
    if tokens[i].text == key && config_field_at(tokens, i) is Some(field) {
      return Some(field)
    }
  }
  None
}

///|
fn config_values(
  tokens : Array[ConfigToken],
  key : String,
) -> Array[ConfigToken] {
  match config_field(tokens, key) {
    Some(field) => field.values
    None => []
  }
}

///|
priv struct PackageClues {
  file : String
  directory : String
  stubs : Array[ConfigToken]
  outputs : Array[ConfigToken]
  targets : Array[ConfigToken]
}

///|
fn read_package_clues(file : String, text : String) -> PackageClues {
  let tokens = config_tokens(text)
  let stubs = match config_field(tokens, "native-stub") {
    Some(field) => field.values
    None => config_values(tokens, "native_stub")
  }
  let prebuild = match config_field(tokens, "pre-build") {
    Some(field) => field.values
    None => config_values(tokens, "pre_build")
  }
  let outputs : Array[ConfigToken] = []
  for i = 0; i + 2 < prebuild.length(); i = i + 1 {
    if (prebuild[i].text == "output" || prebuild[i].text == "outputs") &&
      config_field_at(prebuild, i) is Some(field) {
      for token in field.values {
        if token.quoted && !outputs.any(output => output.text == token.text) {
          outputs.push(token)
        }
      }
    }
  }
  {
    file,
    directory: parent_dir_of(file),
    stubs: stubs.filter(token => token.quoted),
    outputs,
    targets: config_values(tokens, "targets"),
  }
}

///|
fn scan_module_rules(
  file : String,
  tokens : Array[ConfigToken],
  path : String,
  clues : Array[PackagingClue],
) -> Unit {
  if config_values(tokens, "source").get(0) is Some(source) &&
    normalize_rel_path(source.text) is Ok(source_dir) {
    clues.push({
      path,
      clue_kind: "module_source",
      source_file: file,
      line: Some(source.line),
      rule: source_dir,
      note: if strip_dir_prefix(source_dir, path) is Some(_) {
        "path is under the declared module source directory"
      } else {
        "path is outside the declared module source directory; auxiliary assets may still be packaged"
      },
    })
  }
  if config_field(tokens, "include") is Some(field) {
    let mut included = false
    let mut line = field.key.line
    for token in field.values {
      guard token.quoted else { continue }
      let rule = token.text
      let negated = rule.has_prefix("!")
      let pattern = if negated { rule[1:].to_owned() } else { rule }
      if ignore_rule_matches(pattern, path) || path.has_prefix(pattern + "/") {
        included = !negated
        line = token.line
      }
    }
    if !included {
      clues.push({
        path,
        clue_kind: "module_include_omission",
        source_file: file,
        line: Some(line),
        rule: "include",
        note: "path is outside the legacy module include allowlist",
      })
    }
  } else {
    let rules = config_values(tokens, "exclude").filter(token => token.quoted)
    if eval_ignore_rules(rules, path) is Some(rule) {
      clues.push({
        path,
        clue_kind: "module_exclude",
        source_file: file,
        line: Some(rule.line),
        rule: rule.text,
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
  let git_files : Map[String, Array[ConfigToken]] = Map([])
  let moon_files : Array[(String, String, Array[ConfigToken])] = []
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
      let dir = parent_dir_of(k)
      let rules = read_ignore_rules(text)
      if base == ".gitignore" {
        git_files[dir] = rules
      } else {
        moon_files.push((k, dir, rules))
      }
    } else if base == "moon.pkg" || base == "moon.pkg.json" {
      let text = @utf8.decode_lossy(tree_files[k][:])
      pkg_manifests.push(read_package_clues(k, text))
    }
  }
  let sorted_targets = target_paths.copy()
  sort_strings_lex(sorted_targets)
  for path in sorted_targets {
    if effective_gitignore_rule(git_files, path) is Some((source, rule)) {
      clues.push(ignore_file_clue(path, source, "gitignore_match", rule))
    }
    for (source, dir, rules) in moon_files {
      if strip_dir_prefix(dir, path) is Some(rel) &&
        eval_ignore_rules(rules, rel) is Some(rule) {
        clues.push(ignore_file_clue(path, source, "moonignore_match", rule))
      }
    }
    scan_module_rules(module_file, module_tokens, path, clues)
    for pkg in pkg_manifests {
      guard strip_dir_prefix(pkg.directory, path) is Some(relative) else { continue }
      for output in pkg.outputs {
        if output.text == relative || output.text == path {
          clues.push({
            path,
            clue_kind: "pre_build_output",
            source_file: pkg.file,
            line: Some(output.line),
            rule: "pre-build",
            note: "declared pre-build output; registry dependency builds do not run this step",
          })
          break
        }
      }
      for stub in pkg.stubs {
        if stub.text == relative || stub.text == path {
          clues.push({
            path,
            clue_kind: "native_stub",
            source_file: pkg.file,
            line: Some(stub.line),
            rule: "native-stub",
            note: "referenced in the package native-stub declaration",
          })
          break
        }
      }
      for token in config_values(pkg.targets, relative) {
        guard token.quoted else { continue }
        let name = token.text
        if name == "native" ||
          name == "js" ||
          name == "wasm" ||
          name == "wasm-gc" ||
          name == "llvm" {
          clues.push({
            path,
            clue_kind: "package_target",
            source_file: pkg.file,
            line: Some(token.line),
            rule: name,
            note: "target named in the package file's conditional compilation expression",
          })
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

///|
#derive(Debug, Eq)
pub(all) struct RemediationHint {
  path : String
  action : String
  source_file : String
  line : Int32?
  suggestion : String
}

///|
/// Suggest configuration checks for candidate paths. The report's consumer
/// trials are the evidence for whether a package actually recovers.
pub fn collect_remediation_hints(
  clues : Array[PackagingClue],
) -> Array[RemediationHint] {
  let hints : Array[RemediationHint] = []
  for clue in clues {
    let (action, suggestion) = match clue.clue_kind {
      "moonignore_match" | "gitignore_match" =>
        (
          "review_ignore_rule", "If this file belongs in the release, narrow the matching ignore rule and check a fresh package.",
        )
      "module_include_omission" | "module_exclude" =>
        (
          "review_package_file_selection", "Check whether the module file selection includes this required path in a fresh package.",
        )
      "module_source" =>
        (
          "review_module_source", "Check the declared source directory and verify the file's path in a fresh package.",
        )
      "pre_build_output" =>
        (
          "include_generated_output", "Generate this file before packaging and make sure the release contains it for downstream builds.",
        )
      "native_stub" =>
        (
          "include_native_stub", "Check that the declared C stub is in the archive, then run a Native downstream check.",
        )
      "package_target" =>
        (
          "verify_target_coverage",
          "Check the conditional file rule and verify the " +
          clue.rule +
          " target with a downstream consumer.",
        )
      "target_specific_file" =>
        (
          "verify_target_coverage", "Check the published file with a downstream consumer on the backend corresponding to its suffix.",
        )
      _ => continue
    }
    hints.push({
      path: clue.path,
      action,
      source_file: clue.source_file,
      line: clue.line,
      suggestion,
    })
  }
  hints
}
