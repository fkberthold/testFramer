# Brief: framer-unit-rate-values
Proves: pvaf, fvaf, npv and equiv_rate give their documented values and closed forms, and pvaf and fvaf at r=0 give n with no RuntimeWarning.
Oracle: doc-1, doc-2, doc-3
Break: sut/bond_pricing/present_value.py:43 and sut/bond_pricing/present_value.py:73 set np.seterr(invalid=None), as mutants pvaf_5 and fvaf_5 do
Fails: test_pvaf_at_zero_rate_is_n_without_warning
Message: AssertionError: assert ['invalid val...ed in divide'] == []
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_rate_values.py:37 pvaf(0.1, 10) is 6.14456711
- harness/unit/test_rate_values.py:56-57 pvaf at r=0 is n with no warning
- harness/unit/test_rate_values.py:71-72 fvaf at r=0 is 10 with no warning
- harness/unit/test_rate_values.py:90 npv hits each doc value
- harness/unit/test_rate_values.py:117-118 equiv_rate both ways against doc values
Guesses:
- a warning at r=0 is a defect, since the docstring example prints only the array [claude]
- pvaf at r=0 is n, the limit of the annuity factor, which no doc states [claude]
