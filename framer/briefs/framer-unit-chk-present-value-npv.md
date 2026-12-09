# Brief: framer-unit-chk-present-value-npv
Proves: npv gives the docstring's values for [-100, 150, -50, 75], and cf_freq=2 spaces flows half a year apart.
Oracle: doc-2: npv is 59.32713221, 59.15230661 with comp_freq=2, 62.29348882 immediate, 50.17921321 and 38.33344284 with cf_t
Break: sut/bond_pricing/present_value.py:133 one_npv returns 0.0
Fails: test_npv_documented_end_of_period_value
Message: FAILED harness/unit/test_checked_present_value_npv.py::test_npv_documented_end_of_period_value
Pattern: none, writer bead
Key lines:
- harness/unit/test_checked_present_value_npv.py:11 textbook NPV helper, independent of the SUT
- harness/unit/test_checked_present_value_npv.py:20-22 doc-2 values for default, comp_freq 2 and immediate start
- harness/unit/test_checked_present_value_npv.py:32 doc-2 values for explicit cf_t at 5% and 8%
- harness/unit/test_checked_present_value_npv.py:43-46 cf_freq 2 against the helper, kills mutmut_9
Guesses:
- probe 124:9:arm:T is set aside, crash only, per the user's note in the bead notes [claude]
