# Brief: framer-component-noscipy-solver
Proves: the no-scipy fallback finds doc-17's root 1.0, returns nan with no root, zeroes a par bond's npv at its coupon rate, and bisection stops within tol.
Oracle: doc-17: the fallback returns the root if found, nan otherwise. inv-2: npv at the irr is 0
Break: sut/bond_pricing/no_scipy_workarounds.py:94 flipped the sign test so bisection keeps the wrong half
Fails: test_bisection_stops_within_tolerance
Message: E       AssertionError
Pattern: harness/component/test_pattern.py
Key lines:
- harness/component/test_noscipy_solver.py:11-13 npv helper, the textbook formula, no SUT call
- harness/component/test_noscipy_solver.py:30 doc-17 example root 1.0
- harness/component/test_noscipy_solver.py:41 doc-17 example nan
- harness/component/test_noscipy_solver.py:54-55 npv at the root matches npv at the par yield, and the root is the coupon rate
- harness/component/test_noscipy_solver.py:69 the bracket holds the par yield
- harness/component/test_noscipy_solver.py:83 bisection within 1e-9 of 3/10
Guesses:
- the fallback functions have no docstrings, so doc-17 on newton_wrapper is their contract [claude]
- the bead's stake 6 is file line 6 of stakes.md, which is counted stake 4 [claude]
