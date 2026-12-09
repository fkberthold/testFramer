# Brief: framer-unit-surv-no-scipy-workarounds-bracket-root-37
Proves: bracket_root brackets a root at 0.305 under a guess of 1 as [0.30, 0.31], so the 4 downward-search mutants fail.
Oracle: char-10: bracket_root keeps its current outcomes at lines 75 and 76
Break: sut/bond_pricing/no_scipy_workarounds.py:76 set R = L - step
Fails: test_root_below_guess_gets_one_percent_bracket
Message: assert 0.2899999999999999 == 0.31 ± 1.0e-09
Pattern: harness/unit/test_survivor_no_scipy_workarounds_no_scipy_warn_1.py
Key lines:
- harness/unit/test_survivor_no_scipy_workarounds_bracket_root_37.py:15 calls bracket_root with f(x) = x - 0.305 and guess 1
- harness/unit/test_survivor_no_scipy_workarounds_bracket_root_37.py:16-17 asserts L 0.30 and R 0.31
Guesses:
- the expected bracket is the grid step around the root, from the 1% grid the code walks first [claude]
