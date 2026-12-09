# Brief: framer-unit-annuity-values
Proves: annuity pv, fv, instalment, perpetuity rate and periods match Excel, issues 8, 9, 11 and the closed forms, and pv=0 gives 0.
Oracle: doc-4, doc-5, doc-6, doc-7, doc-8, char-2 (the user's intent-char-2 pick: zero)
Break: sut/bond_pricing/present_value.py:442 dropped the immediate_start divide by (1+r)
Fails: test_annuity_instalment_immediate_and_deferred_start
Message: assert 120.99999999999994 == 110 ± 1.1e-06
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_annuity_values.py:30 annuity_pv equals 3803.03975315 and the closed form
- harness/unit/test_annuity_values.py:45-46 instalment 110 now and 121 in arrears
- harness/unit/test_annuity_values.py:62-63 perpetuity rate 0.1 and 1/9
- harness/unit/test_annuity_values.py:77-78 annuity_fv equals the closed form for both starts
- harness/unit/test_annuity_values.py:107 pv=0 expects 0, strict xfail at present_value.py:436 and :496
Guesses:
- the pv=0 periods case uses instalment 100, rate 10% [claude]
