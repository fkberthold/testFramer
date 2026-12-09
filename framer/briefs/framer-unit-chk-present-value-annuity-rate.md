# Brief: framer-unit-chk-present-value-annuity-rate
Proves: annuity_rate with n_periods 10, instalment 100 and fv 1593.74246 should give 0.10, as the user and Excel's RATE say. It ignores fv today, so the test strict-xfails as a real bug.
Oracle: doc-16: "Discount rate to get desired PV or FV of annuity"
Break: sut/bond_pricing/present_value.py:601 fixed the bug by subtracting fv / (1 + r) ** n_periods, so the strict xfail passed and failed the run
Fails: test_annuity_rate_meets_desired_future_value
Message: [XPASS(strict)] doc-16 real bug: sut/bond_pricing/present_value.py:587 drops fv when it is given
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_present-value-annuity-rate/test_annuity_rate_fv.py:12 strict xfail naming doc-16, real bug and sut/bond_pricing/present_value.py:587
- harness/unit/checked_present-value-annuity-rate/test_annuity_rate_fv.py:22-23 computes fv by the annuity future value formula and checks 1593.74246
- harness/unit/checked_present-value-annuity-rate/test_annuity_rate_fv.py:24-25 asserts the returned rate grows the instalments to that fv by the same formula
Guesses:
- Probe 583:5:arm:T is set aside by the user. His note: "Set aside 583:5:arm:T and mutmut_7, no oracle: no doc defines a missing pv, and Excel's RATE needs pv." [user]
- Survivor mutmut_7 is set aside by the user, by the same note [user]
- Probe 583:5:arm:F is set aside by the user. His note: "Set aside 583:5:arm:F and 584:14:cond:F, unkillable while fv is ignored." [user]
- Probe 584:14:cond:F is set aside by the user, by the same note [user]
- A dispatch note says framer-e2e-cashflow-roundtrips already closed 584:14:cond:F [claude]
- Survivor mutmut_1 (1 -> 2 at line 537) has no test here. User's note does not name it. I guess it falls with the other set-aside items, so the live read should confirm it [claude]
- The kill check will still list these probes and survivors as not caught [claude]
