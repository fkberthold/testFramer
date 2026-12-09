# Brief: framer-unit-surv-no-scipy-workarounds-my-irr-0-12
Proves: my_irr_0 starts at 0 with no bounds, warns by default, and refuses lower below -1.
Oracle: char-12: my_irr_0 keeps its current outcomes at lines 28, 38, 41
Break: sut/bond_pricing/no_scipy_workarounds.py:38 set the default guess to 1
Fails: test_no_bounds_starts_at_zero_and_finds_nearest_root
Message: assert 0.9500006103515625 == 0.05 ± 1.0e-05
Pattern: harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py
Key lines:
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:9-11 a parabola with roots at 0.05 and 0.95
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:22 no bounds finds 0.05, the root next to 0
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:36 lower=-2 returns None
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:37 one UserWarning with warn left at default
Guesses:
- all four mutants were checked by hand, each fails a test [claude]
