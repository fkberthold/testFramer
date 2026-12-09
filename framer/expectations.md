# Expectations

The oracle for every test. Append only. Add each entry at the end with one
`cat >> .framer/expectations.md <<'EOF'` command, and never rewrite the file,
since several writers append at once. A correction is a new entry with
`Supersedes: <id>`.

    ### doc-12 (rank 2) [claude]
    Claim: GET /items returns at most `limit` items, 100 by default.
    Source: sut/docs/api.md:42
    Layer: api
    Area: sut/app/items.py
    Stake: stake 1, area 2
    Confidence: medium, the docs state it and no test checks it
    Conflict: sut/app/items.py:31 defaults to 50 [claude]

| Kind | Rank | Source | Appended by |
|---|---|---|---|
| dict | 1 | User's walkthrough, or interviewers through the user | framer-dictate |
| doc | 2 | written intent: in-repo docs, project site, human-written specs, help text, error messages, commit messages, the changelog, existing tests and their names, issues and PRs | framer-docs |
| inv | 3 | invariants reasoned from the domain or other entries | framer-docs |
| char | 4 | current behavior, labeled. Specs generated from code rank here. | framer-docs |

The writer of a kind numbers it, one counter per kind. `Source:` is a path and
line from the root, `commit <short sha> "<subject>"`, or a URL with its read
date. `Area:` is the code path the claim is about, so RECON.md can group
entries by risk area. `Stake:` follows `Area:` when a stake covers the claim:
`stake <n>` for line n of `.framer/stakes.md`, `area <n>` for the nth ranked
area in `recon/stakes.md`, comma separated. Leave it out when neither names
one. The viewer's stake view links entries through it. `Confidence:` rates how sure the source makes the
intent: high, medium, low or none, then why. A `char` entry the docs lane
writes for a behavior nothing states says `none` and what was searched.
`Layer:` is e2e, api, component or unit. `Conflict:` is a doc and code disagreement, a finding for
The user. `Open:` is an ambiguity read back and not settled, and an entry with
`Open:` can't back a test. User's accepted `dict` entries carry `[agreed]`.
The gate appends `inv` and `char` entries that workers propose. Test code names
its entry IDs. A test backed only by `char` says `Kind: characterization`,
unless the user's answer to its intent pick states the intent.

### doc-1 (rank 2) [claude]
Claim: pvaf(r=0.1, n=10) is 6.14456711 and fvaf(r=0.1, n=10) is 15.9374246. fvaf at r=0 equals n (10.0).
Source: docstring sut/bond_pricing/present_value.py:17
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 3, area 2
Confidence: high, the docstring examples state the values and they match the closed form (1-(1+r)^-n)/r

### doc-2 (rank 2) [claude]
Claim: npv(cf=[-100, 150, -50, 75], rate=0.05) is 59.32713221. With comp_freq=2 it is 59.15230661. With immediate_start=True it is 62.29348882. With cf_t=[0, 2, 5, 7] at 5% and 8% it is 50.17921321 and 38.33344284.
Source: docstring sut/bond_pricing/present_value.py:81
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 3, area 2
Confidence: medium, the docstring's examples name each value (specific: high)

### doc-3 (rank 2) [claude]
Claim: equiv_rate(0.1, from_freq=1, to_freq=[1, 2, 12, 365, inf]) is [0.1, 0.0976177, 0.09568969, 0.09532262, 0.09531018], and the reverse conversion to annual gives [0.1, 0.1025, 0.10471307, 0.10515578, 0.10517092].
Source: docstring sut/bond_pricing/present_value.py:142
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 3, stake 4, area 2
Confidence: high, the docstring states the values and they match the standard (1+r/m)^m identity

### doc-4 (rank 2) [claude]
Claim: annuity_pv(rate=0.1, n_periods=15, instalment=500) is 3803.03975315, and for n_periods 10 it is 3072.28355285.
Source: docstring sut/bond_pricing/present_value.py:301
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 3, area 2
Confidence: high, the docstring states it and it matches Excel PV(10%,15,-500)

### doc-5 (rank 2) [claude]
Claim: annuity_instalment(rate=0.1, n_periods=2, pv=210, immediate_start=True) is 110, and with immediate_start=False it is 121.
Source: https://github.com/jrvarma/bond_pricing/issues/8 (read 2026-12-09)
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 5, stake 6, area 2
Confidence: high, issue 8 reports it, CHANGELOG.md:9 records the fix in 1.0.0, and the docstring at present_value.py:430 shows [110., 121.]

### doc-6 (rank 2) [claude]
Claim: annuity_rate for a perpetuity (n_periods infinite) with instalment=100, pv=1000 is 0.1, and with immediate_start=True it is 0.11111111. The perpetuity branch honors cf_freq and comp_freq.
Source: https://github.com/jrvarma/bond_pricing/issues/11 (read 2026-12-09)
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 5, stake 6, area 2
Confidence: high, issue 11 states the intent, CHANGELOG.md:2 records the fix, and the docstring at present_value.py:578 shows [0.1, 0.11111111]

### doc-7 (rank 2) [claude]
Claim: annuity_fv gives the same future value whether immediate_start is True or False.
Source: https://github.com/jrvarma/bond_pricing/issues/9 (read 2026-12-09)
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 5, area 2
Confidence: high, the maintainer states "the future value of an annuity does not depend on whether the annuity starts immediately" and CHANGELOG.md:10 records the fix

### doc-8 (rank 2) [claude]
Claim: annuity_periods(rate=[0, 0.1], instalment=500, pv=3803.04) is [7.60608, 15.00000216], and with round2int_digits=4 the 10% case returns exactly 15.
Source: docstring sut/bond_pricing/present_value.py:449
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 3, stake 5, area 2
Confidence: medium, the docstring's examples state it (specific: high)

### doc-9 (rank 2) [claude]
Claim: annuity_instalment_breakup takes fv ("If pv and fv are given, discounted value of fv is added to pv") and terminal_payment, so its Instalment matches annuity_instalment called with the same pv, fv and terminal_payment.
Source: docstring sut/bond_pricing/present_value.py:629
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 6, area 2
Confidence: medium, the docstring documents both parameters plainly
Conflict: sut/bond_pricing/present_value.py:688 calls annuity_instalment with pv only, so fv and terminal_payment are ignored. Ran: rate=0.1, n=2, pv=1000, fv=500, terminal_payment=100 gave Instalment 576.19, while annuity_instalment with the same inputs gave 766.67 (.framer/logs/docs/breakup.log) [claude]

### doc-10 (rank 2) [claude]
Claim: bond_price_breakup returns next_coupon and prev_coupon "only if settle is None".
Source: docstring sut/bond_pricing/simple_bonds.py:190
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Stake: area 1
Confidence: low, bond_coupon_periods' docstring at simple_bonds.py:108 says the opposite ("None if settle is None"), and the doctest at simple_bonds.py:206 shows NaN coupons when settle is None
Open: the two docstrings disagree. The return docstring likely has the condition reversed
Conflict: sut/bond_pricing/simple_bonds.py:65 sets both to None when settle is None. Ran: settle None gave 'NextCoupon': None, 'PreviousCoupon': None, and settle 2012-04-15 gave Timestamp 2013-01-01 and 2012-01-01. Keys are NextCoupon and PreviousCoupon, not next_coupon (.framer/logs/docs/keys.log) [claude]

### doc-11 (rank 2) [claude]
Claim: in date mode with the default daycount, bond_price(settle="2012-04-15", mat="2022-01-01", cpn=0.08, yld=0.088843, freq=1) is 94.33211716 with accrued interest 2.311111 (a 30/360 count), and bond_duration on the same bond is 6.67870867.
Source: docstring sut/bond_pricing/simple_bonds.py:306
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Stake: stake 3, area 1
Confidence: medium, the docstring examples at simple_bonds.py:196-230 and 306-320 state it. Commit f703628 brought ISDA date mode into scope [user]
Conflict: sut/bond_pricing/simple_bonds.py:532 falls back to ACT/365 when isda_daycounters fails to import. Ran in the stand-up venv: no_isda True, accrued 2.3013698630136985, clean 94.33184266813379 (.framer/logs/docs/daycount.log, keys.log) [claude]

### doc-12 (rank 2) [claude]
Claim: without isda_daycounters, the package warns that only the 'simple' (ACT/365) daycount is available and points to the isda_daycounters download.
Source: sut/README.md:21
Message: sut/bond_pricing/simple_bonds.py:526 stderr "Module isda_daycounters is not installed. Only 'simple' daycount (basically ACT/365) is available."
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Stake: area 1
Confidence: high, the README and the module docstring at simple_bonds.py:10-13 both state the isda dependency

### doc-13 (rank 2) [claude]
Claim: a bond settled on a coupon date is treated as ex-interest: accrued interest is 0, the clean price is the same as the formula gives, and the coupon count is right.
Source: sut/CHANGELOG.md:33
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Stake: stake 5, area 1
Confidence: high, CHANGELOG 0.6.3 "Fixed bug when bond priced on coupon day", issue 1 (https://github.com/jrvarma/bond_pricing/issues/1, read 2026-12-09) and the code comment at simple_bonds.py:67-70 agree

### doc-14 (rank 2) [claude]
Claim: bond_yield returns np.nan when the root finder fails, and bond_yield(mat=10.25, cpn=0.08, price=93.37, freq=2) is 0.09000592.
Source: docstring sut/bond_pricing/simple_bonds.py:455
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Stake: stake 3, stake 5, area 1
Confidence: medium, the docstring's Returns section states it (specific: high)

### char-1 (rank 4) [claude]
Claim: bond_duration at a zero yield returns nan with a divide-by-zero RuntimeWarning, while bond_price at a zero yield returns a number.
Source: sut/bond_pricing/simple_bonds.py:403
Ran: `python -I probe.py dur0` printed "dur yld=0 nan" and "price yld=0 125.0" (.framer/logs/docs/dur0.log)
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Stake: stake 5, area 1
Confidence: none, searched the README, the CHANGELOG, the bond_duration docstring and the issues list

### char-2 (rank 4) [claude]
Claim: annuity_instalment and annuity_periods treat pv=0 (with no fv) as pv=1, so a zero present value gives a nonzero answer.
Source: sut/bond_pricing/present_value.py:435
Ran: `python -I probe.py pv0` printed "instalment pv=0 0.5761904761904759" and "periods pv=0 0.010497308216578717" (.framer/logs/docs/pv0.log)
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 5, area 2
Confidence: none, searched the README, the docstrings of annuity_instalment, annuity_periods and annuity_rate, and the issues list

### char-3 (rank 4) [claude]
Claim: an unknown daycount name raises AssertionError "Unknown daycount <name>. isda_daycounters not available".
Source: sut/bond_pricing/simple_bonds.py:52
Ran: `python -I probe.py baddc` printed "AssertionError: Unknown daycount bogus. isda_daycounters not available", exit 1 (.framer/logs/docs/baddc.log)
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Stake: stake 5, area 1
Confidence: none, searched the README and the daycount docstrings, which name no valid values

### inv-1 (rank 3) [claude]
Claim: price to yield round trips: bond_yield on the price bond_price gives returns the input yield, in years mode and in date mode, for each freq.
Source: .framer/stakes.md:4, doc-11, doc-14
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Stake: stake 4, area 1
Confidence: high, the user states the round trip as a stake and the docstrings pair 93.37373582 with 0.09000592

### inv-2 (rank 3) [claude]
Claim: npv of the cash flows at the rate irr returns is 0, for the same cf, cf_freq, comp_freq and cf_t.
Source: .framer/stakes.md:4, doc-2
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 4, area 2
Confidence: high, the user states the NPV to IRR round trip and IRR is defined as the root of NPV

### inv-3 (rank 3) [claude]
Claim: annuity functions invert each other: annuity_pv with the instalment annuity_instalment returns gives back pv, and the same for annuity_periods and annuity_rate, including immediate_start and terminal_payment.
Source: .framer/stakes.md:4, doc-4, doc-5, doc-8
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 4, area 2
Confidence: high, the docstrings pair 3803.04 with 500 across all four functions and issue 8 uses this round trip as its test

### inv-4 (rank 3) [claude]
Claim: equiv_rate round trips: converting a rate from frequency a to b and back returns the input rate. par_yld_to_zero then zero_to_par returns the par yields.
Source: .framer/stakes.md:4, doc-3
Layer: unit
Area: sut/bond_pricing/present_value.py
Stake: stake 4, area 2
Confidence: high, the user states rate conversion and par to zero round trips as stakes

### doc-15 (rank 2) [claude]
Claim: `par_yld_to_zero` in sut/bond_pricing/zero_curve_bond_price.py: "Bootstrap a complete par bond yield curve to zero"
Source: docstring sut/bond_pricing/zero_curve_bond_price.py:11
Layer: unit
Area: sut/bond_pricing/zero_curve_bond_price.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-16 (rank 2) [claude]
Claim: `annuity_rate` in sut/bond_pricing/present_value.py: "Discount rate to get desired PV or FV of annuity Returns ------- float or array of floats The discount rate"
Source: docstring sut/bond_pricing/present_value.py:540
Layer: unit
Area: sut/bond_pricing/present_value.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-17 (rank 2) [claude]
Claim: `newton_wrapper` in sut/bond_pricing/utils.py: "Wrapper for `scipy.optimize.newton` to return root or `nan` Returns ------- float The root if found, numpy.nan otherwise. Examples -------- >>> newton_wrapper(lambda x: x**2 - x, 0.8).item() 1.0 >>> newton_wrapper(lambda x: x**2 + 1, 1, warn=False) nan"
Source: docstring sut/bond_pricing/utils.py:16
Layer: unit
Area: sut/bond_pricing/utils.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-18 (rank 2) [claude]
Claim: `make_zero_price_fun` in sut/bond_pricing/zero_curve_bond_price.py: "Create function that returns zero price for any maturity Returns ------- function : Function that takes float (maturity) as argument and returns float (zero price)"
Source: docstring sut/bond_pricing/zero_curve_bond_price.py:182
Layer: unit
Area: sut/bond_pricing/zero_curve_bond_price.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-19 (rank 2) [claude]
Claim: `_bond_coupon_periods_0` in sut/bond_pricing/simple_bonds.py: "Unvectorized form of bond_coupon_periods."
Source: docstring sut/bond_pricing/simple_bonds.py:27
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-20 (rank 2) [claude]
Claim: `bond_coupon_periods` in sut/bond_pricing/simple_bonds.py: "Compute no of coupon, coupon dates and fractions Returns ------- dict n : No of coupons left"
Source: docstring sut/bond_pricing/simple_bonds.py:84
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-21 (rank 2) [claude]
Claim: `zero_curve_bond_price_breakup` in sut/bond_pricing/zero_curve_bond_price.py: "Clean/dirty price & accrued interest of coupon bond using zero yields Returns ------- dict or DataFrame dirty: dirty price of the bond"
Source: docstring sut/bond_pricing/zero_curve_bond_price.py:272
Layer: unit
Area: sut/bond_pricing/zero_curve_bond_price.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-22 (rank 2) [claude]
Claim: `zero_curve_bond_price` in sut/bond_pricing/zero_curve_bond_price.py: "Compute clean price of coupon bond using zero yields Returns ------- float clean price of the bond"
Source: docstring sut/bond_pricing/zero_curve_bond_price.py:374
Layer: unit
Area: sut/bond_pricing/zero_curve_bond_price.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-23 (rank 2) [claude]
Claim: `annuity_fv` in sut/bond_pricing/present_value.py: "Future value of annuity Returns ------- float or array of floats The future value of the annuity"
Source: docstring sut/bond_pricing/present_value.py:347
Layer: unit
Area: sut/bond_pricing/present_value.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-24 (rank 2) [claude]
Claim: `zero_to_par` in sut/bond_pricing/zero_curve_bond_price.py: "Convert zero yield curve into par curve Returns ------- par : array of floats The par yields for various maturities in decimal Maturities are spaced 1/freq years apart"
Source: docstring sut/bond_pricing/zero_curve_bond_price.py:76
Layer: unit
Area: sut/bond_pricing/zero_curve_bond_price.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-25 (rank 2) [claude]
Claim: `nelson_siegel_zero_rate` in sut/bond_pricing/zero_curve_bond_price.py: "Computes zero rate from Nelson Siegel parameters Returns ------- float : the continuously compounded zero yield for maturity m"
Source: docstring sut/bond_pricing/zero_curve_bond_price.py:134
Layer: unit
Area: sut/bond_pricing/zero_curve_bond_price.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]

### doc-26 (rank 2) [claude]
Claim: `duration` in sut/bond_pricing/present_value.py: "Duration of arbitrary sequence of cash flows Returns ------- float or array of floats The duration of the cash flows"
Source: docstring sut/bond_pricing/present_value.py:187
Layer: unit
Area: sut/bond_pricing/present_value.py
Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]


### doc-27 (rank 2) [claude]
Claim: bond_price_breakup and bond_coupon_periods return coupon dates only when settle is given. With settle None (maturity in years) NextCoupon and PreviousCoupon are None. With settle 2012-04-15, mat 2022-01-01, freq 1 they are 2013-01-01 and 2012-01-01.
Source: docstring sut/bond_pricing/simple_bonds.py:108
Supersedes: doc-10
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Stake: area 1
Confidence: high, the user picked code for intent-doc-10 [user]: line 190 is a typo for line 108, and years mode has no calendar. The values come from .framer/logs/docs/keys.log

### char-4 (rank 4) [claude]
Claim: `warn` at sut/bond_pricing/no_scipy_workarounds.py:11, 12, 14 keeps its current outcomes. No test runs it, so bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_1 (`not -> ''`), bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_2 (`+= -> =`), bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_3 (`+= -> -=`), bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_4 (`'' -> not`) would change it unnoticed. [claude] unverified
Source: sut/bond_pricing/no_scipy_workarounds.py:11-14
Layer: unit
Area: sut/bond_pricing/no_scipy_workarounds.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-5 (rank 4) [claude]
Claim: `make_KRS` at sut/bond_pricing/key_rates.py:61, 80, 81 keeps its current outcomes. No test runs it, so bond_pricing.key_rates.x_make_KRS__mutmut_1 (`2 -> 3`), bond_pricing.key_rates.x_make_KRS__mutmut_8 (`- -> +`), bond_pricing.key_rates.x_make_KRS__mutmut_9 (`1 -> 2`), bond_pricing.key_rates.x_make_KRS__mutmut_10 (`+ -> -`) would change it unnoticed. [claude] unverified
Source: sut/bond_pricing/key_rates.py:61-81
Layer: unit
Area: sut/bond_pricing/key_rates.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-6 (rank 4) [claude]
Claim: `bond_price_breakup` at sut/bond_pricing/simple_bonds.py:153 keeps its current outcomes. Survivors bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_1 (`0 -> 1`), bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_2 (`1 -> 2`), bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_3 (`0 -> 1`), bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_4 (`2 -> 3`) change it there and no test fails. [claude] unverified
Source: sut/bond_pricing/simple_bonds.py:153
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-7 (rank 4) [claude]
Claim: `_make_simple_day_counter` at sut/bond_pricing/simple_bonds.py:517, 527 keeps its current outcomes. Survivors bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_1 (`- -> +`), bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_15 (`"Only 'simple' daycount (basically ACT/3... -> "XXOnly 'simple' daycount (basically ACT...`), bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_16 (`"Only 'simple' daycount (basically ACT/3... -> "only 'simple' daycount (basically act/3...`), bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_17 (`"Only 'simple' daycount (basically ACT/3... -> "ONLY 'SIMPLE' DAYCOUNT (BASICALLY ACT/3...`) change it there and no test fails. [claude] unverified
Source: sut/bond_pricing/simple_bonds.py:517-527
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-8 (rank 4) [claude]
Claim: `bond_price` at sut/bond_pricing/simple_bonds.py:270, 271 keeps its current outcomes. Survivors bond_pricing.simple_bonds.x_bond_price__mutmut_1 (`0 -> 1`), bond_pricing.simple_bonds.x_bond_price__mutmut_2 (`1 -> 2`), bond_pricing.simple_bonds.x_bond_price__mutmut_3 (`0 -> 1`), bond_pricing.simple_bonds.x_bond_price__mutmut_4 (`2 -> 3`) change it there and no test fails. [claude] unverified
Source: sut/bond_pricing/simple_bonds.py:270-271
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-9 (rank 4) [claude]
Claim: `my_irr_0` at sut/bond_pricing/no_scipy_workarounds.py:31, 32 keeps its current outcomes. No test runs it, so bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_4 (`and -> or`), bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_6 (`/ -> *`), bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_7 (`+ -> -`), bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_8 (`2 -> 3`) would change it unnoticed. [claude] unverified
Source: sut/bond_pricing/no_scipy_workarounds.py:31-32
Layer: unit
Area: sut/bond_pricing/no_scipy_workarounds.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-10 (rank 4) [claude]
Claim: `bracket_root` at sut/bond_pricing/no_scipy_workarounds.py:75, 76 keeps its current outcomes. No test runs it, so bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_37 (`- -> +`), bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_38 (`* -> /`), bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_40 (`+ -> -`), bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_36 (`guess - n*step -> None`) would change it unnoticed. [claude] unverified
Source: sut/bond_pricing/no_scipy_workarounds.py:75-76
Layer: unit
Area: sut/bond_pricing/no_scipy_workarounds.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-11 (rank 4) [claude]
Claim: `bond_duration` at sut/bond_pricing/simple_bonds.py:326, 327 keeps its current outcomes. Survivors bond_pricing.simple_bonds.x_bond_duration__mutmut_1 (`0 -> 1`), bond_pricing.simple_bonds.x_bond_duration__mutmut_2 (`1 -> 2`), bond_pricing.simple_bonds.x_bond_duration__mutmut_3 (`0 -> 1`), bond_pricing.simple_bonds.x_bond_duration__mutmut_5 (`100 -> 101`) change it there and no test fails. [claude] unverified
Source: sut/bond_pricing/simple_bonds.py:326-327
Layer: unit
Area: sut/bond_pricing/simple_bonds.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-12 (rank 4) [claude]
Claim: `my_irr_0` at sut/bond_pricing/no_scipy_workarounds.py:28, 38, 41 keeps its current outcomes. Survivors bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_12 (`0 -> 1`), bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_11 (`0 -> None`), bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_1 (`True -> False`), bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_18 (`and -> or`) change it there and no test fails. [claude] unverified
Source: sut/bond_pricing/no_scipy_workarounds.py:28-41
Layer: unit
Area: sut/bond_pricing/no_scipy_workarounds.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

