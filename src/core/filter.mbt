///|
fn is_ascii_letter(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

///|
fn to_lower_ascii(c : Char) -> Char {
  if c >= 'A' && c <= 'Z' {
    Int32::unsafe_to_char(c.to_int() + 32)
  } else {
    c
  }
}

///|
pub fn normalize_rel_path(raw : String) -> Result[String, String] {
  if raw.is_empty() {
    return Err("empty path")
  }
  let chars = raw.to_array()
  for c in chars {
    if c < ' ' || (c >= '\u{007F}' && c <= '\u{009F}') {
      return Err("control character in path")
    }
  }
  if chars[0] == '/' || chars[0] == '\\' {
    return Err("absolute path")
  }
  if chars.length() >= 2 && is_ascii_letter(chars[0]) && chars[1] == ':' {
    return Err("windows drive prefix")
  }
  let segments : Array[String] = []
  let cur = StringBuilder()
  for c in chars {
    if c == '/' || c == '\\' {
      let seg = cur.to_string()
      cur.reset()
      if seg == ".." {
        return Err("parent traversal '..'")
      }
      if !seg.is_empty() && seg != "." {
        segments.push(seg)
      }
    } else {
      cur.write_char(c)
    }
  }
  let last = cur.to_string()
  if last == ".." {
    return Err("parent traversal '..'")
  }
  if !last.is_empty() && last != "." {
    segments.push(last)
  }
  if segments.is_empty() {
    return Err("empty normalized path")
  }
  let out = StringBuilder()
  for i = 0; i < segments.length(); i = i + 1 {
    if i > 0 {
      out.write_char('/')
    }
    out.write_string(segments[i])
  }
  Ok(out.to_string())
}

///|
pub fn is_noise_segment(seg : String) -> Bool {
  seg == "_build" ||
  seg == ".mooncakes" ||
  seg == ".git" ||
  seg == ".hg" ||
  seg == ".svn" ||
  seg == "node_modules" ||
  seg == ".DS_Store" ||
  seg == "Thumbs.db" ||
  seg == ".stfolder" ||
  seg == ".stversions" ||
  seg == ".env" ||
  seg == ".repos"
}

///|
pub fn is_noise_path(norm_path : String) -> Bool {
  for part in norm_path.split("/") {
    if is_noise_segment(part.to_owned()) {
      return true
    }
  }
  false
}

///|
fn canonical_slash_path(p : String) -> String {
  let chars = p.to_array()
  let sb = StringBuilder()
  let mut i = 0
  // A resolved POSIX path can contain literal backslashes in any component.
  // Only Windows paths use them as separators.
  let posix = p.has_prefix("/")
  // Strip Windows extended-length prefix \\?\ if present
  if chars.length() >= 4 &&
    chars[0] == '\\' &&
    chars[1] == '\\' &&
    chars[2] == '?' &&
    chars[3] == '\\' {
    i = 4
  }
  while i < chars.length() {
    let c = chars[i]
    if !posix && c == '\\' {
      sb.write_char('/')
    } else {
      sb.write_char(c)
    }
    i = i + 1
  }
  let mut s = sb.to_string()
  // Lowercase leading drive letter for consistent Windows prefix comparison
  let s_chars = s.to_array()
  if s_chars.length() >= 2 && is_ascii_letter(s_chars[0]) && s_chars[1] == ':' {
    let sb2 = StringBuilder()
    sb2.write_char(to_lower_ascii(s_chars[0]))
    for j = 1; j < s_chars.length(); j = j + 1 {
      sb2.write_char(s_chars[j])
    }
    s = sb2.to_string()
  }
  while s.length() > 1 && s.has_suffix("/") {
    let arr = s.to_array()
    let trimmed = StringBuilder()
    for j = 0; j < arr.length() - 1; j = j + 1 {
      trimmed.write_char(arr[j])
    }
    s = trimmed.to_string()
  }
  s
}

///|
pub fn is_safe_tree_target(root_real : String, target_real : String) -> Bool {
  let root = canonical_slash_path(root_real)
  let target = canonical_slash_path(target_real)
  if target == root {
    return true
  }
  if root == "/" {
    target.has_prefix("/")
  } else {
    target.has_prefix(root + "/")
  }
}

///|
pub fn lex_compare(a : String, b : String) -> Int32 {
  let right = b.iter()
  for left in a {
    guard right.next() is Some(ch) else { return 1 }
    if left != ch {
      return left.compare(ch)
    }
  }
  if right.next() is Some(_) {
    -1
  } else {
    0
  }
}

///|
pub fn sort_strings_lex(arr : Array[String]) -> Unit {
  arr.sort_by(lex_compare)
}
