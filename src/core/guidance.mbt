///|
fn identifier_words(text : String) -> Array[String] {
  let words : Array[String] = []
  let word = StringBuilder()
  for ch in text.to_array() {
    if ch == '_' ||
      (ch >= 'a' && ch <= 'z') ||
      (ch >= 'A' && ch <= 'Z') ||
      (ch >= '0' && ch <= '9') {
      word.write_char(ch)
    } else if !word.is_empty() {
      words.push(word.to_string())
      word.reset()
    }
  }
  if !word.is_empty() {
    words.push(word.to_string())
  }
  words
}

///|
fn mentions_declaration(bytes : Bytes, terms : Map[String, Bool]) -> Bool {
  let words = identifier_words(@utf8.decode_lossy(bytes[:]))
  for i = 0; i + 1 < words.length(); i = i + 1 {
    if !terms.contains(words[i + 1]) {
      continue
    }
    match words[i] {
      "fn"
      | "let"
      | "const"
      | "struct"
      | "enum"
      | "type"
      | "suberror"
      | "trait"
      | "typealias" => return true
      _ => ()
    }
  }
  false
}

///|
fn target_suffix_score(path : String, target : String) -> Int32 {
  let explicit = if path.has_suffix(".native.mbt") ||
    path.has_suffix(".c") ||
    path.has_suffix(".h") {
    "native"
  } else if path.has_suffix(".wasm.mbt") || path.has_suffix(".wasm-gc.mbt") {
    "wasm"
  } else if path.has_suffix(".js.mbt") || path.has_suffix(".js") {
    "js"
  } else {
    return 0
  }
  if target.has_prefix(explicit) {
    8
  } else {
    -8
  }
}

///|
fn diagnostic_scores(
  candidates : Array[String],
  files : Map[String, Bytes],
  failure : String,
) -> Map[String, Int32] {
  let normalized = replace_all_str(failure, "\\", "/")
  let terms : Map[String, Bool] = Map([])
  for line in normalized.split("\n") {
    if line.contains("unbound") ||
      line.contains("missing") ||
      line.contains("not found") {
      for word in identifier_words(line.to_owned()) {
        terms[word] = true
      }
    }
  }
  let scores : Map[String, Int32] = Map([])
  for path in candidates {
    let mut score = 0
    if normalized.contains("/" + path) ||
      normalized.contains("'" + path + "'") ||
      normalized.contains("\"" + path + "\"") {
      score = score + 32
    }
    if !terms.is_empty() &&
      path.has_suffix(".mbt") &&
      files.get(path) is Some(bytes) &&
      mentions_declaration(bytes, terms) {
      score = score + 18
    }
    scores[path] = score
  }
  scores
}

///|
/// Rank all candidates. A misleading hint changes probe order only.
pub fn rank_candidates(
  candidates : Array[String],
  files : Map[String, Bytes],
  clues : Array[PackagingClue],
  target : String,
  failure : String,
) -> Array[String] {
  let scores = diagnostic_scores(candidates, files, failure)
  for path in candidates {
    scores[path] = scores[path] + target_suffix_score(path, target)
  }
  for clue in clues {
    guard scores.get(clue.path) is Some(score) else { continue }
    let increase = match clue.clue_kind {
      "native_stub" => if target == "native" { 6 } else { -6 }
      "package_target" => if clue.rule == target { 8 } else { 0 }
      "pre_build_output" => 6
      "moonignore_match"
      | "gitignore_match"
      | "module_exclude"
      | "module_include_omission" => 3
      _ => 0
    }
    scores[clue.path] = score + increase
  }
  let ordered = candidates.copy()
  ordered.sort_by(fn(a, b) {
    let score = scores[b].compare(scores[a])
    if score == 0 {
      lex_compare(a, b)
    } else {
      score
    }
  })
  ordered
}
