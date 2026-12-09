# Brief: framer-unit-chk-present-value-annuity-fv
Proves: annuity_fv returns the docstring example and, with defaults, the textbook FV of 1 per period in arrears.
Oracle: doc-23: "The future value of the annuity", docstring example 15886.24084708
Break: sut/bond_pricing/present_value.py:386 return None instead of tv[()]
Fails: test_annuity_fv_defaults_are_unit_instalment_paid_in_arrears
Message: assert None == 31.77248169415656
Pattern: harness/unit/test_checked_present_value_fvaf.py
Key lines:
- harness/unit/test_checked_present_value_annuity_fv.py:7-9 textbook ordinary annuity FV, computed in the test
- harness/unit/test_checked_present_value_annuity_fv.py:20 asserts the docstring example value
- harness/unit/test_checked_present_value_annuity_fv.py:32 asserts defaults match the textbook FV of 1 per period
Guesses:
- the default first flow is at period end, as the docstring's Else branch says [claude]
