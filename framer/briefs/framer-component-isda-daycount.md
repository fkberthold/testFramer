# Brief: framer-component-isda-daycount
Proves: the default day count is ISDA 30/360 with doc-11's values, and the ACT/365 fallback accrues 8 times 105 days over 365 and warns.
Oracle: doc-11: accrued 2.311111, clean 94.33211716, duration 6.67870867. doc-12: the isda_daycounters warning
Break: sut/bond_pricing/simple_bonds.py:520 divide by 360.0 in SimpleDayCount.year_fraction
Fails: test_simple_daycount_accrues_act_365_fixed
Message: assert 2.3333333333333335 == 2.3013698630136985
Pattern: harness/component/test_pattern.py
Key lines:
- harness/component/test_isda_daycount.py:25-27 asserts doc-11 accrued, clean price and duration
- harness/component/test_isda_daycount.py:41-42 ACT/365 accrued computed in the test, and not the 30/360 value
- harness/component/test_isda_daycount.py:56-58 asserts the warning text, keys and no_isda
Guesses:
- the duration example at simple_bonds.py:329 omits freq, so it runs at the default freq 2. doc-11 says freq 1, where the SUT gives 6.86879196 [claude]
- doc-12's stderr message is a UserWarning, checked with pytest.warns [claude]
