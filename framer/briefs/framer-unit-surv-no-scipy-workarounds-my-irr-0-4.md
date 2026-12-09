# Brief: framer-unit-surv-no-scipy-workarounds-my-irr-0-4
Proves: my_irr_0 starts at the midpoint of both bounds, or at the one bound given, and finds the root 0.8 of r - 0.8.
Oracle: char-9: my_irr_0 at no_scipy_workarounds.py:31-32 keeps its current outcomes
Break: sut/bond_pricing/no_scipy_workarounds.py:32 changed (lower + upper) / 2 to (lower + upper) * 2
Fails: test_midpoint_guess_inside_both_bounds_finds_root
Message: assert None is not None
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py:22-24 both bounds 0.6 and 1.0, asserts a result and 0.8 within 1e-5
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py:27 runs lower alone and upper alone
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py:36 asserts 0.8 within 1e-5
Guesses:
- the root of r - 0.8 is 0.8 by algebra, so the expected value needs no SUT run [claude]
- each mutant was applied by hand and failed the unit layer, mutmut_4 by a TypeError on None [claude]
