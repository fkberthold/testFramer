# Brief: framer-unit-chk-present-value-duration
Proves: duration is the Macaulay duration for the doc example, semi-annual flows and given cf_t times.
Oracle: doc-26: docstring example 1.99800731, Macaulay duration computed in the test
Break: sut/bond_pricing/present_value.py:226 changed 1/cf_freq to 1*cf_freq
Fails: test_duration_semiannual_cash_flows_space_by_half_years
Message: assert 2.956734847770761 == 1.456734847770761
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_present-value-duration/test_duration.py:7-10 Macaulay helper, sum(t PV) / sum(PV) with discrete compounding
- harness/unit/checked_present-value-duration/test_duration.py:24-25 doc example 1.99800731 and the helper
- harness/unit/checked_present-value-duration/test_duration.py:39 semi-annual flows at 0.5, 1, 1.5 years
- harness/unit/checked_present-value-duration/test_duration.py:53 array cf_t at 0.25, 2, 5 years
- harness/unit/checked_present-value-duration/test_duration.py:67 list cf_t, strict xfail, real bug at present_value.py:232
Guesses:
- default duration means Macaulay, as the doc example's 1.998 at times 1 to 4 shows [claude]
- a plain list counts as the documented sequence of floats for cf_t [claude]
