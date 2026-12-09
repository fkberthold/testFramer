# Brief: framer-unit-chk-present-value-annuity-instalment
Proves: annuity_instalment pays doc-5's 110 and 121 for pv 210, the sinking fund payment for fv only, and adds discounted fv to pv.
Oracle: doc-5: annuity_instalment(rate=0.1, n_periods=2, pv=210) is 110 at once start and 121 at end
Break: sut/bond_pricing/present_value.py:435 return 0.0 before the fv check
Fails: test_instalment_for_pv_and_fv_adds_discounted_fv
Message: Obtained: 0.0
Key lines:
- harness/unit/test_checked_present_value_annuity_instalment.py:26-28 pv-only call must not raise, return None, or differ from 110 and 121
- harness/unit/test_checked_present_value_annuity_instalment.py:41-42 fv-only result equals fv * r / ((1+r)^n - 1)
- harness/unit/test_checked_present_value_annuity_instalment.py:55-56 pv plus fv result equals the level payment on pv + fv/(1+r)^n
Guesses:
- the sinking fund and annuity payment formulas are the standard definitions the docstring means [claude]
