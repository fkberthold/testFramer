# Brief: framer-unit-chk-present-value-annuity-instalment-breakup
Proves: annuity_instalment_breakup returns the documented period 6 dict, defaults to period 1, and its Instalment should count fv and the balloon payment.
Oracle: doc-9: the Instalment matches annuity_instalment with the same pv, fv and terminal_payment, 766.67 here
Break: sut/bond_pricing/present_value.py:615 changed the period_no default from 1 to 2, as mutmut_5 does
Fails: test_breakup_default_period_is_the_first
Message: assert 2 == 1
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:26-27 each part equals the docstring example to 8 places
- harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:35 strict xfail names doc-9 real bug at present_value.py:688
- harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:46-48 expects the level payment on pv plus discounted fv less discounted balloon
- harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:62-65 no period_no gives period 1, opening pv, interest pv times rate
Guesses:
- the balloon payment lowers the effective pv by its discounted value, which gives the bead's 766.67 [claude]
Ask the user:
- set aside survivor mutmut_1 (terminal_payment default 0 to 1, line 614). The body never reads terminal_payment, so no test can kill it until doc-9 is fixed. The strict xfail test will catch it then.
