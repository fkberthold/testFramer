# Brief: framer-unit-chk-present-value-annuity-pv
Proves: annuity_pv at 10% matches the documented 3803.03975315 and 3072.28355285, and pays 1 per period by default.
Oracle: doc-4: annuity_pv(rate=0.1, n_periods=15, instalment=500) is 3803.03975315
Break: sut/bond_pricing/present_value.py:299 default instalment=1 changed to 2
Fails: test_annuity_pv_default_instalment_is_one_per_period
Message: assert 15.212159012616732 == 7.6060795062999995
Pattern: harness/unit/test_checked_present_value_pvaf.py
Key lines:
- harness/unit/test_checked_present_value_annuity_pv.py:22-23 assert the two documented values to 8 places
- harness/unit/test_checked_present_value_annuity_pv.py:36 default call equals 3803.03975315 / 500
- harness/unit/test_checked_present_value_annuity_pv.py:37 default call equals the ordinary annuity closed form for pmt 1
Guesses:
- the documented value scales linearly with instalment, so pmt 1 gives 3803.03975315 / 500 [claude]
