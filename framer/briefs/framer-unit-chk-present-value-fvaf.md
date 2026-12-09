# Brief: framer-unit-chk-present-value-fvaf
Proves: fvaf(r=[0, 0.1], n=10) returns an array equal to the documented [10.0, 15.9374246], held by assert.
Oracle: doc-1: fvaf(r=0.1, n=10) is 15.9374246 and fvaf at r=0 equals n (10.0)
Break: sut/bond_pricing/present_value.py:72 added return None at the top of fvaf
Fails: test_fvaf_returns_documented_array
Message: FAILED harness/unit/test_checked_present_value_fvaf.py::test_fvaf_returns_documented_array
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_checked_present_value_fvaf.py:15 calls fvaf with the docstring's rate list
- harness/unit/test_checked_present_value_fvaf.py:16-18 asserts an ndarray equal to [10.0, 15.9374246]
Guesses:
- rounding to 8 places matches the docstring's 8 place rounding [claude]
