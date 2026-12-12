///|
priv enum AdaptivePhase {
  Focus(Int32)
  // Failing prefix length, retained suffix length, and whether the remaining
  // prefix still touches the previous boundary (no successful cut since).
  Bisect(Int32, Int32, Bool)
  Neighbor(Int32)
  Trim(Int32)
}

///|
/// Prioritize direct diagnostic evidence only. Keep all other files in their
/// original order, even when packaging rules point at unrelated files.
pub fn DdminState::adaptive(
  candidates : Array[String],
  files : Map[String, Bytes],
  failure : String,
  budget : Int32,
) -> DdminState {
  let scores = diagnostic_scores(candidates, files, failure)
  let order : Array[String] = []
  let rest : Array[String] = []
  for path in candidates {
    if scores[path] > 0 {
      order.push(path)
    } else {
      rest.push(path)
    }
  }
  let focus = order.length()
  order.append(rest[:])
  let state = DdminState::new(order, budget, preserve_order=true)
  state.adaptive = if focus > 0 && focus < order.length() {
    Some(Focus(focus))
  } else {
    Some(Bisect(0, 0, false))
  }
  state
}

///|
fn DdminState::advance_adaptive(
  self : DdminState,
  phase : AdaptivePhase,
  probe : Array[String],
  passed : Bool,
) -> Unit {
  if passed {
    self.current = probe
  }
  self.adaptive = Some(
    match phase {
      Focus(n) => Bisect(if passed { 0 } else { n }, 0, false)
      Bisect(lower, kept, adjacent) =>
        if passed {
          Bisect(lower, kept, false)
        } else {
          Bisect(probe.length() - kept, kept, adjacent)
        }
      Neighbor(kept) =>
        if passed {
          Bisect(-1, kept, false)
        } else {
          Neighbor(kept + 1)
        }
      Trim(i) => Trim(if passed { 0 } else { i + 1 })
    },
  )
}

///|
fn DdminState::next_adaptive(self : DdminState) -> DdminStep {
  while self.adaptive is Some(phase) {
    let current = self.current
    let size = current.length()
    if size <= 1 {
      break
    }
    let probe = match phase {
      Focus(n) => current[:n].to_owned()
      Bisect(lower, kept, adjacent) => {
        let upper = size - kept
        if upper == 0 {
          // Earlier boundary files can become redundant after other deletions.
          self.adaptive = Some(Trim(0))
          continue
        }
        if upper == lower + 1 {
          // The last prefix file flipped the result in this context. Retain it
          // for now and test the new suffix alone (-1 means not yet tested).
          self.adaptive = if adjacent {
            Some(Neighbor(kept + 1))
          } else {
            Some(Bisect(-1, kept + 1, true))
          }
          continue
        }
        let mid = if lower < 0 { 0 } else { lower + (upper - lower) / 2 }
        let subset = current[:mid].to_owned()
        subset.append(current[upper:])
        subset
      }
      Neighbor(kept) => {
        // Adjacent boundaries suggest a dense region. Each failed omission
        // also supplies one of the final single-change checks.
        if kept == size {
          self.adaptive = Some(Trim(0))
          continue
        }
        let subset = current[:size - kept - 1].to_owned()
        subset.append(current[size - kept:])
        subset
      }
      Trim(i) => {
        if i == size {
          break
        }
        let subset = current[:i].to_owned()
        subset.append(current[i + 1:])
        subset
      }
    }
    // All successful probes strictly shrink current. A smaller cached probe
    // can therefore only be a failure, and consumes no additional budget.
    if self.seen.contains(subset_key(probe)) {
      self.advance_adaptive(phase, probe, false)
      continue
    }
    if self.probes_issued >= self.budget {
      return BudgetExhausted(current.copy())
    }
    self.probes_issued += 1
    self.active_probe = Some(probe)
    return Probe(probe.copy())
  }
  Done(self.current.copy())
}

///|
pub fn DdminState::probe_phase(self : DdminState) -> String {
  match self.adaptive {
    Some(Focus(_)) => "adaptive_focus"
    Some(Bisect(_, _, _)) => "adaptive_bisect"
    Some(Neighbor(_)) => "adaptive_neighbor"
    Some(Trim(_)) => "adaptive_trim"
    None => "ddmin_probe"
  }
}
