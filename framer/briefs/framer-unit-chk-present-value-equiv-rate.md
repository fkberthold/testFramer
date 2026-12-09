# Brief: framer-unit-chk-present-value-equiv-rate
Proves: equiv_rate returns doc-3's converted rates, and its frequencies default to annual.
Oracle: doc-3: equiv_rate(0.1, 1, [1, 2, 12, 365, inf]) is [0.1, 0.0976177, 0.09568969, 0.09532262, 0.09531018], reverse gives [0.1, 0.1025, ...]
Break: sut/bond_pricing/present_value.py:141 set default to_freq=1 to to_freq=2
Fails: test_equiv_rate_defaults_are_annual
Message: assert 0.1 == 0.1025
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_checked_present_value_equiv_rate.py:25 asserts a value comes back, which catches the fn none probe
- harness/unit/test_checked_present_value_equiv_rate.py:27-29 asserts doc-3's annual-to-other values and the same annual growth
- harness/unit/test_checked_present_value_equiv_rate.py:43 asserts doc-3's reverse values
- harness/unit/test_checked_present_value_equiv_rate.py:54-56 asserts the defaults read and return annual rates
Guesses:
- the signature's default of 1 means annual, as doc-3 and README say from_freq=1 is annual [claude]
