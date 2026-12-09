# Brief: framer-unit-chk-present-value-pvaf
Proves: pvaf(r=0.1, n=10) is the documented 6.14456711 and the closed form (1-(1+r)^-n)/r.
Oracle: doc-1: pvaf(r=0.1, n=10) is 6.14456711
Break: sut/bond_pricing/present_value.py:40 return None at the top of pvaf
Fails: test_pvaf_ten_periods_at_ten_percent
Message: assert None is not None
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_checked_present_value_pvaf.py:7-9 annuity factor closed form, independent calc
- harness/unit/test_checked_present_value_pvaf.py:21-24 calls pvaf and asserts not None, the doc value and the closed form
Guesses:
- none
