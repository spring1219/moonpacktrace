///|
// Follow the escaping rules in GitHub's actions/toolkit workflow commands.
fn escape_github_annotation(text : String, property~ : Bool = false) -> String {
  let out = StringBuilder()
  for ch in text.to_array() {
    match ch {
      '%' => out.write_string("%25")
      '\r' => out.write_string("%0D")
      '\n' => out.write_string("%0A")
      ':' if property => out.write_string("%3A")
      ',' if property => out.write_string("%2C")
      _ => out.write_char(ch)
    }
  }
  out.to_string()
}

///|
fn print_github_annotation(
  level : String,
  message : String,
  file~ : String = "",
  line~ : Int32? = None,
) -> Unit {
  let location = if file.is_empty() {
    ""
  } else {
    let prop = " file=" + escape_github_annotation(file, property=true)
    match line {
      Some(number) => prop + ",line=" + number.to_string()
      None => prop
    }
  }
  println("::" + level + location + "::" + escape_github_annotation(message))
}

///|
async fn github_tree_prefix(tree : String) -> String? {
  guard @env.get_env_var("GITHUB_WORKSPACE") is Some(workspace) else {
    return Some("")
  }
  let (root, source) = try {
    let root = @fs.realpath(workspace).replace_all(old="\\", new="/")
    let source = @fs.realpath(tree).replace_all(old="\\", new="/")
    (root, source)
  } catch {
    _ => return None
  }
  if source == root {
    return Some("")
  }
  if @core.is_safe_tree_target(root, source) && source.length() > root.length() {
    let start = if root.has_suffix("/") {
      root.length()
    } else {
      root.length() + 1
    }
    return Some(source[start:].to_owned() + "/")
  }
  None
}

///|
fn print_report_annotations(
  report : @core.DiagnosisReport,
  pack_gate : Bool,
  tree_prefix : String?,
) -> Unit {
  if pack_gate {
    let (code, status) = report.pack_gate_result()
    if code == 0 {
      return
    }
    print_github_annotation(
      "error",
      "MoonPackTrace blocked publication (" +
      status +
      "). See report.md for details.",
    )
  }
  for target in report.targets {
    let summary = "MoonPackTrace " +
      target.target +
      ": " +
      target.status.as_str()
    match target.status {
      @core.TargetStatus::OriginalAlreadyPasses => ()
      @core.TargetStatus::Recovered =>
        print_github_annotation(
          "warning",
          summary + ". A recovery was verified for this downstream case.",
        )
      _ => print_github_annotation("error", summary + ". " + target.detail)
    }
  }
  let limit = 5
  let hints = report.remediation_hints
  for i = 0; i < hints.length() && i < limit; i = i + 1 {
    let hint = hints[i]
    let message = hint.path + ": " + hint.suggestion
    match tree_prefix {
      Some(prefix) =>
        print_github_annotation(
          "warning",
          message,
          file=prefix + hint.source_file,
          line=hint.line,
        )
      None => print_github_annotation("warning", message)
    }
  }
  if hints.length() > limit {
    let remaining = (hints.length() - limit).to_string()
    print_github_annotation(
      "warning",
      remaining + " more packaging checks are listed in report.md.",
    )
  }
}
