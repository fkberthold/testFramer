# Brief: framer-e2e-cashflow-roundtrips
Proves: npv at irr is 0, the four annuity functions invert each other with immediate_start and terminal_payment, equiv_rate a to b and back returns the rate, and par to zero to par returns the par yields.
Oracle: inv-2, inv-3, inv-4
Break: sut/bond_pricing/present_value.py:175 changed log1p(rate/from_freq) to log1p(2*rate/from_freq), one direction of equiv_rate
Fails: test_equiv_rate_there_and_back_returns_the_rate
Message: FAILED test_cashflow_roundtrips.py::test_equiv_rate_there_and_back_returns_the_rate
Pattern: harness/e2e/test_pattern.py
Key lines:
- harness/e2e/test_cashflow_roundtrips.py:39 npv at the irr rate is within 1e-6 of the cash flow scale
- harness/e2e/test_cashflow_roundtrips.py:55-59 instalment, periods and rate come back from annuity_pv's pv
- harness/e2e/test_cashflow_roundtrips.py:72 rate 0 annuity with a terminal payment, strict xfail, real bug
- harness/e2e/test_cashflow_roundtrips.py:84 equiv_rate there and back returns the input rate
- harness/e2e/test_cashflow_roundtrips.py:100 zero_to_par returns the drawn par yields
Guesses:
- Annuity draws use n of 2 or more and a terminal payment at most one instalment, so each inverse has one answer [claude]
- Par curves are drawn smooth, steps of 0.2% at most, so the bootstrap stays real [claude]
- irr draws need inflows above 5% of the outflow, so a root exists [claude]
- Tolerances 1e-6 to 1e-9 are mine, no entry gives one [claude]
- A first red run dropped terminal_payment in annuity_pv (line 340) and failed test_annuity_functions_invert_each_other, log framer-e2e-cashflow-roundtrips-red.log
