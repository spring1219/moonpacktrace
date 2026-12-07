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
  if bwd != p && bwd != fwd {
    out.push(bwd)
  }
  out
}

///|
fn is_volatile_line(line : String) -> Bool {
  line.has_prefix("Finished") ||
  line.has_prefix("Total tests:") ||
  line.has_prefix("Time:") ||
  line.contains("ms)") ||
  line.contains("seconds)")
}

///|
pub fn normalize_diagnostic(
  text : String,
  strip_paths : Array[String],
) -> String {
  let mut s = strip_ansi(text)
  s = replace_all_str(s, "\r\n", "\n")
  s = replace_all_str(s, "\r", "\n")
  // Sort strip paths longest-first so nested dirs replace before parents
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
  // Normalize remaining backslashes inside <TMP> paths
  s = replace_all_str(s, "<TMP>\\", "<TMP>/")
  s = replace_loopback_ports(s)
  let lines : Array[String] = []
  for raw in s.split("\n") {
    let line = raw.trim().to_owned()
    if !line.is_empty() && !is_volatile_line(line) {
      lines.push(line)
    }
  }
  let sb = StringBuilder()
  let max_lines = if lines.length() > 40 { 40 } else { lines.length() }
  for i = 0; i < max_lines; i = i + 1 {
    if i > 0 {
      sb.write_char('\n')
    }
    sb.write_string(lines[i])
  }
  sb.to_string()
}

///|
pub fn extract_error_signature(
  exit_code : Int,
  stdout : String,
  stderr : String,
  strip_paths : Array[String],
) -> String {
  let combined = if stderr.trim().is_empty() {
    stdout
  } else if stdout.trim().is_empty() {
    stderr
  } else {
    stderr + "\n" + stdout
  }
  let norm = normalize_diagnostic(combined, strip_paths)
  "exit=" + exit_code.to_string() + "\n" + norm
}

///|
pub fn rollback_matches(
  orig_exit : Int,
  orig_sig : String,
  rb_exit : Int,
  rb_sig : String,
) -> Bool {
  if rb_exit == 0 || orig_exit == 0 {
    return false
  }
  orig_exit == rb_exit && orig_sig == rb_sig
}
