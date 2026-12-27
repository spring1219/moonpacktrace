///|
fn strip_ansi(s : String) -> String {
  let chars = s.to_array()
  let sb = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '\u{001b}' && i + 1 < chars.length() && chars[i + 1] == '[' {
      i = i + 2
      while i < chars.length() {
        let c = chars[i]
        i = i + 1
        if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') {
          break
        }
      }
    } else {
      sb.write_char(chars[i])
      i = i + 1
    }
  }
  sb.to_string()
}

///|
fn replace_all_str(s : String, needle : String, repl : String) -> String {
  if needle.is_empty() {
    return s
  }
  let parts : Array[String] = []
  for p in s.split(needle) {
    parts.push(p.to_owned())
  }
  let sb = StringBuilder()
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(repl)
    }
    sb.write_string(parts[i])
  }
  sb.to_string()
}

///|
fn replace_loopback_ports(s : String) -> String {
  let chars = s.to_array()
  let sb = StringBuilder()
  let prefix = "127.0.0.1:".to_array()
  let plen = prefix.length()
  let mut i = 0
  while i < chars.length() {
    let mut matched = i + plen <= chars.length()
    if matched {
      for j = 0; j < plen; j = j + 1 {
        if chars[i + j] != prefix[j] {
          matched = false
          break
        }
      }
    }
    if matched {
      sb.write_string("127.0.0.1:<PORT>")
      i = i + plen
      while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
        i = i + 1
      }
    } else {
      sb.write_char(chars[i])
      i = i + 1
    }
  }
  sb.to_string()
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn is_ident_char(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == '_'
}

///|
fn scrub_inline_durations(s : String) -> String {
  // Replaces numeric duration tokens like `0.41s`, `123ms`, `2.5 seconds` inline without dropping lines
  let chars = s.to_array()
  let n = chars.length()
  let sb = StringBuilder()
  let mut i = 0
  while i < n {
    let prev_ok = i == 0 || !is_ident_char(chars[i - 1])
    if prev_ok && is_digit(chars[i]) {
      let mut j = i
      while j < n && is_digit(chars[j]) {
        j = j + 1
      }
      if j < n && chars[j] == '.' && j + 1 < n && is_digit(chars[j + 1]) {
        j = j + 1
        while j < n && is_digit(chars[j]) {
          j = j + 1
        }
      }
      // Check suffix: "ms" or "s" followed by non-ident char
      if j + 1 < n &&
        chars[j] == 'm' &&
        chars[j + 1] == 's' &&
        (j + 2 >= n || !is_ident_char(chars[j + 2])) {
        sb.write_string("<TIME>")
        i = j + 2
        continue
      }
      if j < n &&
        chars[j] == 's' &&
        (j + 1 >= n || !is_ident_char(chars[j + 1])) {
        sb.write_string("<TIME>")
        i = j + 1
        continue
      }
    }
    sb.write_char(chars[i])
    i = i + 1
  }
  sb.to_string()
}

///|
fn normalize_path_variants(p : String) -> Array[String] {
  let out : Array[String] = []
  if p.is_empty() {
    return out
  }
  out.push(p)
  let fwd = replace_all_str(p, "\\", "/")
  if fwd != p {
    out.push(fwd)
  }
  let bwd = replace_all_str(p, "/", "\\")
  // Moon prints the failed command with quoted, escaped Windows paths.
  if bwd.contains("\\") {
    out.push(replace_all_str(bwd, "\\", "\\\\"))
  }
  if bwd != p && bwd != fwd {
    out.push(bwd)
  }
  out
}

///|

///|
fn is_msvc_parallel_noise_line(line : String) -> Bool {
  if line.has_prefix("Creating library ") || line.has_prefix("正在创建库 ") {
    return true
  }
  if line.has_suffix(".c") && line.length() > 2 {
    for c in line.to_array() {
      let ok = (c >= 'a' && c <= 'z') ||
        (c >= 'A' && c <= 'Z') ||
        (c >= '0' && c <= '9') ||
        c == '_' ||
        c == '-' ||
        c == '.'
      if !ok {
        return false
      }
    }
    return true
  }
  false
}

///|
fn tmp_tail_end(c : Char) -> Bool {
  c == '\n' ||
  c == '\r' ||
  c == '\t' ||
  c == ':' ||
  c == '"' ||
  c == '\'' ||
  c == '<' ||
  c == '>' ||
  c == '|' ||
  c == '│' ||
  c == ')' ||
  c == ']'
}

///|
fn normalize_tmp_tails(s : String, separator : Char) -> String {
  let out = StringBuilder()
  let mut first = true
  for part in s.split("<TMP>/") {
    if first {
      out.write_string(part.to_owned())
      first = false
      continue
    }
    out.write_string("<TMP>/")
    let mut in_path = true
    for c in part.to_owned().to_array() {
      if tmp_tail_end(c) {
        in_path = false
      }
      out.write_char(
        if in_path && (c == '\\' || c == '/') {
          separator
        } else {
          c
        },
      )
    }
  }
  out.to_string()
}

///|
pub fn normalize_diagnostic(
  text : String,
  strip_paths : Array[String],
) -> String {
  normalize_diagnostic_impl(text, strip_paths, Some('/'))
}

///|
fn normalize_diagnostic_impl(
  text : String,
  strip_paths : Array[String],
  separator : Char?,
) -> String {
  let mut s = strip_ansi(text)
  s = replace_all_str(s, "\r\n", "\n")
  s = replace_all_str(s, "\r", "\n")
  let expanded : Array[String] = []
  for p in strip_paths {
    for v in normalize_path_variants(p) {
      expanded.push(v)
    }
  }
  expanded.sort_by(fn(a, b) { b.length().compare(a.length()) })
  for p in expanded {
    s = replace_all_str(s, p, "<TMP>")
  }
  s = replace_all_str(s, "<TMP>\\", "<TMP>/")
  if separator is Some(slash) {
    s = normalize_tmp_tails(s, slash)
  }
  s = replace_loopback_ports(s)
  let lines : Array[String] = []
  for raw in s.split("\n") {
    let line = scrub_inline_durations(raw.trim().to_owned())
    if !line.is_empty() && !is_msvc_parallel_noise_line(line) {
      lines.push(line)
    }
  }
  let sb = StringBuilder()
  for i = 0; i < lines.length(); i = i + 1 {
    if i > 0 {
      sb.write_char('\n')
    }
    sb.write_string(lines[i])
  }
  sb.to_string()
}

///|
// Moon quotes the consumer root in its main-package import warning.
// Only change the exact redacted root, never a path tail or arbitrary output.
fn main_package_warning_path(text : String, windows~ : Bool) -> String? {
  let plain = "\"<TMP>\""
  let extended = "\"\\\\?\\<TMP>\""
  guard text.contains(" depends on main package ") ||
    text.contains(" depends on executable package ") else {
    return None
  }
  let lines = text.split("\n").map(s => s.to_owned()).collect()
  let start = download_start(lines)
  let i = start + download_header(lines, start).length()
  guard i < lines.length() else { return None }
  let before = if lines[i].contains(extended) { extended } else { plain }
  let after = if windows { extended } else { plain }
  let parts = lines[i].split("`").collect()
  let main_suffix = ". This dependency will become an error in a future release. Move reusable APIs into a non-main package and keep main packages as entrypoints."
  let exec_suffix = ". This dependency will become an error in a future release. Move reusable APIs into a library package and keep executable packages as entrypoints."
  guard parts.length() == 7 &&
    parts[0] == "Warning: Package " &&
    parts[4] == " via " &&
    parts[5] == "import" else {
    return None
  }
  let matched_kind = (
      parts[2] == " depends on main package " &&
      parts[6] == (" in package directory " + before + main_suffix)[:]
    ) ||
    (
      parts[2] == " depends on executable package " &&
      parts[6] == (" in package directory " + before + exec_suffix)[:]
    )
  guard matched_kind else { return None }
  for name in [parts[1], parts[3]] {
    let segments = name.split("/").collect()
    guard segments.length() >= 2 &&
      segments.iter().all(s => validate_ident_segment(s.to_owned()) is Ok(_)) else {
      return None
    }
  }
  lines[i] = replace_all_str(lines[i], before, after)
  Some(lines.join("\n"))
}

///|
pub fn extract_error_signature(
  exit_code : Int32,
  stdout : String,
  stderr : String,
  strip_paths : Array[String],
  native_moon~ : Bool = false,
) -> String {
  let text = combine_diagnostic(stdout, stderr)
  let normalized = normalize_diagnostic(text, strip_paths)
  let canonical = if native_moon && exit_code == 1 {
    main_package_warning_path(normalized, windows=false).unwrap_or(normalized)
  } else {
    normalized
  }
  render_error_signature(exit_code, order_downloads(canonical))
}

///|
// Moon can print dependency deprecations before fetching the packages.
// Preserve those lines exactly and stop at the first unrelated diagnostic.
fn download_start(lines : Array[String]) -> Int32 {
  let mut i = 0
  while i + 1 < lines.length() &&
        lines[i].has_prefix("Warning: Dependency ") &&
        lines[i].contains(" is deprecated") &&
        lines[i + 1].has_prefix("required through ") {
    i += 2
  }
  i
}

///|
fn download_header(lines : Array[String], start : Int32) -> Array[String] {
  let header : Array[String] = []
  for line in lines[start:] {
    guard line.has_prefix("Downloading ") else { break }
    let parts = line[12:].split("@").collect()
    guard parts.length() == 2 &&
      split_module_name(parts[0].to_owned()) is Ok(_) &&
      validate_version_str(parts[1].to_owned()) is Ok(_) else {
      break
    }
    header.push(line)
  }
  header
}

///|
fn order_downloads(text : String, recorded? : String) -> String {
  guard text.contains("Downloading ") else { return text }
  let lines = text.split("\n").map(s => s.to_owned()).collect()
  let start = download_start(lines)
  let header = download_header(lines, start)
  guard header.length() > 1 else { return text }
  sort_strings_lex(header)
  let ordered = match recorded {
    None => header
    Some(old) => {
      // Pre-DS02 reports hashed the original order. Reconstruct only
      // that order, then re-hash the entire *live* diagnostic as usual.
      let preview = old.split("\n").drop(1).map(s => s.to_owned()).collect()
      let wanted = download_header(preview, download_start(preview))
      let sorted = wanted.copy()
      sort_strings_lex(sorted)
      guard sorted == header else { return text }
      wanted
    }
  }
  for i, item in ordered {
    lines[start + i] = item
  }
  lines.join("\n")
}

///|
fn combine_diagnostic(stdout : String, stderr : String) -> String {
  if stderr.trim().is_empty() {
    stdout
  } else if stdout.trim().is_empty() {
    stderr
  } else {
    stderr + "\n" + stdout
  }
}

///|
// A missing native C stub is reported as -1 on Windows and 255 on Unix.
// Only the complete three-line n2 diagnostic can use this compatibility rule.
// Re-render both sides so a truncated preview can never stand in for its hash.
pub fn legacy_stub_matches(
  recorded_exit : Int32,
  recorded : String,
  live_exit : Int32,
  live : String,
) -> Bool {
  guard (live_exit == -1 || live_exit == 255) &&
    (recorded_exit == -1 || recorded_exit == 255) else {
    return false
  }
  let lines = live.split("\n").collect()
  guard lines.length() == 4 &&
    lines[1] == "Error: Failed to run n2 graph" &&
    lines[2] == "Caused by:" &&
    lines[3].contains("@BuildCStub_") &&
    lines[3].has_suffix(".c missing") else {
    return false
  }
  let body = [lines[1].to_owned(), lines[2].to_owned(), lines[3].to_owned()].join(
    "\n",
  )
  guard render_error_signature(live_exit, body) == live else { return false }
  let short = ": input <TMP>/.mooncakes/"
  let long = ": input \\\\?\\<TMP>/.mooncakes/"
  guard body.contains(short) || body.contains(long) else { return false }
  let plain = replace_all_str(body, long, short)
  recorded == render_error_signature(recorded_exit, plain) ||
  recorded ==
  render_error_signature(recorded_exit, replace_all_str(plain, short, long))
}

///|
pub let workspace_deprecation : String = "Warning: `MOON_NO_WORKSPACE` is deprecated and ignored because `MOON_WORK` is set. Use `MOON_WORK=off` to disable workspace mode.\n"

///|
// Native builds of Moon can emit the same workspace warning once or twice.
// Permit just that leading multiplicity difference, never a missing warning.
fn alternate_warning(text : String) -> String? {
  let warning = workspace_deprecation
  guard text.has_prefix(warning) else { return None }
  let tail = text[warning.length():].to_owned()
  if tail.has_prefix("Error: [") {
    Some(warning + text)
  } else if tail.has_prefix(warning + "Error: [") {
    Some(tail)
  } else {
    None
  }
}

///|
/// Older reports stored the full-output hash before Windows path normalization.
pub fn legacy_error_signatures(
  exit_code : Int32,
  stdout : String,
  stderr : String,
  strip_paths : Array[String],
  recorded? : String,
  legacy_paths~ : Bool = true,
  native_workspace~ : Bool = false,
  native_moon~ : Bool = false,
) -> Array[String] {
  let text = combine_diagnostic(stdout, stderr)
  let alternatives : Array[String] = []
  if recorded is Some(old) {
    let live = normalize_diagnostic(text, strip_paths)
    // Pre-F Windows reports retained the extended prefix. Recreate the
    // complete fingerprint from live output, including the unprinted tail.
    if native_moon &&
      exit_code == 1 &&
      main_package_warning_path(live, windows=true) is Some(extended) {
      alternatives.push(
        render_error_signature(exit_code, order_downloads(extended)),
      )
    }
    if native_workspace &&
      exit_code == 1 &&
      alternate_warning(live) is Some(alt) {
      alternatives.push(render_error_signature(exit_code, alt))
    }
    if live.contains("Downloading ") {
      alternatives.push(
        render_error_signature(exit_code, order_downloads(live, recorded=old)),
      )
    }
  }
  if !legacy_paths {
    return alternatives
  }
  alternatives +
  [
    render_error_signature(
      exit_code,
      normalize_diagnostic_impl(text, strip_paths, None),
    ),
    render_error_signature(
      exit_code,
      normalize_diagnostic_impl(text, strip_paths, Some('\\')),
    ),
  ]
}

///|
fn render_error_signature(exit_code : Int32, full_norm : String) -> String {
  let digest = sha256_hex(@utf8.encode(full_norm[:]))
  // Preview keeps first 16 lines for readability, while digest hashes the FULL normalized output
  let preview = StringBuilder()
  let mut line_count = 0
  for raw in full_norm.split("\n") {
    if line_count >= 16 {
      preview.write_string("\n... (truncated for preview; full output hashed)")
      break
    }
    if line_count > 0 {
      preview.write_char('\n')
    }
    preview.write_string(raw.to_owned())
    line_count = line_count + 1
  }
  "exit=" +
  exit_code.to_string() +
  ";sha256=" +
  digest +
  "\n" +
  preview.to_string()
}

///|
pub fn rollback_matches(
  orig_exit : Int32,
  orig_sig : String,
  rb_exit : Int32,
  rb_sig : String,
) -> Bool {
  if rb_exit == 0 || orig_exit == 0 {
    return false
  }
  orig_exit == rb_exit && orig_sig == rb_sig
}
