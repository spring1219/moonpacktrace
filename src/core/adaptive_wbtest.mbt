///|
test "adaptive focuses on direct evidence, counts probes and checks each deletion" {
  let files : Map[String, Bytes] = Map([
    ("x.mbt", b"fn required_symbol() -> Int { 1 }"),
    ("other.mbt", b"fn unrelated() -> Int { 2 }"),
  ])
  let candidates = ["a", "other.mbt", "x.mbt", "y.c", "z"]
  let failure = "required_symbol is unbound\nmissing 'y.c'"
  let state = DdminState::adaptive(candidates, files, failure, 3)
  assert_eq(state.next_step(), Probe(["x.mbt", "y.c"]))
  state.record_result(true)
  for _ in 0..<2 {
    guard state.next_step() is Probe(sub) else { fail("expected deletion") }
    assert_eq(sub.length(), 1)
    state.record_result(false)
  }
  assert_eq(state.next_step(), Done(["x.mbt", "y.c"]))
  assert_eq(state.probes_used(), 3)
  let tight = DdminState::adaptive(candidates, files, failure, 1)
  assert_eq(tight.next_step(), Probe(["x.mbt", "y.c"]))
  tight.record_result(true)
  assert_eq(tight.next_step(), BudgetExhausted(["x.mbt", "y.c"]))
  assert_eq(tight.probes_used(), 1)
  assert_eq(DdminState::adaptive(["x"], files, "", 0).next_step(), Done(["x"]))
}

///|
test "adaptive bisects a sparse case even after a false diagnostic lead" {
  let paths = Array::makei(1024, i => i.to_string())
  let state = DdminState::adaptive(paths, Map([]), "missing '17'", 24)
  while true {
    match state.next_step() {
      Probe(sub) => state.record_result(sub.contains("120") && sub.contains("925"))
      Done(result) => {
        assert_eq(result, ["120", "925"])
        break
      }
      BudgetExhausted(_) => fail("sparse search exceeded budget")
    }
  }
}

///|
test "adaptive checks all four-file oracles including non-monotone recovery" {
  // Empty always fails and full always passes. Enumerate the other 14 bits.
  let paths = ["a", "b", "c", "d"]
  fn mask(sub : Array[String]) -> Int {
    let mut bits = 0
    for i, p in paths {
      if sub.contains(p) {
        bits = bits | (1 << i)
      }
    }
    bits
  }
  for outcomes in 0..<(1 << 14) {
    let passes = (outcomes << 1) | (1 << 15)
    let state = DdminState::adaptive(paths, Map([]), "", 14)
    let mut seen = 1 | (1 << 15)
    let mut last_pass = 15
    while true {
      match state.next_step() {
        Probe(sub) => {
          let id = mask(sub)
          assert_eq(seen & (1 << id), 0)
          seen = seen | (1 << id)
          let passed = (passes & (1 << id)) != 0
          if passed {
            last_pass = id
          }
          state.record_result(passed)
        }
        Done(result) => {
          let id = mask(result)
          assert_eq(id, last_pass)
          for i in 0..<4 {
            if (id & (1 << i)) != 0 {
              let deletion = 1 << (id - (1 << i))
              assert_true((seen & deletion) != 0)
              assert_eq(passes & deletion, 0)
            }
          }
          break
        }
        BudgetExhausted(_) => fail("repeated a subset")
      }
    }
  }
}
