///|
#derive(Debug, Eq)
pub(all) enum DdminStep {
  Probe(Array[String])
  Done(Array[String])
  BudgetExhausted(Array[String])
}

///|
enum DdminPhase {
  Subsets
  Complements
}

///|
pub struct DdminState {
  mut current : Array[String]
  mut granularity : Int32
  mut phase : DdminPhase
  mut idx : Int32
  budget : Int32
  mut probes_issued : Int32
  seen : Map[String, Bool]
  priv mut adaptive : AdaptivePhase?
  mut active_probe : Array[String]?
  mut active_is_subset : Bool
}

///|
fn subset_key(items : Array[String]) -> String {
  let sb = StringBuilder()
  for i = 0; i < items.length(); i = i + 1 {
    if i > 0 {
      sb.write_char('\u{0000}')
    }
    sb.write_string(items[i])
  }
  sb.to_string()
}

///|
fn chunk_bounds(total : Int32, parts : Int32, idx : Int32) -> (Int32, Int32) {
  let base = total / parts
  let extra = total % parts
  let start = idx * base + (if idx < extra { idx } else { extra })
  let len = base + (if idx < extra { 1 } else { 0 })
  (start, start + len)
}

///|
fn slice_chunk(
  items : Array[String],
  parts : Int32,
  idx : Int32,
) -> Array[String] {
  let (s, e) = chunk_bounds(items.length(), parts, idx)
  let out : Array[String] = []
  for i = s; i < e; i = i + 1 {
    out.push(items[i])
  }
  out
}

///|
fn slice_complement(
  items : Array[String],
  parts : Int32,
  idx : Int32,
) -> Array[String] {
  let (s, e) = chunk_bounds(items.length(), parts, idx)
  let out : Array[String] = []
  for i = 0; i < items.length(); i = i + 1 {
    if i < s || i >= e {
      out.push(items[i])
    }
  }
  out
}

///|
pub fn DdminState::new(
  candidates : Array[String],
  budget : Int32,
  preserve_order~ : Bool = false,
) -> DdminState {
  let sorted = candidates.copy()
  if !preserve_order {
    sort_strings_lex(sorted)
  }
  let seen : Map[String, Bool] = Map([])
  // Empty set already verified failing; full set already verified passing.
  seen[""] = false
  seen[subset_key(sorted)] = true
  let gran = if sorted.length() >= 2 { 2 } else { 1 }
  {
    current: sorted,
    granularity: gran,
    phase: Subsets,
    idx: 0,
    budget,
    probes_issued: 0,
    seen,
    adaptive: None,
    active_probe: None,
    active_is_subset: true,
  }
}

///|
pub fn DdminState::probes_used(self : DdminState) -> Int32 {
  self.probes_issued
}

///|
pub fn DdminState::current_subset(self : DdminState) -> Array[String] {
  self.current.copy()
}

///|
pub fn DdminState::next_step(self : DdminState) -> DdminStep {
  if self.adaptive is Some(_) {
    return self.next_adaptive()
  }
  while true {
    if self.current.length() <= 1 {
      return Done(self.current.copy())
    }
    if self.granularity > self.current.length() {
      self.granularity = self.current.length()
    }
    match self.phase {
      Subsets => {
        if self.idx >= self.granularity {
          self.phase = Complements
          self.idx = 0
          continue
        }
        let cand = slice_chunk(self.current, self.granularity, self.idx)
        self.idx = self.idx + 1
        if cand.is_empty() || cand.length() == self.current.length() {
          continue
        }
        let key = subset_key(cand)
        if self.seen.contains(key) {
          if self.seen[key] {
            self.current = cand
            self.granularity = 2
            self.phase = Subsets
            self.idx = 0
          }
          continue
        }
        if self.probes_issued >= self.budget {
          return BudgetExhausted(self.current.copy())
        }
        self.probes_issued = self.probes_issued + 1
        self.active_probe = Some(cand)
        self.active_is_subset = true
        return Probe(cand.copy())
      }
      Complements => {
        if self.idx >= self.granularity {
          if self.granularity >= self.current.length() {
            return Done(self.current.copy())
          }
          let next_g = self.granularity * 2
          self.granularity = if next_g > self.current.length() {
            self.current.length()
          } else {
            next_g
          }
          self.phase = Subsets
          self.idx = 0
          continue
        }
        let cand = slice_complement(self.current, self.granularity, self.idx)
        self.idx = self.idx + 1
        if cand.is_empty() || cand.length() == self.current.length() {
          continue
        }
        let key = subset_key(cand)
        if self.seen.contains(key) {
          if self.seen[key] {
            self.current = cand
            let next_g = self.granularity - 1
            self.granularity = if next_g < 2 { 2 } else { next_g }
            self.phase = Subsets
            self.idx = 0
          }
          continue
        }
        if self.probes_issued >= self.budget {
          return BudgetExhausted(self.current.copy())
        }
        self.probes_issued = self.probes_issued + 1
        self.active_probe = Some(cand)
        self.active_is_subset = false
        return Probe(cand.copy())
      }
    }
  }
  Done(self.current.copy())
}

///|
pub fn DdminState::record_result(self : DdminState, passed : Bool) -> Unit {
  match self.active_probe {
    None => ()
    Some(cand) => {
      self.active_probe = None
      self.seen[subset_key(cand)] = passed
      if self.adaptive is Some(phase) {
        self.advance_adaptive(phase, cand, passed)
      } else if passed {
        self.current = cand
        if self.active_is_subset {
          self.granularity = 2
        } else {
          let next_g = self.granularity - 1
          self.granularity = if next_g < 2 { 2 } else { next_g }
        }
        self.phase = Subsets
        self.idx = 0
      }
    }
  }
}
