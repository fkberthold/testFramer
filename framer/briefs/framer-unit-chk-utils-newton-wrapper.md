# Brief: framer-unit-chk-utils-newton-wrapper
Proves: newton_wrapper returns the root when Newton converges, nan with a warning by default when it fails, and the root through the no-scipy fallback.
Oracle: doc-17: the root if found, numpy.nan otherwise, warn issues a warning when returning nan, falls back on my_irr without scipy
Break: sut/bond_pricing/utils.py:46 pass None to my_irr in place of f, as mutmut_5 does
Fails: test_without_scipy_falls_back_and_finds_the_root
Message: TypeError: 'NoneType' object is not callable
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_utils-newton-wrapper/test_newton_wrapper.py:19 the docstring example x**2 - x from 0.8 gives 1.0
- harness/unit/checked_utils-newton-wrapper/test_newton_wrapper.py:33-34 x**2 + 1 with warn=False gives nan and no warning at all
- harness/unit/checked_utils-newton-wrapper/test_newton_wrapper.py:46-47 x**2 + 1 by default issues a warning and gives nan
- harness/unit/checked_utils-newton-wrapper/test_newton_wrapper.py:61-62 scipy.optimize blocked, x - 0.05 from 0.1 gives 0.05 within 1e-5
Guesses:
- scipy itself emits no warning for x**2 + 1 with disp=False, so warn=False means none at all [claude]
- bisection stops at abs(f) under 1e-6, so 1e-5 is a safe tolerance for the fallback root [claude]
