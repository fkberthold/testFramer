#!/usr/bin/env bats
# A cited standard definition, computed in the test apart from the SUT, is an
# oracle (testFramer-6ew.6). Writer beads target metrics whose docstrings
# name the metric in words with no value, as quantstats' skew. Each case here
# runs provenance.py check and then route.sh on one branch. The SUT is a
# small package whose skew calls pandas' Series.skew, as quantstats' does.
# Nothing here runs it.

setup() {
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  export GIT_CONFIG_GLOBAL=/dev/null
  P="$BATS_TEST_DIRNAME/provenance.py"
  RT="$BATS_TEST_DIRNAME/route.sh"
  D="$BATS_TEST_TMPDIR"
  R="$D/root"
  git init -q -b main "$R"
  mkdir -p "$R/sut/qstat" "$R/harness/unit" "$R/harness/support/refs" "$R/.framer"
  : > "$R/sut/qstat/__init__.py"
  cat > "$R/sut/qstat/stats.py" <<'PY'
from . import utils as _utils


def skew(returns, prepare_returns=True):
    """Calculate returns' skewness."""
    if prepare_returns:
        returns = _utils._prepare_returns(returns)
    return returns.skew()
PY
  printf 'def _prepare_returns(r):\n    return r\n' > "$R/sut/qstat/utils.py"
  cat > "$R/.framer/expectations.md" <<'MD'
### doc-11 (rank 2) [claude]
Claim: `skew` calculates returns' skewness, as a float.
Source: sut/qstat/stats.py:5
MD
  : > "$R/.framer/stakes.md"
  git -C "$R" add -A && git -C "$R" commit -qm base
  printf 'lines: 20, budget 120\nok: brief matches the red run\n' > "$D/brief"
  : > "$D/outside"
  jq -n '[{id: "framer-unit-chk-stats-skew", labels: ["test", "writer"], notes: "",
    description: "Driver: probe sut/qstat/stats.py:skew:4:1:fn:zero\nOracle: doc-11\nKind: spec\nFiles: harness/unit/test_skew.py"}]' > "$D/bead"
}

# on_branch NAME: the test file from stdin, on bead/NAME.
on_branch() {
  git -C "$R" checkout -q -b "bead/$1" main
  cat > "$R/harness/unit/test_skew.py"
  git -C "$R" add -A && git -C "$R" commit -qm "$1"
  git -C "$R" checkout -q main
}
chk() { run python3 "$P" check --repo "$R" --branch "bead/$1" --framer "$R/.framer"; }
route() {
  python3 "$P" check --repo "$R" --branch "bead/$1" --framer "$R/.framer" > "$D/tests" || true
  run bash "$RT" --bead "$D/bead" --tests "$D/tests" --brief "$D/brief" --outside "$D/outside"
}

# The textbook formula, written in the test. It's the adjusted
# Fisher-Pearson G1 that pandas and quantstats report.
FORMULA='def g1(xs):
    n = len(xs)
    m = sum(xs) / n
    m2 = sum((x - m) ** 2 for x in xs) / n
    m3 = sum((x - m) ** 3 for x in xs) / n
    return (n * (n - 1)) ** 0.5 / (n - 2) * m3 / m2 ** 1.5
'

@test "a cited definition with the formula written in the test is backed, and routes auto" {
  on_branch formula <<PY
import pandas as pd
import pytest

from qstat import stats

$FORMULA

def test_skew_is_the_adjusted_fisher_pearson_g1():
    """Driver: probe sut/qstat/stats.py:skew:4:1:fn:zero
    Proves: skew of a lopsided series is its sample skewness, not zero
    Oracle: doc-11, definition sample skewness (Fisher-Pearson adjusted G1), independent calc
    Reference: Joanes and Gill 1998, The Statistician 47(1) 183-189, G1
    Kind: spec
    """
    xs = [0.01, -0.02, 0.03, -0.01, 0.08]
    expected = g1(xs)
    assert stats.skew(pd.Series(xs), prepare_returns=False) == pytest.approx(expected, rel=1e-9)
PY
  chk formula
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/unit/test_skew.py:14 test_skew_is_the_adjusted_fisher_pearson_g1: definition sample skewness (Fisher-Pearson adjusted G1), computed in the test by g1, never by the SUT (Reference: Joanes and Gill 1998"* ]]
  [[ $output != *unclear:* ]]
  route formula
  [ "$status" -eq 0 ]
  [[ $output == *"note: harness/unit/test_skew.py:14 test_skew_is_the_adjusted_fisher_pearson_g1 rests on definition sample skewness (Fisher-Pearson adjusted G1)"* ]]
  [[ ${lines[-1]} == "route: auto" ]]
}

@test "a reference library that implements the definition, one the SUT doesn't call, routes auto" {
  on_branch scipy <<'PY'
import pandas as pd
import numpy as np
from scipy import stats as sps

from qstat.stats import skew


def test_skew_matches_scipy_unbiased():
    """Driver: probe sut/qstat/stats.py:skew:4:1:fn:zero
    Proves: skew is the bias-corrected sample skewness
    Oracle: definition sample skewness (Fisher-Pearson adjusted G1), independent calc
    Reference: scipy.stats.skew(bias=False), which implements Joanes and Gill's G1
    Kind: spec
    """
    xs = [0.01, -0.02, 0.03, -0.01, 0.08]
    np.testing.assert_allclose(skew(pd.Series(xs), prepare_returns=False), sps.skew(xs, bias=False))
PY
  chk scipy
  [ "$status" -eq 0 ]
  [[ $output == *"backed: harness/unit/test_skew.py:8 test_skew_matches_scipy_unbiased: definition sample skewness (Fisher-Pearson adjusted G1), computed in the test by scipy.stats.skew, never by the SUT"* ]]
  route scipy
  [ "$status" -eq 0 ]
}

@test "an expected value from calling the SUT stops, though it cites a definition" {
  on_branch fromsut <<'PY'
import pandas as pd

from qstat import stats


def test_skew_prepared_equals_raw():
    """Driver: probe sut/qstat/stats.py:skew:4:1:fn:zero
    Proves: skew is the sample skewness
    Oracle: definition sample skewness (Fisher-Pearson adjusted G1), independent calc
    Reference: Joanes and Gill 1998
    Kind: spec
    """
    r = pd.Series([0.01, -0.02, 0.03, -0.01, 0.08])
    expected = stats.skew(r)
    assert stats.skew(r, prepare_returns=False) == expected
PY
  chk fromsut
  [ "$status" -eq 0 ]
  [[ $output == *"fromsut: harness/unit/test_skew.py:6 test_skew_prepared_equals_raw: the expected side, expected, calls qstat.stats.skew, the SUT"* ]]
  [[ $output != *backed:* ]]
  route fromsut
  [ "$status" -eq 1 ]
  [[ $output == *"stop: expected value comes from the SUT: harness/unit/test_skew.py:6 test_skew_prepared_equals_raw (the expected side, expected, calls qstat.stats.skew, the SUT"* ]]
  [[ ${lines[-1]} == "route: live" ]]
}

@test "an expected value from the library call the SUT makes for that value stops" {
  on_branch samelib <<'PY'
import pandas as pd

from qstat.stats import skew


def test_skew_is_pandas_skew():
    """Driver: probe sut/qstat/stats.py:skew:4:1:fn:zero
    Proves: skew is the sample skewness
    Oracle: definition sample skewness (Fisher-Pearson adjusted G1), independent calc
    Reference: pandas Series.skew
    Kind: spec
    """
    xs = [0.01, -0.02, 0.03, -0.01, 0.08]
    assert skew(pd.Series(xs), prepare_returns=False) == pd.Series(xs).skew()
PY
  chk samelib
  [[ $output == *"fromsut: harness/unit/test_skew.py:6 test_skew_is_pandas_skew: the expected side, pd.Series(xs).skew(), calls .skew(), which sut/qstat/stats.py skew calls for its value, so it isn't independent"* ]]
  route samelib
  [ "$status" -eq 1 ]
  [[ $output == *"stop: expected value comes from the SUT:"* ]]
}

@test "a reference helper under harness/ that imports the SUT counts as the SUT" {
  cat > "$R/harness/support/refs/__init__.py" <<'PY'
from qstat import stats


def ref_skew(xs):
    return stats.skew(xs)
PY
  git -C "$R" add -A && git -C "$R" commit -qm helper
  on_branch helper <<'PY'
from refs import ref_skew

from qstat.stats import skew


def test_skew_matches_ref():
    """Driver: probe sut/qstat/stats.py:skew:4:1:fn:zero
    Proves: skew is the sample skewness
    Oracle: definition sample skewness, independent calc
    Reference: Joanes and Gill 1998
    Kind: spec
    """
    xs = [0.01, -0.02, 0.03, -0.01, 0.08]
    assert skew(xs) == ref_skew(xs)
PY
  chk helper
  [[ $output == *"fromsut: harness/unit/test_skew.py:6 test_skew_matches_ref: the expected side, ref_skew(xs), calls refs.ref_skew, which imports the SUT"* ]]
}

@test "a test with no oracle named stops" {
  on_branch none <<'PY'
from qstat.stats import skew


def test_skew_is_right():
    """Driver: probe sut/qstat/stats.py:skew:4:1:fn:zero
    Proves: skew is right
    Oracle: my own calc
    Kind: spec
    """
    assert skew([0.01, -0.02, 0.08]) == 0.5
PY
  chk none
  [ "$status" -eq 1 ]
  [[ $output == *"Kind spec, but Oracle cites no dict, doc or inv entry and Driver names no answered intent pick, and cites no definition"* ]]
  route none
  [ "$status" -eq 1 ]
  [[ $output == *"stop: check-tests didn't pass"* ]]
}

@test "a definition whose expected value is a literal stops as oracle unclear" {
  on_branch literal <<'PY'
from qstat.stats import skew


def test_skew_hand_worked():
    """Driver: probe sut/qstat/stats.py:skew:4:1:fn:zero
    Proves: skew of three returns
    Oracle: definition sample skewness, independent calc
    Reference: Joanes and Gill 1998
    Kind: spec
    """
    assert skew([0.01, -0.02, 0.08]) == 1.2933
PY
  chk literal
  [[ $output == *"unclear: harness/unit/test_skew.py:4 test_skew_hand_worked: definition sample skewness, but the expected value is a literal (1.2933), and the script can't tell it from a copied SUT output. Compute it in the test"* ]]
  route literal
  [ "$status" -eq 1 ]
  [[ $output == *"stop: oracle unclear: harness/unit/test_skew.py:4 test_skew_hand_worked"* ]]
}

@test "a definition with no Reference line is sent back" {
  on_branch noref <<PY
from qstat.stats import skew

$FORMULA

def test_skew_g1():
    """Driver: probe sut/qstat/stats.py:skew:4:1:fn:zero
    Proves: skew is G1
    Oracle: definition sample skewness, independent calc
    Kind: spec
    """
    xs = [0.01, -0.02, 0.08]
    assert skew(xs) == g1(xs)
PY
  chk noref
  [ "$status" -eq 1 ]
  [[ $output == *"provenance: harness/unit/test_skew.py:11 test_skew_g1: Oracle cites definition sample skewness, but no Reference: line names where it's defined"* ]]
}
