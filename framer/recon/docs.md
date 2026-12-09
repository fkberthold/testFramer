STATUS: done
UPDATED: 19:21
LINE: HOLES: 3 conflicts: doc-9 breakup ignores fv, doc-10 coupon dates reversed, doc-11 daycount falls back
INTENT: 17 found, 3 unknown: char-1 zero-yield duration nan, char-2 pv zero becomes one, char-3 bad daycount assertion
---
Counts: 14 doc, 4 inv, 3 char. Confidence: high 12 (doc-1,3,4,5,6,7,12,13, inv-1 to inv-4), medium 5 (doc-2,8,9,11,14), low 1 (doc-10), none 3 (char-1 to char-3). Message entries: 1 (doc-12).

Sources read: sut/README.md, sut/CHANGELOG.md, sut/docs/index.md (includes README and automodule docstrings), docstrings in sut/bond_pricing/present_value.py and simple_bonds.py, git log of .framer/sut-src (24 commits), GitHub issues 1, 6, 8, 9, 11 via issues.sh (5 calls, log .framer/recon/issues.calls). No in-repo tests exist. No API specs (library). Not yet read: zero_curve_bond_price.py, key_rates.py, utils.py docstrings.

Holes: the SUT has no tests directory. All 11 GitHub issues are closed.

Runs: .framer/logs/docs/breakup.log, keys.log, dur0.log, pv0.log, rt.log, daycount.log, baddc.log (script .framer/logs/docs/scripts/probe.py)

Citation fixes for the append-only file: doc-12 cites sut/README.md:21, the right line is sut/README.md:17. doc-13 cites sut/CHANGELOG.md:33, the right line is sut/CHANGELOG.md:30-32.

Environment finding: commit f703628 says isda_daycounters is on the import path, but the stand-up venv imports bond_pricing with no_isda True and prints the isda warning. Every date-mode doctest that assumes 30/360 differs in this venv.

Conflicts:
- doc-9. Doc: "If pv and fv are given, discounted value of fv is added to pv" (sut/bond_pricing/present_value.py:629). Code: `instalment = annuity_instalment(rate=rate, n_periods=n_periods, pv=pv, ...)` (present_value.py:688) drops fv and terminal_payment.
- doc-10. Doc: "next_coupon: Next coupon date (only if settle is None)" (simple_bonds.py:190). Code: `next_coupon = None` when settle is None (simple_bonds.py:65).
- doc-11. Doc: doctest accrued 2.311111, clean 94.33211716 (simple_bonds.py:199-201, 306-308). Code: ACT/365 fallback (simple_bonds.py:532) gives 2.30137 and 94.33184 here.

## Briefs

## intent-doc-9
Kind: intent
Q: When a user asks annuity_instalment_breakup to split a loan payment and also gives a future value or a balloon payment, should the payment include them?
Terms: fv is a target value at the end. terminal_payment is a balloon paid at the end. "breakup" splits each payment into interest and principal.
Doc: "If pv and fv are given, discounted value of fv is added to pv" (sut/bond_pricing/present_value.py:629), and terminal_payment is listed as a parameter.
Code: `instalment = annuity_instalment(rate=rate, n_periods=n_periods, pv=pv, immediate_start=..., ...)` (sut/bond_pricing/present_value.py:688) passes only pv, so fv and terminal_payment have no effect.
Intent: medium. The docstring lists both parameters with meanings. The doctests only use pv.
Options: doc, code, ask
If doc: tests assert Instalment equals annuity_instalment with the same pv, fv and terminal_payment (766.67 in the probe). A user sees a payment that pays off the balloon. Risk: today's code fails these tests.
If code: tests assert fv and terminal_payment are ignored (Instalment 576.19 for pv=1000, fv=500, terminal_payment=100). A user sees a payment that ignores the balloon. Risk: pins a silent wrong number.
Evidence: ran `python -I probe.py breakup`: "'Instalment': np.float64(576.1904761904759)" and "instalment pv+fv+tp 766.6666666666662" (.framer/logs/docs/breakup.log)
Rec: doc [claude]
Why: The parameters exist only to be used, and the docstring says what they do. Ignoring them gives a wrong number with no error, which the edge-case stake forbids.
Unanswered: no test pins fv or terminal_payment in the breakup. pv-only tests still run.

## intent-doc-10
Kind: intent
Q: When a user prices a bond, when should the result include the next and previous coupon dates?
Terms: settle is the settlement date. settle None means maturity is given in years with no dates.
Doc: "next_coupon: Next coupon date (only if settle is None)" (sut/bond_pricing/simple_bonds.py:190). Also "next_coupon: Next coupon date (None if settle is None)" (simple_bonds.py:108).
Code: `next_coupon = None` and `prev_coupon = None` in the settle-None branch (sut/bond_pricing/simple_bonds.py:65-66). Dates come back only when settle is given.
Intent: high for the code reading. Two docstrings disagree, and the doctest at simple_bonds.py:206 shows NaN coupons in years mode.
Options: doc, code, ask
If doc: tests assert coupon dates appear only in years mode. A user sees no dates when giving real dates. Risk: makes no sense, since years mode has no dates.
If code: tests assert dates when settle is given and None when it is not, under keys NextCoupon and PreviousCoupon. A user sees today's output. Risk: low.
Evidence: ran `python -I probe.py keys`: "'NextCoupon': None, 'PreviousCoupon': None" for years mode and "'NextCoupon': Timestamp('2013-01-01 00:00:00')" for settle 2012-04-15 (.framer/logs/docs/keys.log)
Rec: code [claude]
Why: The line at 190 reads as a typo for "None if settle is None", which line 108 says. Years mode has no calendar, so it can't have coupon dates.
Unanswered: tests follow line 108 and the doctest, as code.

## intent-doc-11
Kind: intent
Q: When a user prices a bond with real dates and no daycount, which day count should apply: 30/360 as the docstring examples show, or ACT/365 as this install gives?
Terms: daycount is the rule that turns days into year fractions. 30/360 counts each month as 30 days. ACT/365 counts actual days over 365. isda_daycounters is the optional module that supplies 30/360.
Doc: doctest "AccruedInterest 2.311111", "CleanPrice 94.332117" (sut/bond_pricing/simple_bonds.py:199-201) and "94.33211716" (simple_bonds.py:308). README: "For any `daycount` other than simple counting of days (ACT/365 in ISDA terminology), this packages relies on the `isda_daycounters` module" (sut/README.md:17).
Code: `default_daycounter = thirty360` (simple_bonds.py:497) when isda imports, else `default_daycounter = SimpleDayCount` (simple_bonds.py:519) with a warning (simple_bonds.py:532).
Intent: medium. The docstrings assume 30/360, and commit f703628 says the user put ISDA date mode in scope.
Options: doc, code, ask
If doc: tests assert the 30/360 values and need isda_daycounters importable. A user with isda sees 94.33211716. Risk: tests fail until the stand-up makes isda import.
If code: tests assert the ACT/365 values this venv gives (accrued 2.3013698630136985, clean 94.33184266813379). A user without isda sees a different price plus a warning. Risk: pins the fallback and leaves ISDA mode untested.
Evidence: ran `python -I probe.py daycount`: "no_isda True" and "2.3013698630136985" (.framer/logs/docs/daycount.log)
Rec: doc [claude]
Why: the user brought ISDA date mode into scope, and the docstrings state 30/360 numbers. The venv not importing isda looks like a stand-up gap, not intent.
Unanswered: date-mode value tests wait. Years-mode tests run.

## intent-char-1
Kind: intent
Q: When a user asks for the duration of a bond at a zero yield, what should they get?
Terms: duration is the weighted average time of the cash flows. yld is the yield to maturity. nan means "not a number".
Doc: none found. Searched README, CHANGELOG, the bond_duration docstring and the issues list.
Code: `dur = (1+y)/y - ...` (sut/bond_pricing/simple_bonds.py:403) divides by the yield, so y=0 gives nan.
Intent: low. User's stake says zero rates give a clear answer or a clear error, never a wrong number.
Options: current, value, ask
If current: tests assert nan plus a RuntimeWarning. A user sees nan. Risk: nan flows on into sums silently.
If value: tests assert the closed-form zero-yield duration (cash-weighted average time). A user sees a number. Risk: fails today.
Evidence: ran `python -I probe.py dur0`: "dur yld=0 nan" and "price yld=0 125.0" (.framer/logs/docs/dur0.log)
Rec: value [claude]
Why: Zero-rate duration has a plain closed form, and the price works at zero. The stake asks for a clear answer.
Unanswered: a characterization test pins nan, labeled char.

## intent-char-2
Kind: intent
Q: When a user asks for the instalment or the number of periods with a present value of zero, what should they get?
Terms: pv is the present value. `pv or 1` is Python for "use 1 when pv is 0 or missing".
Doc: none found. Searched README and the annuity docstrings.
Code: `pv = pv or 1` (sut/bond_pricing/present_value.py:436) turns pv=0 into pv=1.
Intent: low. The default of 1 is meant for a missing pv. Zero hitting it looks accidental.
Options: current, zero, ask
If current: tests assert instalment 0.57619 for pv=0, rate 10%, 2 periods. A user sees a payment for a loan of 1. Risk: silent wrong number.
If zero: tests assert instalment 0 and periods 0 for pv=0. A user sees 0. Risk: fails today.
Evidence: ran `python -I probe.py pv0`: "instalment pv=0 0.5761904761904759" and "periods pv=0 0.010497308216578717" (.framer/logs/docs/pv0.log)
Rec: zero [claude]
Why: A zero loan needs no payment. The stake forbids a wrong number on edge inputs.
Unanswered: a char test pins today's value, labeled char.

## intent-char-3
Kind: intent
Q: When a user passes a daycount name the package doesn't know, what should happen?
Terms: daycount is the day-count rule name. AssertionError is the error Python raises from an assert, which is skipped when Python runs with -O.
Doc: none found. Searched README and the daycount docstrings, which list no valid names.
Code: `assert daycount in daycounters, ("Unknown daycount ...")` (sut/bond_pricing/simple_bonds.py:52) raises AssertionError.
Intent: low.
Options: current, valueerror, ask
If current: tests assert AssertionError with "Unknown daycount bogus". A user sees that message. Risk: under python -O the check vanishes and a KeyError follows.
If valueerror: tests assert a ValueError naming the daycount. Risk: fails today.
Evidence: ran `python -I probe.py baddc`: "AssertionError: Unknown daycount bogus. isda_daycounters not available" (.framer/logs/docs/baddc.log)
Rec: current [claude]
Why: The message is clear and names the problem. The error type is a detail the stake doesn't require.
Unanswered: tests assert an error with the message, as current.
