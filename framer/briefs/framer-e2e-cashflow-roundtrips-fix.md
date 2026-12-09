# Brief: framer-e2e-cashflow-roundtrips-fix
Proves: the cash flow round trips of stake 4 hold, the npv at irr property runs the same 200 cases each time, and the irr case newton gets wrong is pinned as a real bug.
Oracle: inv-2, inv-3, inv-4. The pinned irr case computes the IRR definition in the test.
Break: sut/bond_pricing/present_value.py:340 dropped the terminal_payment term in annuity_pv
Fails: test_cashflow_roundtrips.py::test_annuity_functions_invert_each_other
Message: AssertionError: assert False
Pattern: harness/e2e/test_cashflow_roundtrips.py
Key lines:
- harness/e2e/test_cashflow_roundtrips.py:27 derandomize=True on the npv at irr property
- harness/e2e/test_cashflow_roundtrips.py:43 strict xfail, doc-17 real bug at sut/bond_pricing/utils.py:48
- harness/e2e/test_cashflow_roundtrips.py:51-55 irr of -80, 0 x5, 36 is (36/80)**(1/6) - 1 or nan
Guesses:
- doc-17 lets irr return nan, so the pinned test accepts nan or the true root [claude]
- utils.py:48 trusts newton's converged flag, which is where a non-root gets out [claude]
