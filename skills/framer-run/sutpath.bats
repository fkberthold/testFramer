#!/usr/bin/env bats
# sutpath.py puts a folder outside the run on the SUT's import path through
# .framer/test.env, which every run of the SUT's code sources
# (testFramer-qkr). The folder stands in for isda_daycounters.

setup() {
  P="$BATS_TEST_DIRNAME/sutpath.py"
  R="$BATS_TEST_TMPDIR/run"
  VD="$BATS_TEST_TMPDIR/vendor/isda"
  mkdir -p "$R/.framer" "$R/sut/pkg" "$VD/daycount/.git"
  printf 'from daycount.act import year_fraction\n' > "$R/sut/pkg/mod.py"
  printf '"""Actual/365."""\n\n\ndef year_fraction(a, b):\n    return (b - a) / 365.0\n' > "$VD/daycount/act.py"
  : > "$VD/daycount/__init__.py"
  printf 'x' > "$VD/daycount/.git/HEAD"
}

@test "add: marks the folder in test.env, and sourcing it puts the folder on PYTHONPATH once" {
  run python3 "$P" add "$R" "$VD" the user brought ISDA date mode into scope, 2026-12-09 19:03 UTC
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$output" = "SUT-PATH: $VD on the SUT's import path, in .framer/test.env (the user brought ISDA date mode into scope, 2026-12-09 19:03 UTC)" ]
  grep -qxF "# sut-path: $VD | the user brought ISDA date mode into scope, 2026-12-09 19:03 UTC" "$R/.framer/test.env"
  run bash -c "PYTHONPATH=/a; . '$R/.framer/test.env'; . '$R/.framer/test.env'; echo \$PYTHONPATH"
  [ "$output" = "/a:$VD" ]
  run bash -c "unset PYTHONPATH; . '$R/.framer/test.env'; cd '$R/sut' && python3 -c 'import pkg.mod; print(pkg.mod.year_fraction(0, 365))'"
  [ "$output" = "1.0" ]
  # sut-env.sh sources test.env, so the tests, coverage, mutation and slow runs get it.
  run bash -c "unset PYTHONPATH; . '$BATS_TEST_DIRNAME/../framer-recon/sut-env.sh' '$R'; echo \$PYTHONPATH"
  [ "$output" = "$VD" ]
  run bash -c "unset FRAMER_SUT_PYTHONPATH; . '$R/.framer/test.env'; . '$R/.framer/test.env'; echo \$FRAMER_SUT_PYTHONPATH"
  [ "$output" = "$VD" ]
  # A second add changes nothing.
  run python3 "$P" add "$R" "$VD" again
  [[ $output == *"already on the SUT's import path"* ]]
  [ "$(grep -c '^# sut-path: ' "$R/.framer/test.env")" -eq 1 ]
  run python3 "$P" list "$R"
  [ "$output" = "$VD"$'\t'"the user brought ISDA date mode into scope, 2026-12-09 19:03 UTC" ]
}

@test "the run's devbox.json appends FRAMER_SUT_PYTHONPATH after devbox sets PYTHONPATH" {
  hook=$(jq -r '.shell.init_hook[]' "$BATS_TEST_DIRNAME/../../templates/devbox/devbox.json")
  [[ $hook == *FRAMER_SUT_PYTHONPATH* ]]
  run bash -c "PYTHONPATH=/nix/site FRAMER_SUT_PYTHONPATH='$VD'; $hook; echo \$PYTHONPATH"
  [ "$output" = "/nix/site:$VD" ]
  run bash -c "PYTHONPATH=/nix/site; unset FRAMER_SUT_PYTHONPATH; $hook; echo \$PYTHONPATH"
  [ "$output" = "/nix/site" ]
}

@test "add: refuses a folder inside the run, or one that isn't there" {
  mkdir -p "$R/vendor"
  run python3 "$P" add "$R" "$R/vendor" why
  [ "$status" -eq 1 ]
  [[ $output == *"is inside the run"* ]]
  run python3 "$P" add "$R" "$BATS_TEST_TMPDIR/nope" why
  [ "$status" -eq 1 ]
  [ ! -f "$R/.framer/test.env" ]
}
