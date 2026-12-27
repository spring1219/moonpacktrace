///|
test "sha256 matches standard FIPS 180-4 vectors" {
  assert_eq(
    sha256_hex(b""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_eq(
    sha256_hex(b"abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
  )
  assert_eq(
    sha256_hex(b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
}

///|
test "path normalization rejects unsafe paths and filters noise" {
  assert_eq(normalize_rel_path("src/a.mbt"), Ok("src/a.mbt"))
  assert_eq(normalize_rel_path("./src\\sub\\b.mbt"), Ok("src/sub/b.mbt"))
  assert_true(normalize_rel_path("../secret.txt") is Err(_))
  assert_true(normalize_rel_path("src/../../etc/passwd") is Err(_))
  assert_true(normalize_rel_path("/etc/passwd") is Err(_))
  assert_true(normalize_rel_path("C:\\Windows\\win.ini") is Err(_))
  assert_true(is_noise_path("_build/native/out.o"))
  assert_true(is_noise_path(".mooncakes/foo/bar"))
  assert_true(is_noise_path(".git/HEAD"))
  assert_false(is_noise_path("src/generated/font_data.mbt"))
  assert_true(is_safe_tree_target("/tmp/tree", "/tmp/tree/src/a.mbt"))
  assert_false(is_safe_tree_target("/tmp/tree", "/tmp/tree2/src/a.mbt"))
  assert_true(is_safe_tree_target("E:\\work\\tree", "e:/work/tree/src/a.mbt"))
  assert_false(is_safe_tree_target("E:\\work\\tree", "E:\\outside\\secret.txt"))
}

///|
test "manifest parser and index jsonl patcher" {
  let mod_text =
    #|name = "demo/sample"
    #|version = "0.2.0"
    #|import {
    #|  "moonbitlang/async@0.22.10", // comment
    #|  "demo/helper@0.1.0",
    #|}
  let m = parse_moon_mod(mod_text).unwrap()
  assert_eq(m.name, "demo/sample")
  assert_eq(m.version, "0.2.0")
  assert_eq(m.imports.length(), 2)
  assert_eq(split_module_name(m.name), Ok(("demo", "sample")))
  let old_idx = "{\"name\":\"demo/sample\",\"version\":\"0.1.0\",\"checksum\":\"aaa\"}\n{\"name\":\"demo/sample\",\"version\":\"0.2.0\",\"checksum\":\"old\"}\n"
  let patched = patch_index_jsonl(Some(old_idx), m, "newsha256")
  assert_true(patched.contains("\"checksum\":\"aaa\""))
  assert_true(patched.contains("\"checksum\":\"newsha256\""))
  assert_false(patched.contains("\"checksum\":\"old\""))
  assert_true(patched.contains("\"demo/helper\":\"0.1.0\""))
}

///|
test "archive diff separates missing from content drifted and refuses overwrite" {
  let base_archive = @zip.Archive::empty()
  let f1 = @file.File::deflate_of_bytes(
    b"name = \"demo/a\"\nversion = \"0.1.0\"\n", 0, 34,
  )
  let m1 = @member.Member::make(
    @fpath.Fpath("moon.mod"),
    @member.MemberKind::File(f1),
    mtime=@member.dos_epoch,
  )
  let f2 = @file.File::deflate_of_bytes(b"old_bytes", 0, 9)
  let m2 = @member.Member::make(
    @fpath.Fpath("src/gen.mbt"),
    @member.MemberKind::File(f2),
    mtime=@member.dos_epoch,
  )
  base_archive.add(m1)
  base_archive.add(m2)
  let orig_bytes = base_archive.to_bytes()
  let snap = inspect_zip_bytes(orig_bytes).unwrap()
  let tree : Map[String, Bytes] = Map([])
  tree["moon.mod"] = b"name = \"demo/a\"\nversion = \"0.1.0\"\n"
  tree["src/gen.mbt"] = b"new_bytes"
  tree["src/missing_a.mbt"] = b"pub fn a() -> Int { 1 }"
  tree["src/missing_b.mbt"] = b"pub fn b() -> Int { 2 }"
  let diff = compute_tree_diff(snap, tree, ["_build/x"], ["tree:link -> /etc"])
  assert_eq(diff.missing_candidates, ["src/missing_a.mbt", "src/missing_b.mbt"])
  assert_eq(diff.content_drifted_paths, ["src/gen.mbt"])
  assert_eq(diff.identical_paths, ["moon.mod"])
  assert_eq(diff.excluded_noise_paths, ["_build/x"])
  assert_eq(diff.rejected_unsafe_paths, ["tree:link -> /etc"])
  // Refuses overwriting drifted existing entry in missing-only helper
  let bad = build_patched_zip(orig_bytes, [("src/gen.mbt", b"new_bytes")])
  assert_true(bad is Err(_))
  // Opt-in replacement helper updates existing entry and refuses adding non-existent via replacements
  let (rep_bytes, _) = build_patched_zip_with_replacements(
    orig_bytes,
    [("src/missing_a.mbt", b"pub fn a() -> Int { 1 }")],
    [("src/gen.mbt", b"new_bytes")],
  ).unwrap()
  let rep_snap = inspect_zip_bytes(rep_bytes).unwrap()
  assert_eq(rep_snap.entries["src/gen.mbt"], b"new_bytes")
  assert_eq(rep_snap.entries["src/missing_a.mbt"], b"pub fn a() -> Int { 1 }")
  assert_true(
    build_patched_zip_with_replacements(orig_bytes, [], [
      ("src/does_not_exist.mbt", b"x"),
    ])
    is Err(_),
  )
  // Deterministic repack on missing-only additions
  let (p1, s1) = build_patched_zip(orig_bytes, [
    ("src/missing_b.mbt", b"pub fn b() -> Int { 2 }"),
    ("src/missing_a.mbt", b"pub fn a() -> Int { 1 }"),
  ]).unwrap()
  let (p2, s2) = build_patched_zip(orig_bytes, [
    ("src/missing_a.mbt", b"pub fn a() -> Int { 1 }"),
    ("src/missing_b.mbt", b"pub fn b() -> Int { 2 }"),
  ]).unwrap()
  assert_eq(s1, s2)
  assert_eq(p1, p2)
}

///|
test "ddmin recovers dual coupled missing files among decoys and respects budget" {
  let cands : Array[String] = []
  for i = 0; i < 20; i = i + 1 {
    cands.push("src/decoy_" + i.to_string() + ".mbt")
  }
  cands.push("src/secret_alpha.mbt")
  cands.push("src/secret_beta.mbt")
  let state = DdminState::new(cands, 40)
  let mut final_res : Array[String] = []
  while true {
    match state.next_step() {
      Probe(sub) => {
        let has_a = sub.contains("src/secret_alpha.mbt")
        let has_b = sub.contains("src/secret_beta.mbt")
        state.record_result(has_a && has_b)
      }
      Done(res) => {
        final_res = res
        break
      }
      BudgetExhausted(_) => fail("unexpected budget exhaustion")
    }
  }
  assert_eq(final_res, ["src/secret_alpha.mbt", "src/secret_beta.mbt"])
  assert_true(state.probes_used() <= 30)

  // Tight budget must report BudgetExhausted, never Done
  let tight = DdminState::new(cands, 2)
  let mut exhausted = false
  while true {
    match tight.next_step() {
      Probe(sub) => {
        let has_a = sub.contains("src/secret_alpha.mbt")
        let has_b = sub.contains("src/secret_beta.mbt")
        tight.record_result(has_a && has_b)
      }
      Done(_) => fail("should not finish within budget 2")
      BudgetExhausted(_) => {
        exhausted = true
        break
      }
    }
  }
  assert_true(exhausted)
}

///|
test "diagnostic signature strips temp paths and matches rollback" {
  let sig1 = extract_error_signature(
    255,
    "",
    "Error at /tmp/run-1/consumer/main.mbt:3:1: unbound ident foo (http://127.0.0.1:51234)\r\nFinished in 0.41s",
    ["/tmp/run-1/consumer", "/tmp/run-1"],
  )
  let sig2 = extract_error_signature(
    255,
    "",
    "Error at E:\\work\\run-9\\consumer\\main.mbt:3:1: unbound ident foo (http://127.0.0.1:60001)\nFinished in 0.88s",
    ["E:\\work\\run-9\\consumer", "E:\\work\\run-9"],
  )
  assert_true(rollback_matches(255, sig1, 255, sig2))
  assert_false(rollback_matches(255, sig1, 0, sig2))
}

///|
test "regression: 45 shared prefix lines + different failure after line 45 must not match" {
  let prefix = StringBuilder()
  for i = 0; i < 45; i = i + 1 {
    prefix.write_string("info: building module step " + i.to_string() + "\n")
  }
  let p = prefix.to_string()
  let sig_a = extract_error_signature(
    255,
    "",
    p + "Error: unbound identifier alpha_fn (12ms)",
    [],
  )
  let sig_b = extract_error_signature(
    255,
    "",
    p + "Error: unbound identifier beta_fn (12ms)",
    [],
  )
  assert_false(rollback_matches(255, sig_a, 255, sig_b))
  // Error line with duration must NOT be dropped: different error with ms) still differs
  let sig_c = extract_error_signature(
    255,
    "",
    "Error: timeout exceeded (10ms) in alpha",
    [],
  )
  let sig_d = extract_error_signature(
    255,
    "",
    "Error: timeout exceeded (99ms) in beta",
    [],
  )
  assert_false(rollback_matches(255, sig_c, 255, sig_d))
  // Same error with only different elapsed time matches
  let sig_e = extract_error_signature(
    255,
    "",
    "Error: timeout exceeded (10ms) in alpha",
    [],
  )
  let sig_f = extract_error_signature(
    255,
    "",
    "Error: timeout exceeded (42ms) in alpha",
    [],
  )
  assert_true(rollback_matches(255, sig_e, 255, sig_f))
  // Parallel MSVC .c filename echo order on stdout must not cause false rollback mismatch
  let sig_m1 = extract_error_signature(
    1,
    "openssl.c\nkqueue.c\nruntime.c\n",
    "Error: [4021] unbound foo",
    [],
  )
  let sig_m2 = extract_error_signature(
    1,
    "kqueue.c\nruntime.c\nopenssl.c\n",
    "Error: [4021] unbound foo",
    [],
  )
  assert_true(rollback_matches(1, sig_m1, 1, sig_m2))
}

///|
test "regression: reject traversal in module name, version, imports, and registry path" {
  assert_true(split_module_name("../bad") is Err(_))
  assert_true(split_module_name("good/..") is Err(_))
  assert_true(split_module_name("./bad/pkg") is Err(_))
  assert_true(split_module_name("bad\\owner/pkg") is Err(_))
  assert_true(validate_version_str("../0.1.0") is Err(_))
  assert_true(validate_version_str("0.1.0/../../x") is Err(_))
  assert_true(
    parse_moon_mod("name = \"../bad\"\nversion = \"0.1.0\"\n") is Err(_),
  )
  assert_true(
    parse_moon_mod(
      "name = \"ok/pkg\"\nversion = \"0.1.0\"\nimport { \"../evil@0.1.0\" }\n",
    )
    is Err(_),
  )
  assert_true(validate_registry_zip_rel_path("../etc/passwd.zip") is Err(_))
  assert_true(validate_registry_zip_rel_path("a/b/../0.1.0.zip") is Err(_))
  assert_eq(
    validate_registry_zip_rel_path("demo/pkg/0.1.0.zip"),
    Ok(("demo", "pkg", "0.1.0")),
  )
}

///|
test "regression: reject duplicate or normalized-colliding ZIP entries" {
  let a = @zip.Archive::empty()
  let f_mod = @file.File::deflate_of_bytes(
    b"name = \"demo/dup\"\nversion = \"0.1.0\"\n", 0, 36,
  )
  a.add(
    @member.Member::make(
      @fpath.Fpath("moon.mod"),
      @member.MemberKind::File(f_mod),
      mtime=@member.dos_epoch,
    ),
  )
  let f1 = @file.File::deflate_of_bytes(b"v1", 0, 2)
  let f2 = @file.File::deflate_of_bytes(b"v2", 0, 2)
  a.add(
    @member.Member::make(
      @fpath.Fpath("src/x.mbt"),
      @member.MemberKind::File(f1),
      mtime=@member.dos_epoch,
    ),
  )
  a.add(
    @member.Member::make(
      @fpath.Fpath("src/./x.mbt"),
      @member.MemberKind::File(f2),
      mtime=@member.dos_epoch,
    ),
  )
  let snap = inspect_zip_bytes(a.to_bytes()).unwrap()
  assert_false(snap.unsafe_paths.is_empty())
  assert_true(
    build_patched_zip(a.to_bytes(), [("src/new.mbt", b"ok")]) is Err(_),
  )

  // Real ZIP containing parent traversal `../evil.mbt` must also be flagged unsafe
  let (trav_bytes, _) = build_zip_from_entries([
    ("moon.mod", b"name = \"demo/trav\"\nversion = \"0.1.0\"\n"),
    ("../evil.mbt", b"bad"),
  ]).unwrap()
  let trav_snap = inspect_zip_bytes(trav_bytes).unwrap()
  assert_false(trav_snap.unsafe_paths.is_empty())
  assert_true(build_patched_zip(trav_bytes, [("src/a.mbt", b"ok")]) is Err(_))
}

///|
test "report json roundtrip preserves fields" {
  let rep : DiagnosisReport = {
    schema_version: "1.1",
    tool_version: "0.2.0",
    diagnosis_mode: "missing-or-drifted",
    search_strategy: "guided",
    workspace_warnings: ["Example workspace warning"],
    scope_note: "fixed case only",
    module_name: "demo/pkg",
    module_version: "0.1.0",
    zip_path: "pkg.zip",
    tree_path: "tree",
    consumer_path: "consumer",
    consumer_tree: Some(
      ConsumerTreeEvidence::from_bytes(
        Map([("check.mbt", b"example")]),
        Map([]),
      ),
    ),
    original_zip_sha256: "abc123",
    budget: 40,
    repeat: 2,
    missing_candidates: ["a.mbt", "b.mbt"],
    content_drifted_paths: ["gen.mbt"],
    excluded_noise_paths: ["_build/x"],
    rejected_unsafe_paths: [],
    packaging_clues: [
      {
        path: "a.mbt",
        clue_kind: "gitignore_match",
        source_file: ".gitignore",
        line: Some(3),
        rule: "*.mbt",
        note: "clue",
      },
    ],
    remediation_hints: [],
    targets: [
      {
        target: "wasm-gc",
        consumer_cmd: "moon run . --target wasm-gc",
        consumer_target_verified: true,
        status: Recovered,
        detail: "ok",
        recovered_files: ["a.mbt", "b.mbt"],
        replaced_drifted_files: ["gen.mbt"],
        unconverged_passing_subset: [],
        recovered_zip_sha256: "def456",
        original_exit_code: 255,
        original_error_signature: "exit=255\nunbound",
        rollback_verified: true,
        trials_used: 5,
        cold_installs: 10,
        repro_commands: ["moonpacktrace replay --report report.json"],
        trial_log: [],
      },
    ],
  }
  let rep = {
    ..rep,
    remediation_hints: collect_remediation_hints(rep.packaging_clues),
  }
  let text = rep.to_json_string()
  let parsed = parse_report_json(text).unwrap()
  assert_eq(parsed, rep)
  assert_eq(parsed.overall_exit_code(), 0)
  assert_true(parsed.render_markdown().contains(".gitignore:3"))
  assert_true(parsed.render_markdown().contains("Suggested Packaging Checks"))
  for
    invalid in [
      ("repeat", Json::number(1.7)),
      ("repeat", Json::number(0.0)),
      ("budget", Json::number(2147483648.0)),
      ("diagnosis_mode", Json::string("unknown")),
      ("search_strategy", Json::string("unknown")),
    ] {
    let bad = rep.to_json_value()
    guard bad is Object(obj) else { fail("expected report object") }
    obj[invalid.0] = invalid.1
    assert_true(parse_report_json(bad.stringify()) is Err(_))
  }
  let legacy = rep.to_json_value()
  guard legacy is Object(fields) else { fail("expected report object") }
  fields.remove("remediation_hints")
  guard fields["packaging_clues"] is Array(items) && items[0] is Object(clue) else {
    fail("expected a serialized clue")
  }
  clue.remove("line")
  let legacy_report = parse_report_json(legacy.stringify()).unwrap()
  assert_eq(legacy_report.packaging_clues[0].line, None)
  assert_true(legacy_report.remediation_hints.is_empty())

  let trial : TrialRecord = {
    phase: "adaptive_neighbor",
    added_files: ["b.mbt", "a.mbt"],
    zip_sha256: "abc",
    exit_code: 1,
    passed: false,
    target_zip_fetches: 1,
    infra_error: "",
    signature_preview: "failed",
  }
  let adaptive = {
    ..rep,
    schema_version: "1.2",
    search_strategy: "adaptive",
    targets: [{ ..rep.targets[0], trial_log: [trial], }],
  }
  let restored = parse_report_json(adaptive.to_json_string()).unwrap()
  assert_eq(restored.targets[0].trial_log, [trial])
  assert_eq(restored.to_json_string(), adaptive.to_json_string())
  assert_true(
    restored
    .render_markdown()
    .contains("Restoring original bytes for `gen.mbt` failed"),
  )
  assert_false(restored.render_markdown().contains("Not Replaced"))
  guard adaptive.to_json_value() is Object(root) &&
    root["targets"] is Array(entries) &&
    entries[0] is Object(entry) else {
    fail("expected adaptive report")
  }
  entry["removal_checks"] = Json::array([])
  assert_true(
    parse_report_json(Json::object(root).stringify()) is Err(msg) &&
    msg.contains("removal_checks"),
  )
  entry.remove("removal_checks")
  assert_eq(
    parse_report_json(Json::object(root).stringify()).unwrap(),
    restored,
  )
  guard fields["targets"] is Array(targets) && targets[0] is Object(target) else {
    fail("expected a target")
  }
  target.remove("trial_log")
  assert_true(
    parse_report_json(legacy.stringify()).unwrap().targets[0].trial_log.is_empty(),
  )
  target["trial_log"] = Json::array([Json::string("invalid")])
  assert_true(
    parse_report_json(legacy.stringify()) is Err(msg) &&
    msg.contains("trial_log"),
  )
}

///|
test "packaging clues detect gitignore, moonignore negation, pre-build, native-stub, and target suffixes" {
  let tree : Map[String, Bytes] = Map([])
  tree[".gitignore"] = b"# Keep local outputs\r\n\r\n*_gen.mbt\r\n!keep_gen.mbt\r\ngenerated/\r\n"
  tree[".moonignore"] = b"assets/*.dat\n"
  tree["fonts/moon.pkg"] = b"options(\n  \"pre-build\": [{\"command\": \"gen\", \"output\": \"fonts_wasm_gen.mbt\"}],\n  \"native-stub\": [\"fonts_gen.c\"]\n)\n"
  tree["fonts/fonts_wasm_gen.mbt"] = b"pub let x = 1\n"
  tree["fonts/fonts_gen.c"] = b"int x = 1;\n"
  tree["keep_gen.mbt"] = b"pub let k = 1\n"
  tree["generated/table.mbt"] = b"pub let t = 1\n"
  tree["assets/data.dat"] = b"bin"
  let clues = collect_packaging_clues(tree, [
    "fonts/fonts_wasm_gen.mbt", "fonts/fonts_gen.c", "keep_gen.mbt", "generated/table.mbt",
    "assets/data.dat",
  ])
  let has_clue = fn(path : String, kind : String) -> Bool {
    for c in clues {
      if c.path == path && c.clue_kind == kind {
        return true
      }
    }
    false
  }
  assert_true(has_clue("fonts/fonts_wasm_gen.mbt", "gitignore_match"))
  assert_true(has_clue("fonts/fonts_wasm_gen.mbt", "pre_build_output"))
  assert_true(has_clue("fonts/fonts_gen.c", "native_stub"))
  assert_true(has_clue("fonts/fonts_gen.c", "target_specific_file"))
  assert_false(has_clue("keep_gen.mbt", "gitignore_match"))
  assert_true(has_clue("generated/table.mbt", "gitignore_match"))
  assert_true(has_clue("assets/data.dat", "moonignore_match"))
  assert_true(
    clues.any(c => {
      c.clue_kind == "gitignore_match" &&
      c.path == "fonts/fonts_wasm_gen.mbt" &&
      c.line == Some(3)
    }),
  )
  assert_true(clues.any(c => c.clue_kind == "native_stub" && c.line == Some(3)))
  assert_true(
    clues.any(c => c.clue_kind == "target_specific_file" && c.line is None),
  )
  assert_true(
    collect_remediation_hints(clues).any(h => {
      h.action == "include_generated_output" &&
      h.source_file == "fonts/moon.pkg" &&
      h.line == Some(2)
    }),
  )
}

///|
test "regression: large 400KB binary/source payload roundtrips cleanly via ZIP STORE" {
  let big_len = 400000
  let big = Bytes::makei(big_len, fn(i) {
    ((i * 31 + (i >> 7)) & 0xff).to_byte()
  })
  let (base_bytes, _) = build_zip_from_entries([
    ("moon.mod", b"name = \"demo/big\"\nversion = \"0.1.0\"\n"),
    ("old.bin", b"old"),
  ]).unwrap()
  let (patched, sha1) = build_patched_zip(base_bytes, [("fonts_gen.bin", big)]).unwrap()
  let snap = inspect_zip_bytes(patched).unwrap()
  assert_eq(snap.entries["fonts_gen.bin"].length(), big_len)
  assert_eq(sha256_hex(snap.entries["fonts_gen.bin"]), sha256_hex(big))
  let (patched2, sha2) = build_patched_zip_with_replacements(
    base_bytes,
    [("fonts_gen.bin", big)],
    [("old.bin", big)],
  ).unwrap()
  let snap2 = inspect_zip_bytes(patched2).unwrap()
  assert_eq(sha256_hex(snap2.entries["old.bin"]), sha256_hex(big))
  assert_true(sha1 != sha2)
}

///|
test "reused ZIP members preserve STORE bytes across replacement and restoration" {
  let (original, _) = build_zip_from_entries([
    ("z.mbt", b"original"),
    ("a.mbt", b"keep"),
  ]).unwrap()
  let patcher = ZipPatcher::new(inspect_zip_bytes(original).unwrap())
  let (restored, restored_sha) = build_zip_from_entries([
    ("a.mbt", b"keep"),
    ("b.mbt", b"add"),
    ("z.mbt", b"original"),
  ]).unwrap()
  let (replaced, replaced_sha) = build_zip_from_entries([
    ("a.mbt", b"keep"),
    ("b.mbt", b"add"),
    ("z.mbt", b"replace"),
  ]).unwrap()
  assert_eq(
    patcher.build([("b.mbt", b"add")], []).unwrap(),
    (restored, restored_sha),
  )
  assert_eq(
    patcher.build([("b.mbt", b"add")], [("z.mbt", b"replace")]).unwrap(),
    (replaced, replaced_sha),
  )
  assert_eq(
    patcher.build([("b.mbt", b"add")], []).unwrap(),
    (restored, restored_sha),
  )
}

///|
test "cross-platform fingerprints normalize the complete temporary path" {
  let linux = "Error: <TMP>/.mooncakes/demo/test/source/file name.mbt:3:1: unknown symbol\\literal\n"
  let windows = "Error: C:\\Temp\\trial/.mooncakes\\demo\\test\\source\\file name.mbt:3:1: unknown symbol\\literal\r\n"
  let windows_paths = ["C:\\Temp\\trial"]
  let linux_sig = extract_error_signature(255, "", linux, [])
  assert_eq(normalize_diagnostic(linux, []), linux.trim().to_owned())
  assert_eq(extract_error_signature(255, "", windows, windows_paths), linux_sig)
  let old_windows = legacy_error_signatures(255, "", windows, windows_paths)[0]
  assert_true(legacy_error_signatures(255, "", linux, []).contains(old_windows))
  assert_false(
    legacy_error_signatures(255, "", linux + "different final error", []).contains(
      old_windows,
    ),
  )
}

///|
test "guided order combines observed declarations, paths and target metadata" {
  let files : Map[String, Bytes] = Map([
    ("a_decoy.mbt", b"fn unrelated() -> Int { 0 }"),
    ("mid.c", b"int backend_data;"),
    ("z_helper.mbt", b"pub fn absent_symbol() -> Int { 9 }"),
  ])
  let candidates = ["a_decoy.mbt", "mid.c", "z_helper.mbt"]
  let ranked = rank_candidates(
    candidates,
    files,
    [],
    "wasm-gc",
    "The value identifier absent_symbol is unbound.",
  )
  assert_eq(ranked, ["z_helper.mbt", "a_decoy.mbt", "mid.c"])
  assert_eq(
    DdminState::new(ranked, 8, preserve_order=true).current_subset(),
    ranked,
  )
  assert_eq(DdminState::new(ranked, 8).current_subset(), candidates)
  assert_eq(
    rank_candidates(
      candidates,
      files,
      [],
      "native",
      "input <TMP>/mid.c missing",
    )[0],
    "mid.c",
  )
}

///|
test "guided order recognizes all supported type and trait declarations" {
  let files : Map[String, Bytes] = Map([
    ("a_decoy.mbt", b"pub let Unrelated = 0"),
    (
      "z_declarations.mbt", b"pub(all) struct Record {}\nenum Variant {}\ntype Model Int\nsuberror ReadError\npub trait Reader {}\ntypealias Alias = Int",
    ),
  ])
  let candidates = ["a_decoy.mbt", "z_declarations.mbt"]
  for name in ["Record", "Variant", "Model", "ReadError", "Reader", "Alias"] {
    let failure = "The type or trait " + name + " is unbound."
    assert_eq(
      rank_candidates(candidates, files, [], "wasm-gc", failure)[0],
      "z_declarations.mbt",
    )
  }
  assert_eq(
    rank_candidates(candidates, files, [], "wasm-gc", "Unrelated text"),
    candidates,
  )
}

///|
test "JSON and DSL module clues distinguish paths, outputs, inputs and target declarations" {
  let pkg = b"options(targets: { \"feature.mbt\": [\"js\"] }, \"pre-build\": [{\"input\": \"keep.txt\", \"output\": [\"generated.mbt\"]}], \"native-stub\": [\"stub.c\"])"
  let values : Map[String, Bytes] = Map([
    (
      "moon.mod.json", b"{\n\"source\":\"lib\",\n\"exclude\":[\n\"lib/*.c\"\n]\n}",
    ),
    ("lib/moon.pkg", pkg),
  ])
  let paths = [
    "lib/feature.mbt", "lib/generated.mbt", "lib/stub.c", "lib/keep.txt",
  ]
  let clues = collect_packaging_clues(values, paths)
  assert_true(
    clues.any(c => {
      c.path == "lib/stub.c" &&
      c.clue_kind == "module_exclude" &&
      c.line == Some(4)
    }),
  )
  assert_true(
    clues.any(c => {
      c.path == "lib/feature.mbt" &&
      c.clue_kind == "package_target" &&
      c.rule == "js"
    }),
  )
  assert_true(
    clues.any(c => {
      c.path == "lib/generated.mbt" && c.clue_kind == "pre_build_output"
    }),
  )
  assert_false(
    clues.any(c => c.path == "lib/keep.txt" && c.clue_kind == "pre_build_output"),
  )
  values["moon.mod"] = b"source = \"lib\"\ninclude = [\n\"lib/\",\n\"!lib/keep.txt\"\n]\n"
  let dsl = collect_packaging_clues(values, paths)
  assert_true(
    dsl.any(c => {
      c.path == "lib/keep.txt" &&
      c.clue_kind == "module_include_omission" &&
      c.line == Some(4)
    }),
  )
  assert_false(
    dsl.any(c => {
      c.path == "lib/generated.mbt" && c.clue_kind == "module_include_omission"
    }),
  )
  assert_true(
    dsl.any(c => {
      c.path == "lib/generated.mbt" &&
      c.clue_kind == "module_source" &&
      c.rule == "lib"
    }),
  )
}

///|
test "ZIP rejects empty and truncated input and compares newline bytes exactly" {
  let (empty, _) = build_zip_from_entries([]).unwrap()
  assert_true(inspect_zip_bytes(empty) is Err(_))
  assert_true(inspect_zip_bytes(b"") is Err(_))
  let (bytes, _) = build_zip_from_entries([("a.mbt", b"line\r\n")]).unwrap()
  assert_true(
    inspect_zip_bytes(bytes[:bytes.length() - 8].to_owned()) is Err(_),
  )
  assert_true(inspect_zip_bytes(b"not an archive") is Err(_))
  let diff = compute_tree_diff(
    inspect_zip_bytes(bytes).unwrap(),
    Map([("a.mbt", b"line\n")]),
    [],
    [],
  )
  assert_eq(diff.content_drifted_paths, ["a.mbt"])
}

///|
test "double-star ignore rules respect directory boundaries" {
  let tree : Map[String, Bytes] = Map([
    (".gitignore", b"src/**/generated.mbt\n**/top.mbt\nsrc/assets/**\n"),
  ])
  let clues = collect_packaging_clues(tree, [
    "src/generated.mbt", "src/a/b/generated.mbt", "src/mygenerated.mbt", "top.mbt",
    "deep/top.mbt", "mytop.mbt", "src/assets/font.bin", "src/assets/sub/font.bin",
  ])
  let matched : Array[String] = []
  for c in clues {
    if c.clue_kind == "gitignore_match" {
      matched.push(c.path)
    }
  }
  assert_true(matched.contains("src/generated.mbt"))
  assert_true(matched.contains("src/a/b/generated.mbt"))
  assert_false(matched.contains("src/mygenerated.mbt"))
  assert_true(matched.contains("top.mbt"))
  assert_true(matched.contains("deep/top.mbt"))
  assert_false(matched.contains("mytop.mbt"))
  assert_true(matched.contains("src/assets/font.bin"))
  assert_true(matched.contains("src/assets/sub/font.bin"))
}

///|
test "multi-target exit code and pack gate are independent of target order" {
  let make_target = fn(name : String, status : TargetStatus) -> TargetReport {
    {
      target: name,
      consumer_cmd: "moon run . --target " + name,
      consumer_target_verified: true,
      status,
      detail: "",
      recovered_files: [],
      replaced_drifted_files: [],
      unconverged_passing_subset: [],
      recovered_zip_sha256: "",
      original_exit_code: 0,
      original_error_signature: "",
      rollback_verified: false,
      trials_used: 0,
      cold_installs: 0,
      repro_commands: [],
      trial_log: [],
    }
  }
  let make_report = fn(targets : Array[TargetReport]) -> DiagnosisReport {
    {
      schema_version: "1.2",
      tool_version: "0.5.0",
      diagnosis_mode: "missing-only",
      search_strategy: "ddmin",
      workspace_warnings: [],
      scope_note: "",
      module_name: "demo/pkg",
      module_version: "0.1.0",
      zip_path: "a.zip",
      tree_path: "tree",
      consumer_path: "consumer",
      consumer_tree: None,
      original_zip_sha256: "abc",
      budget: 10,
      repeat: 1,
      missing_candidates: [],
      content_drifted_paths: [],
      excluded_noise_paths: [],
      rejected_unsafe_paths: [],
      packaging_clues: [],
      remediation_hints: [],
      targets,
    }
  }
  let r1 = make_report([
    make_target("js", OriginalAlreadyPasses),
    make_target("wasm-gc", FullBackfillFailed),
  ])
  let r2 = make_report([
    make_target("wasm-gc", FullBackfillFailed),
    make_target("js", OriginalAlreadyPasses),
  ])
  assert_eq(r1.overall_exit_code(), 11)
  assert_eq(r2.overall_exit_code(), 11)
  assert_eq(r1.pack_gate_result(), (11, "FULL_BACKFILL_FAILED"))
  assert_eq(r2.pack_gate_result(), (11, "FULL_BACKFILL_FAILED"))

  let r3 = make_report([
    make_target("js", BudgetExhausted),
    make_target("native", FullBackfillFailed),
  ])
  let r4 = make_report([
    make_target("native", FullBackfillFailed),
    make_target("js", BudgetExhausted),
  ])
  assert_eq(r3.overall_exit_code(), r4.overall_exit_code())
  assert_eq(r3.pack_gate_result(), r4.pack_gate_result())

  let r5 = make_report([
    make_target("js", OriginalAlreadyPasses),
    make_target("wasm-gc", Recovered),
  ])
  let r6 = make_report([
    make_target("wasm-gc", Recovered),
    make_target("js", OriginalAlreadyPasses),
  ])
  assert_eq(r5.overall_exit_code(), 10)
  assert_eq(r6.overall_exit_code(), 10)
  assert_eq(r5.pack_gate_result(), (20, "PACK_DEFECT_DIAGNOSED"))
  assert_eq(r6.pack_gate_result(), (20, "PACK_DEFECT_DIAGNOSED"))
}

///|
test "report parser rejects unknown schema_version and binds executable permissions" {
  let plain = ConsumerTreeEvidence::from_bytes(
    Map([("verify.sh", b"#!/bin/sh\necho ok\n")]),
    Map([]),
  )
  let exec = ConsumerTreeEvidence::from_bytes(
    Map([("verify.sh", b"#!/bin/sh\necho ok\n")]),
    Map([]),
    executable_files=Map([("verify.sh", true)]),
  )
  assert_true(plain.sha256 != exec.sha256)
  assert_false(plain.binds_executables)
  let known_empty = ConsumerTreeEvidence::from_bytes(
    Map([("verify.sh", b"#!/bin/sh\necho ok\n")]),
    Map([]),
    executable_files=Map([]),
  )
  assert_true(known_empty.binds_executables)
  assert_eq(plain.sha256, known_empty.sha256)
  assert_eq(plain.executable_files, [])
  assert_eq(exec.executable_files, ["verify.sh"])

  let rep : DiagnosisReport = {
    schema_version: "1.2",
    tool_version: "0.5.0",
    diagnosis_mode: "missing-only",
    search_strategy: "ddmin",
    workspace_warnings: [],
    scope_note: "",
    module_name: "demo/pkg",
    module_version: "0.1.0",
    zip_path: "a.zip",
    tree_path: "tree",
    consumer_path: "consumer",
    consumer_tree: Some(exec),
    original_zip_sha256: "abc",
    budget: 10,
    repeat: 1,
    missing_candidates: [],
    content_drifted_paths: [],
    excluded_noise_paths: [],
    rejected_unsafe_paths: [],
    packaging_clues: [],
    remediation_hints: [],
    targets: [],
  }
  let parsed = parse_report_json(rep.to_json_string()).unwrap()
  assert_eq(parsed.consumer_tree.unwrap().executable_files, ["verify.sh"])
  for evidence in [plain, known_empty] {
    let restored = parse_report_json(
      { ..rep, consumer_tree: Some(evidence), }.to_json_string(),
    ).unwrap()
    assert_eq(
      restored.consumer_tree.unwrap().binds_executables,
      evidence.binds_executables,
    )
  }

  let bad_schema = { ..rep, schema_version: "9.9", }.to_json_string()
  assert_true(parse_report_json(bad_schema) is Err(_))
  let bad_empty = { ..rep, schema_version: "", }.to_json_string()
  assert_true(parse_report_json(bad_empty) is Err(_))
  let ok_v10 = { ..rep, schema_version: "1.0", }.to_json_string()
  assert_true(parse_report_json(ok_v10) is Ok(_))
}

///|
test "nested Git rules honor effective exceptions and stop at excluded directories" {
  let tree : Map[String, Bytes] = Map([
    (
      ".gitignore", b"src/**/generated.mbt\nblocked/\nsealed\nopened/\n!opened/\n*.log\n",
    ),
    (
      "src/deep/.gitignore", b"# keep generated code\n!generated.mbt\ntrace.log\n",
    ),
    ("src/deep/.moonignore", b"generated.mbt\n"),
    ("blocked/.gitignore", b"!file.mbt\n"),
    ("sealed/.gitignore", b"!file.mbt\n"),
    ("opened/.gitignore", b"!visible.log\n"),
  ])
  let clues = collect_packaging_clues(tree, [
    "src/deep/generated.mbt", "src/deep/trace.log", "blocked/file.mbt", "sealed/file.mbt",
    "opened/visible.log",
  ])
  let git = clues.filter(c => c.clue_kind == "gitignore_match")
  assert_eq(git.length(), 3)
  assert_true(
    git.any(c => {
      c.path == "blocked/file.mbt" &&
      c.source_file == ".gitignore" &&
      c.line == Some(2)
    }),
  )
  assert_true(
    git.any(c => {
      c.path == "sealed/file.mbt" &&
      c.source_file == ".gitignore" &&
      c.line == Some(3)
    }),
  )
  assert_true(
    git.any(c => {
      c.path == "src/deep/trace.log" &&
      c.source_file == "src/deep/.gitignore" &&
      c.line == Some(3)
    }),
  )
  assert_true(
    clues.any(c => {
      c.path == "src/deep/generated.mbt" && c.clue_kind == "moonignore_match"
    }),
  )
}

///|
test "SHA-256 handles one and two padding blocks after complete input blocks" {
  for
    (size, digest) in [
      (55, "463eb28e72f82e0a96c0a4cc53690c571281131f672aa229e0d45ae59b598b59"),
      (56, "da2ae4d6b36748f2a318f23e7ab1dfdf45acdc9d049bd80e59de82a60895f562"),
      (63, "29af2686fd53374a36b0846694cc342177e428d1647515f078784d69cdb9e488"),
      (64, "fdeab9acf3710362bd2658cdc9a29e8f9c757fcf9811603a8c447cd1d9151108"),
      (65, "4bfd2c8b6f1eec7a2afeb48b934ee4b2694182027e6d0fc075074f2fabb31781"),
      (119, "da18797ed7c3a777f0847f429724a2d8cd5138e6ed2895c3fa1a6d39d18f7ec6"),
      (120, "f52b23db1fbb6ded89ef42a23ce0c8922c45f25c50b568a93bf1c075420bbb7c"),
      (127, "92ca0fa6651ee2f97b884b7246a562fa71250fedefe5ebf270d31c546bfea976"),
      (128, "471fb943aa23c511f6f72f8d1652d9c880cfa392ad80503120547703e56a2be5"),
      (129, "5099c6a56203f9687f7d33f4bfdf576d31dc91f6b695ecea38b2770c87631135"),
      (1024, "785b0751fc2c53dc14a4ce3d800e69ef9ce1009eb327ccf458afe09c242c26c9"),
    ] {
    assert_eq(sha256_hex(Bytes::makei(size, i => i.to_byte())), digest)
  }
}

///|
test "archive sorting preserves Unicode scalar order and prefixes" {
  let paths = ["😀.mbt", "é", "abc", "\u{e000}", "ab", "😀"]
  sort_strings_lex(paths)
  assert_eq(paths, ["ab", "abc", "é", "\u{e000}", "😀", "😀.mbt"])
}

///|
test "archive digest mismatch takes precedence over malformed archive errors" {
  assert_true(
    inspect_zip_bytes(b"invalid", expected_sha256="wrong") is Err(msg) &&
    msg.contains("original ZIP SHA-256 mismatch"),
  )
  assert_true(
    inspect_zip_bytes(b"invalid", expected_sha256=sha256_hex(b"invalid"))
    is Err(msg) &&
    msg.contains("failed to decode zip archive"),
  )
}

///|
test "glob matching respects directory boundaries and long ambiguous patterns" {
  assert_true(glob_match("**/src/**/?.mbt", "src/🍃.mbt"))
  assert_true(glob_match("**/src/**/?.mbt", "a/src/lib/中.mbt"))
  assert_false(glob_match("src/*/?.mbt", "src/lib/sub/a.mbt"))
  assert_false(glob_match("src/**.mbt", "src/lib/a.mbt"))
  assert_false(glob_match("a/?/b", "a///b"))
  assert_true(glob_match("src/**", "src/lib/data/file"))
  assert_false(glob_match("src/**", "src"))
  assert_false(glob_match("*a".repeat(64) + "b", "a".repeat(128)))
  assert_true(glob_match("*a".repeat(64) + "b", "a".repeat(128) + "b"))
}

///|
test "patcher merges additions before, between and after original members" {
  let (base, _) = build_zip_from_entries([("d", b"d"), ("b", b"b")]).unwrap()
  let patcher = ZipPatcher::new(inspect_zip_bytes(base).unwrap())
  assert_true(patcher.build([("B", b"unexpected")], []) is Err(_))
  assert_true(patcher.build([("a", b"a"), ("A", b"other")], []) is Err(_))
  let mixed = patcher
    .build([("e", b"e"), ("c", b"c"), ("a", b"a")], [("b", b"changed")])
    .unwrap()
  assert_eq(
    mixed,
    build_zip_from_entries([
      ("a", b"a"),
      ("b", b"changed"),
      ("c", b"c"),
      ("d", b"d"),
      ("e", b"e"),
    ]).unwrap(),
  )
  assert_eq(
    patcher.build([], []).unwrap(),
    build_zip_from_entries([("b", b"b"), ("d", b"d")]).unwrap(),
  )
}

///|
test "packaging clues use only ancestor configs in source path order" {
  let tree : Map[String, Bytes] = Map([
    ("moon.pkg", b"options(\"native-stub\": [\"a/stub.c\"])"),
    ("a/moon.pkg.json", b"{\"native-stub\": [\"stub.c\"]}"),
    ("a/moon.pkg", b"options(\"native-stub\": [\"stub.c\"])"),
    ("a/.moonignore", b"stub.c\n"),
    (".moonignore", b"*.c\n"),
    ("ab/.moonignore", b"*.c\n"),
    ("ab/moon.pkg", b"options(\"native-stub\": [\"stub.c\"])"),
  ])
  let clues = collect_packaging_clues(tree, ["a/stub.c", "b/stub.c"])
  assert_eq(clues.map(c => c.source_file), [
    ".moonignore", "a/.moonignore", "a/moon.pkg", "a/moon.pkg.json", "moon.pkg",
    "a/stub.c", ".moonignore", "b/stub.c",
  ])
}

///|
test "Moon-quoted Windows temporary roots do not affect failure signatures" {
  let root = "C:\\Temp\\trial_1\\consumer"
  let other = "D:\\Lab\\trial_2\\consumer"
  let left = "Error: Failed to spawn command \"node.exe\" \"C:\\\\Temp\\\\trial_1\\\\consumer\\\\app.js\""
  let right = "Error: Failed to spawn command \"node.exe\" \"D:\\\\Lab\\\\trial_2\\\\consumer\\\\app.js\""
  let sig = extract_error_signature(1, "", left, [root])
  assert_false(sig.contains("trial_1"))
  assert_true(sig.contains("<TMP>"))
  assert_eq(sig, extract_error_signature(1, "", right, [other]))
  assert_not_eq(
    sig,
    extract_error_signature(1, "", right + " changed", [other]),
  )
}

///|
test "only the order of initial dependency downloads is insignificant" {
  let a = "Downloading moonbitlang/x@0.4.45\n"
  let b = "Downloading 001-Elsa/mooncron@0.1.4\n"
  let message = "Error: [4021]\nmissing parser"
  let sig = (text : String) => extract_error_signature(1, "", text, [])
  let original = sig(a + b + message)
  assert_eq(original, sig(b + a + message))
  for
    changed in [
      a + a + b + message,
      a + message,
      b + "Downloading moonbitlang/x@0.4.46\n" + message,
      a + b + message + "2",
    ] {
    assert_false(rollback_matches(1, original, 1, sig(changed)))
  }
  assert_not_eq(sig(message + "\n" + a + b), sig(message + "\n" + b + a))
  let warning = "Warning: Dependency `x/y@1.0.0` is deprecated: use core\nrequired through qa/app -> x/y\n"
  assert_eq(sig(warning + a + b + message), sig(warning + b + a + message))
  assert_not_eq(sig(warning + a + b + message), sig(b + a + message))
  let historical = render_error_signature(1, warning + a + b + message)
  assert_true(
    legacy_error_signatures(
      1,
      "",
      warning + b + a + message,
      [],
      recorded=historical,
      legacy_paths=false,
    ).contains(historical),
  )
  let old = render_error_signature(1, a + b + message)
  assert_true(
    legacy_error_signatures(
      1,
      "",
      b + a + message,
      [],
      recorded=old,
      legacy_paths=false,
    ).contains(old),
  )
  assert_false(
    legacy_error_signatures(
      1,
      "",
      b + a + message + "2",
      [],
      recorded=old,
      legacy_paths=false,
    ).contains(old),
  )
}

///|
test "simple Unicode case collisions in ZIPs and patched entries" {
  for
    pair in [
      ("Ä", "ä"),
      ("Ö", "ö"),
      ("Σ", "σ"),
      ("ς", "σ"),
      ("K", "k"),
      ("𐐀", "𐐨"),
    ] {
    let first = "src/" + pair.0 + ".mbt"
    let second = "src/" + pair.1 + ".mbt"
    assert_eq(archive_path_key(first), archive_path_key(second))
    let (base, _) = build_zip_from_entries([(first, b"original")]).unwrap()
    let patcher = ZipPatcher::new(inspect_zip_bytes(base).unwrap())
    assert_true(patcher.build([(second, b"other")], []) is Err(_))
  }
  assert_not_eq(archive_path_key("Ä"), archive_path_key("a"))
  assert_not_eq(archive_path_key("ß"), archive_path_key("ss"))
  assert_not_eq(archive_path_key("月"), archive_path_key("日"))
}

///|
test "legacy native n2 stub diagnostics compare all lines, path and exit" {
  let prefix = "Error: Failed to run n2 graph\nCaused by:\nexample/probe@BuildCStub_0:0: input "
  let tail = "<TMP>/.mooncakes/example/probe/data.c missing"
  let unix = render_error_signature(255, prefix + tail)
  let win = render_error_signature(-1, prefix + "\\\\?\\" + tail)
  assert_true(legacy_stub_matches(255, unix, -1, win))
  assert_true(legacy_stub_matches(-1, win, 255, unix))
  assert_false(rollback_matches(255, unix, -1, win))
  assert_false(legacy_stub_matches(255, unix, 1, win))
  assert_false(legacy_stub_matches(255, unix, -1, win + "x"))
  for
    text in [
      prefix + tail + "\nother",
      prefix + "changed" + tail,
      prefix + "<TMP>/.mooncakes/example/probe/other.c missing",
    ] {
    assert_false(
      legacy_stub_matches(255, unix, -1, render_error_signature(-1, text)),
    )
  }
  let msg = "Error: failure"
  assert_false(
    legacy_stub_matches(
      255,
      render_error_signature(255, msg),
      -1,
      render_error_signature(-1, msg),
    ),
  )
}

///|
test "legacy workspace warning adjustment is limited to one duplicate" {
  let warning = workspace_deprecation
  let body = "Error: [4015]\n" + "same\n".repeat(25) + "final error"
  let once = warning + body
  let twice = warning + once
  let recorded = render_error_signature(1, twice)
  fn matches(text : String) -> Bool {
    legacy_error_signatures(
      1,
      "",
      text,
      [],
      recorded~,
      legacy_paths=false,
      native_workspace=true,
    ).contains(recorded)
  }
  assert_true(matches(once))
  assert_false(matches(body))
  assert_false(matches(once + " changed"))
  assert_false(matches(warning + twice))
  assert_false(
    legacy_error_signatures(1, "", once, [], recorded~).contains(recorded),
  )
}

///|
test "native main-package warning normalizes only the quoted consumer root" {
  let prefix = "Warning: Package `demo/app` depends on main package `demo/tool/cmd` via `import` in package directory "
  let suffix = ". This dependency will become an error in a future release. Move reusable APIs into a non-main package and keep main packages as entrypoints."
  let warning = prefix + "\"<TMP>\"" + suffix
  let win = prefix + "\"\\\\?\\<TMP>\"" + suffix
  let a = "Downloading demo/a@1.0.0\n"
  let b = "Downloading demo/b@1.0.0\n"
  let tail = "\nError: [4067]\n" + "unchanged\n".repeat(20) + "missing main"
  let old = render_error_signature(1, a + b + win + tail)
  let plain = render_error_signature(1, a + b + warning + tail)
  fn current(line : String) -> String {
    extract_error_signature(1, "", b + a + line + tail, [], native_moon=true)
  }
  fn accepts(body : String) -> Bool {
    legacy_error_signatures(
      1,
      "",
      body,
      [],
      recorded=old,
      legacy_paths=false,
      native_moon=true,
    ).contains(old)
  }
  assert_eq(current(win), plain)
  assert_eq(current(warning), plain)
  assert_true(accepts(b + a + warning + tail))
  assert_true(accepts(a + b + win + tail))
  assert_false(accepts(a + b + warning + tail + " changed"))
  assert_false(accepts(a + b + warning + replace_all_str(tail, "4067", "4032")))
  assert_false(accepts(a + warning + tail))
  for
    changed in [
      replace_all_str(win, "demo/tool", "demo/other"),
      replace_all_str(win, "<TMP>", "<TMP>/sub"),
      replace_all_str(win, "import", "other"),
      win + " extra",
      "User output " + win,
      "Error: [4067]\n" + win,
    ] {
    assert_not_eq(current(changed), plain)
    assert_false(accepts(a + b + changed + tail))
  }
  assert_eq(extract_error_signature(1, "", a + b + win + tail, []), old)
  assert_eq(
    extract_error_signature(2, "", win, [], native_moon=true),
    render_error_signature(2, win),
  )
}

///|
test "native executable-package warning (rc3+) normalizes only the quoted consumer root" {
  let prefix = "Warning: Package `demo/app` depends on executable package `demo/tool/cmd` via `import` in package directory "
  let suffix = ". This dependency will become an error in a future release. Move reusable APIs into a library package and keep executable packages as entrypoints."
  let mixed_suffix = ". This dependency will become an error in a future release. Move reusable APIs into a non-main package and keep main packages as entrypoints."
  let warning = prefix + "\"<TMP>\"" + suffix
  let win = prefix + "\"\\\\?\\<TMP>\"" + suffix
  let mixed = prefix + "\"\\\\?\\<TMP>\"" + mixed_suffix
  let dl = "Downloading demo/tool@1.0.0\n"
  let tail = "\nError: [4067]\nExecutable packages must define a `fn main` entry point."
  let old = render_error_signature(1, dl + win + tail)
  let plain = render_error_signature(1, dl + warning + tail)
  assert_eq(
    extract_error_signature(1, "", dl + win + tail, [], native_moon=true),
    plain,
  )
  assert_true(
    legacy_error_signatures(
      1,
      "",
      dl + warning + tail,
      [],
      recorded=old,
      legacy_paths=false,
      native_moon=true,
    ).contains(old),
  )
  assert_not_eq(
    extract_error_signature(1, "", dl + mixed + tail, [], native_moon=true),
    render_error_signature(1, dl + prefix + "\"<TMP>\"" + mixed_suffix + tail),
  )
}

///|
test "replay context remains required for previous bound report versions" {
  for
    version in [
      "0.6.2-dev.2", "0.6.2-dev.3", "0.6.2-dev.4", "0.6.2-dev.10", "0.6.2-rc.1",
      "0.6.2", "0.6.3-dev.1", "0.6.3", "0.7.0", "1.0.0", tool_version,
    ] {
    assert_true(requires_replay_context(version))
  }
  for
    version in [
      "", "invalid", "0.6", "0.5.0", "0.6.0", "0.6.1", "0.6.2-alpha.1", "0.6.2-dev",
      "0.6.2-dev.1", "0.6.2-", "0.6.2-dev..2",
    ] {
    assert_false(requires_replay_context(version))
  }
}

///|
test "zip_entry_count validates EOCD comment length" {
  let (base, _) = build_zip_from_entries([
    ("moon.mod", b"name = \"demo/a\"\nversion = \"0.1.0\"\n"),
    ("lib.mbt", b"pub fn x() -> Int { 1 }\n"),
  ]).unwrap()
  fn append_comment(zip : Bytes, comment : Bytes) -> Bytes {
    let bytes : Array[Byte] = []
    for i = 0; i < zip.length() - 2; i = i + 1 {
      bytes.push(zip[i])
    }
    bytes.push(comment.length().to_byte())
    bytes.push(b'\x00')
    for b in comment {
      bytes.push(b)
    }
    Bytes::from_array(bytes)
  }
  let normal = append_comment(base, b"normal zip comment")
  assert_eq(zip_entry_count(normal), Some(2))
  assert_true(inspect_zip_bytes(normal).unwrap().unsafe_paths.is_empty())
  // A comment embedding a fake EOCD signature with bogus entry count 99 must
  // not fool zip_entry_count because its comment_len does not match the tail.
  let fake_eocd : Bytes = [
    0x50, 0x4b, 0x05, 0x06, 0x00, 0x00, 0x00, 0x00, 0x63, 0x00, 0x63, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x21,
  ]
  assert_eq(zip_entry_count(append_comment(base, fake_eocd)), Some(2))
}

///|
test "resolved POSIX paths preserve literal backslashes and root boundaries" {
  assert_false(is_safe_tree_target("/tmp/tree", "/tmp/tree\\copy/file"))
  assert_false(is_safe_tree_target("/tmp/tree\\", "/tmp/tree/file"))
  assert_true(is_safe_tree_target("/tmp/tree\\", "/tmp/tree\\/file"))
  assert_true(is_safe_tree_target("/", "/tmp/tree"))
  assert_false(is_safe_tree_target("/", "relative"))
  assert_true(is_safe_tree_target("/tmp/tree/", "/tmp/tree/child"))
  assert_true(is_safe_tree_target("\\\\?\\C:\\tree", "c:/tree/child"))
}

///|
test "portable paths reject C0, DEL and C1 while preserving printable names" {
  for code = 0; code <= 0x9F; code = code + 1 {
    let path = StringBuilder()
    path.write_string("src/part")
    path.write_char(Int32::unsafe_to_char(code))
    path.write_string("a.txt")
    let name = path.to_string()
    if code < 0x20 || code >= 0x7F {
      assert_eq(normalize_rel_path(name), Err("control character in path"))
    }
  }
  for name in ["src/中文 名称.mbt", "part ~.txt", "a\u{00A0}b"] {
    assert_eq(normalize_rel_path(name), Ok(name))
  }
}

///|
test "nested registry names preserve owner and validate every segment" {
  assert_eq(
    split_module_name("demo/math/ops/calc"),
    Ok(("demo", "math/ops/calc")),
  )
  assert_eq(
    validate_registry_zip_rel_path("demo/math/ops/calc/1.0.0+local.1.zip"),
    Ok(("demo", "math/ops/calc", "1.0.0+local.1")),
  )
  for
    name in [
      "demo", "/demo/math", "demo//calc", "demo/math/", "demo/math/../calc", "demo/math/./calc",
      "demo/math/.hidden", "demo/math/a b", "demo/math/%2F",
    ] {
    assert_true(split_module_name(name) is Err(_))
    assert_true(validate_registry_zip_rel_path(name + "/1.0.0.zip") is Err(_))
  }
}

///|
test "local client imports do not relax the published module contract" {
  for
    text in [
      "name = \"local\"\nimport { \"demo/math/calc@1.0.0+build.1\" }", "name = \"demo/local\"\nimport { \"demo/math/calc@1.0.0+build.1\" }",
      "{\"name\":\"local\",\"version\":\"1.0.0\",\"deps\":{\"demo/math/calc\":\"1.0.0+build.1\"}}",
      "{\"name\":\"demo/local\",\"deps\":{\"demo/math/calc\":\"1.0.0+build.1\"}}",
    ] {
    assert_eq(parse_consumer_imports(text), Ok(["demo/math/calc"]))
    assert_true(parse_moon_mod(text) is Err(_))
  }
  assert_true(
    parse_consumer_imports(
      "name = \"local\"\nimport { \"demo/../calc@1.0.0\" }",
    )
    is Err(_),
  )
}

///|
test "manifest fields and imports span lines or share one declaration line" {
  let inline =
    #|name = "demo/calc"; version = "1.0.0"; import { "demo/a@0.1.0", "demo/b@1.2.3" }
  let split =
    #|name = // comment with a fake "identity"
    #|  "demo/calc"
    #|version =
    #|  "1.0.0"
    #|import {
    #|  "demo/a@0.1.0", // } "bad@0"
    #|  "demo/b@1.2.3",
    #|}
  for text in [inline, split] {
    let parsed = parse_moon_mod(text).unwrap()
    assert_eq(parsed.name, "demo/calc")
    assert_eq(parsed.version, "1.0.0")
    assert_eq(parsed.imports, [("demo/a", "0.1.0"), ("demo/b", "1.2.3")])
    assert_eq(parse_consumer_imports(text), Ok(["demo/a", "demo/b"]))
  }
}

///|
test "manifest reads top-level keys only and preserves quoted punctuation" {
  let text =
    #|name = "demo/calc"; version = "1.0.0"
    #|description = "https://demo/; name = \"fake\"; } // import {"
    #|keywords = ["}", "version", ";", "name"]
    #|options(
    #|  name = "bad/name",
    #|  version = "9.9.9",
    #|  metadata = { "import": ["bad@0"] },
    #|)
    #|// import { "unused/bad@1" }
    #|import { "demo/real@0.1.0" }; repository = "https://demo/"
  let parsed = parse_moon_mod(text).unwrap()
  assert_eq(parsed.name, "demo/calc")
  assert_eq(parsed.version, "1.0.0")
  assert_eq(parsed.imports, [("demo/real", "0.1.0")])
  assert_true(
    parse_moon_mod("namespace = \"demo/calc\"\nversion = \"1.0.0\"") is Err(_),
  )
}

///|
test "compact manifests cannot hide malformed imports or unfinished values" {
  let base = "name = \"demo/calc\"; version = \"1.0.0\"; "
  for
    suffix in [
      "import { \"demo/../bad@0.1.0\" }", "import { \"demo/ok@1.0.0\", \"bad-spec\" }",
      "import { \"demo/open@0.1.0\"", "import { \"demo/open@0.1.0",
    ] {
    assert_true(parse_moon_mod(base + suffix) is Err(_))
    assert_true(parse_consumer_imports(base + suffix) is Err(_))
  }
  assert_true(
    parse_moon_mod("name = \"demo/calc\"\nversion = \"1.0.0") is Err(_),
  )
}
