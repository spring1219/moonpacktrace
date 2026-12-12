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
      Probe(sub) =>
        state.record_result(sub.contains("120") && sub.contains("925"))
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
  fn mask(sub : Array[String]) -> Int32 {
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

///|
test "adaptive detects adjacent boundaries and fits dense changes in the default budget" {
  let paths = Array::makei(16, i => i.to_string())
  let state = DdminState::adaptive(paths, Map([]), "", 40)
  let checked : Map[String, Bool] = Map([])
  while true {
    match state.next_step() {
      Probe(sub) => {
        if sub.length() == 15 {
          let absent = paths.filter(path => !sub.contains(path))
          assert_eq(absent.length(), 1)
          checked[absent[0]] = true
        }
        state.record_result(false)
      }
      Done(result) => {
        assert_eq(result, paths)
        assert_eq(checked.length(), 16)
        break
      }
      BudgetExhausted(_) => fail("dense changes exhausted default budget")
    }
  }
}

///|
test "adaptive resumes bisection when an adjacent omission succeeds" {
  let paths = Array::makei(128, i => i.to_string())
  let state = DdminState::adaptive(paths, Map([]), "", 32)
  let mut resumed = false
  while true {
    match state.next_step() {
      Probe(sub) => {
        let passed = sub.contains("5") &&
          sub.contains("126") &&
          sub.contains("127")
        if passed && state.probe_phase() == "adaptive_neighbor" {
          resumed = true
        }
        state.record_result(passed)
      }
      Done(result) => {
        assert_true(resumed)
        assert_eq(result, ["5", "126", "127"])
        break
      }
      BudgetExhausted(_) => fail("failed to resume sparse search")
    }
  }
}

///|
test "diagnostic matching respects ASCII identifier boundaries in large generated files" {
  let payload = "A".repeat(1024 * 1024)
  let files : Map[String, Bytes] = Map([
    ("a.mbt", b"fn required_value_extra() -> Int { 1 }"),
    ("b.mbt", b"notfn required_value"),
    (
      "c.mbt",
      @utf8.encode(
        "let blob = \"" + payload + "\"\n// 字体\nfn required_value",
      ),
    ),
    ("d.mbt", b"fn\xffrequired_value"),
  ])
  let ranked = rank_candidates(
    ["a.mbt", "b.mbt", "c.mbt", "d.mbt"],
    files,
    [],
    "native",
    "The identifier required_value is unbound.",
  )
  assert_eq(ranked, ["c.mbt", "d.mbt", "a.mbt", "b.mbt"])
}
