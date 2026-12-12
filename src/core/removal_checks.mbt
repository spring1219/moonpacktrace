///|
priv struct RemovalCheck {
  path : String
  drifted : Bool
  trial_index : Int32
  exit_code : Int32
}

///|
/// Link each change to an observed failed trial with exactly that change
/// absent. For a singleton the final rollback is the corresponding trial.
fn TargetReport::removal_checks(self : TargetReport) -> Array[RemovalCheck] {
  if self.status != Recovered || !self.rollback_verified {
    return []
  }
  let paths = self.recovered_files + self.replaced_drifted_files
  let by_path : Map[String, RemovalCheck] = Map([])
  for i, trial in self.trial_log {
    guard trial.added_files.length() + 1 == paths.length() &&
      !trial.passed &&
      trial.infra_error.is_empty() &&
      trial.target_zip_fetches > 0 &&
      (trial.phase.has_prefix("adaptive_") || trial.phase == "rollback") else {
      continue
    }
    let retained : Map[String, Bool] = Map([])
    for path in trial.added_files {
      retained[path] = true
    }
    let removed = paths.filter(path => !retained.contains(path))
    if removed.length() == 1 {
      let path = removed[0]
      by_path[path] = {
        path,
        drifted: self.replaced_drifted_files.contains(path),
        trial_index: i,
        exit_code: trial.exit_code,
      }
    }
  }
  let checks : Array[RemovalCheck] = []
  for path in paths {
    if by_path.get(path) is Some(check) {
      checks.push(check)
    }
  }
  checks
}

///|
fn RemovalCheck::to_json_value(self : RemovalCheck) -> Json {
  Json::object(
    Map([
      ("path", Json::string(self.path)),
      ("change", Json::string(if self.drifted { "replace" } else { "add" })),
      ("trial_index", Json::number(self.trial_index.to_double())),
      ("exit_code", Json::number(self.exit_code.to_double())),
    ]),
  )
}
