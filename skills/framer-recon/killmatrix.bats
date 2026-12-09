#!/usr/bin/env bats
# Tests for killmatrix.py's plan, which picks each test's kill matrix
# sample. Run 11 sampled readable_bytes on check_update's default argument,
# a line every test runs at import, and on mutants killed before the
# harness (testFramer-own.208). A sample takes only live mutants on lines
# the test runs.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  K="$BATS_TEST_DIRNAME/killmatrix.py"
  D="$BATS_TEST_TMPDIR"
  R="$D/root"
  git init -q -b main "$R"
  mkdir -p "$R/harness/unit" "$R/sut/pkg" "$R/.framer/gain"
  printf 'def test_f():\n    assert True\n' > "$R/harness/unit/test_m.py"
  printf 'def f(x):\n    if x > 0:\n        return 1\n    return 2\n\n\ndef g(flag=False):\n    return 3\n' > "$R/sut/pkg/m.py"
  git -C "$R" add -A && git -C "$R" commit -qm base
  M="$R/.framer/logs/mutation"
  mkdir -p "$M/before" "$M/inc/covers/framer-unit-f/covers"
  {
    printf 'pkg.m.x_f__mutmut_1\tsut/pkg/m.py\t2\tx\tx\n'
    printf 'pkg.m.x_f__mutmut_2\tsut/pkg/m.py\t3\tx\tx\n'
    printf 'pkg.m.x_f__mutmut_3\tsut/pkg/m.py\t4\tx\tx\n'
    printf 'pkg.m.x_g__mutmut_1\tsut/pkg/m.py\t7\tx\tx\n'
    printf 'pkg.m.x_g__mutmut_2\tsut/pkg/m.py\t8\tx\tx\n'
  } > "$M/catalog.tsv"
  cut -f1 "$M/catalog.tsv" > "$M/before/ran.txt"
  printf 'pkg.m.x_f__mutmut_1\tsut/pkg/m.py\t2\tsurvived\tx\npkg.m.x_f__mutmut_2\tsut/pkg/m.py\t3\tkilled\tx\n' > "$R/.framer/gain/mutants-before.tsv"
  # test_f runs f's if and its first return, and g's def line at import.
  C="$M/inc/covers/framer-unit-f/covers"
  echo "harness/unit/test_m.py::test_f" > "$C/1.id"
  printf '{"files": {"%s/sut/pkg/m.py": {"executed_lines": [1, 2, 3, 7]}}}\n' "$R" > "$C/1.json"
  printf 'harness/unit/test_m.py\ttest_f\n' > "$D/tests.tsv"
}

@test "plan: a test's sample takes live mutants on lines it runs, not a default on a def line or a dead mutant" {
  run python3 "$K" plan "$R" "$D/tests.tsv" "" "$D/out" 1
  [ "$status" -eq 0 ]
  [ "$(cut -f1 "$D/out/plan.tsv")" = pkg.m.x_f__mutmut_1 ]
  grep -qP '^harness/unit/test_m.py::test_f\t1$' "$M/inc/matrix/candidates.tsv"
}

@test "plan: with no mutants-before.tsv, every mutant on the test's lines is live" {
  rm "$R/.framer/gain/mutants-before.tsv"
  run python3 "$K" plan "$R" "$D/tests.tsv" "" "$D/out" 1
  [ "$status" -eq 0 ]
  [ "$(cut -f1 "$D/out/plan.tsv" | sort | paste -sd' ')" = "pkg.m.x_f__mutmut_1 pkg.m.x_f__mutmut_2" ]
}

# Run 11's data_model built Timing(0) as a default at import, so every test
# ran Timing.__init__, and its surviving mutant read as on each test's lines.
@test "plan: a function the module calls at import is no test's own line" {
  printf 'class Timing:\n    def __init__(self, off):\n        self.off = off\n\n\ndef h(t=Timing(0)):\n    return t.off\n' > "$R/sut/pkg/t.py"
  git -C "$R" add -A && git -C "$R" commit -qm t
  printf 'pkg.t.xǁTimingǁ__init____mutmut_1\tsut/pkg/t.py\t3\tx\tx\npkg.t.x_h__mutmut_1\tsut/pkg/t.py\t7\tx\tx\n' >> "$M/catalog.tsv"
  cut -f1 "$M/catalog.tsv" > "$M/before/ran.txt"
  printf '{"files": {"%s/sut/pkg/t.py": {"executed_lines": [1, 2, 3, 6, 7]}}}\n' "$R" > "$C/1.json"
  run python3 "$K" plan "$R" "$D/tests.tsv" "" "$D/out" 1
  [ "$status" -eq 0 ]
  [ "$(cut -f1 "$D/out/plan.tsv")" = pkg.t.x_h__mutmut_1 ]
}
