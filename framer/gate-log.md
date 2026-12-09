# Gate log

One entry per gate event, oldest first. The orchestrator appends, never edits.

## T+6 auto framer-cap-entry

Merge: `828d858`, Capability: harness entry point
read_depth: auto
Kind: capability

Checks:

- check-tests ok: 0 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 0, budget 120
- check-brief template: harness/.gitignore cmp identical to .framer/templates/harness/.gitignore
- check-brief template: harness/README.md cmp identical to .framer/templates/harness/README.md
- check-brief template: harness/run cmp identical to .framer/templates/harness/run
- check-brief template copy: 3 files cmp identical to their templates
- files inside the Files line
- merge from main clean
- harness/run green: see log, exit 0, log logs/framer-cap-entry-gate.log
- route: auto

Brief:

```text
# Brief: framer-cap-entry
Proves: harness/run runs every present layer and exits 0 only when all pass.
Oracle: none, capability
Break: harness/unit/run:2 added a layer that exits 1
Fails: unit
Message: harness: FAIL, 1 of 1 layers failed: unit.
Key lines:
- harness/run:69 --list prints the present layers and exits 0
- harness/run:273 records a layer that failed
- harness/run:289 prints the failure summary and exits 1
Guesses:
- none, the files are the template copied unchanged
```

## T+15 stop framer-cap-e2e-runner

Sent to the user's live read:

- stop: characterization test in a high-risk area: harness/e2e/test_pattern.py:16 test_every_drawn_bond_prices_to_a_finite_number (Driver cites stake 3)
- stop: characterization test in a high-risk area: harness/e2e/test_pattern.py:39 test_generators_reach_the_stake_3_edges (Driver cites stake 3)

## T+16 live framer-cap-e2e-runner

Merge: `5262736`, Capability: e2e property runner and bond input generators
read_depth: full
Kind: capability

Checks:

- check-tests char: harness/e2e/test_pattern.py:16 test_every_drawn_bond_prices_to_a_finite_number: Driver stake 3
- check-tests char: harness/e2e/test_pattern.py:39 test_generators_reach_the_stake_3_edges: Driver stake 3
- check-tests ok: 3 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 153, budget 220
- check-brief template: harness/e2e/.gitignore has no template
- check-brief template: harness/e2e/conftest.py has no template
- check-brief template: harness/e2e/requirements.txt has no template
- check-brief template: harness/e2e/run has no template
- check-brief template: harness/e2e/test_pattern.py has no template
- check-brief template: harness/support/generators/.gitignore has no template
- check-brief template: harness/support/generators/__init__.py has no template
- harness/run green: harness: PASS, 1 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-cap-e2e-runner-gate.4.log
- stop: characterization test in a high-risk area: harness/e2e/test_pattern.py:16 test_every_drawn_bond_prices_to_a_finite_number (Driver cites stake 3)
- stop: characterization test in a high-risk area: harness/e2e/test_pattern.py:39 test_generators_reach_the_stake_3_edges (Driver cites stake 3)
- note: harness/e2e/test_pattern.py:28 test_zero_yield_price_is_face_plus_coupons rests on definition present value at a zero rate, computed in the test by its own arithmetic, never by the SUT (Reference: Fabozzi, Bond Markets, Analysis and Strategies, ch. 2, price as the sum of discounted cash flows)
- route: live

Brief:

```text
# Brief: framer-cap-e2e-runner
Proves: harness/run e2e installs pinned Hypothesis, runs property tests, and exits 0 with no tests. The generators reach yield 0, freq 12 and a coupon-date settle.
Oracle: none, capability
Break: sut/bond_pricing/simple_bonds.py:254 halved the coupon term
Fails: test_zero_yield_price_is_face_plus_coupons
Message: np.float64(110.00000000000001), 120.0
Pattern: harness/e2e/test_pattern.py
Key lines:
- harness/e2e/run:19 treats pytest exit 5, no tests, as a pass
- harness/support/generators/__init__.py:18-19 rate() draws its min, 0 and max often
- harness/support/generators/__init__.py:45 dated_bond moves settle off a coupon date or not
- harness/e2e/test_pattern.py:23 every one of 200 drawn bonds prices finite
- harness/e2e/test_pattern.py:36 zero yield price is face plus coupons
- harness/e2e/test_pattern.py:45-46 find() reaches yield 0 and freq 12
Guesses:
- coupon rates drawn from 0 to 20%, maturities to 30 years [claude]
- date mode settles off-coupon by 1 day to under one period [claude]
- pytest 9.2.0 pinned beside hypothesis 6.170.17, since the venv had no pytest [claude]
```

## T+20 auto framer-cap-component-runner

Merge: `ed3edc9`, Capability: component runner and day count mode fixture
read_depth: auto
Kind: capability

Checks:

- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 95, budget 160
- check-brief template: harness/component/.gitignore has no template
- check-brief template: harness/component/conftest.py has no template
- check-brief template: harness/component/run has no template
- check-brief template: harness/component/test_pattern.py has no template
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 2 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-cap-component-runner-gate.4.log
- route: auto

Brief:

```text
# Brief: framer-cap-component-runner
Proves: the component layer runs, and simple_daycount puts simple_bonds in ACT/365 mode, then ISDA mode comes back.
Oracle: none, capability
Break: harness/component/conftest.py:24 replaced the setattr swap with pass
Fails: test_fallback_mode_has_only_simple_and_accrues_act365
Message: AssertionError: assert {'actual/360'
Pattern: harness/component/test_pattern.py
Key lines:
- harness/component/conftest.py:24 swaps the three names with monkeypatch
- harness/component/test_pattern.py:29-30 asserts keys {'simple'}, no_isda True
- harness/component/test_pattern.py:44-45 asserts 'thirty/360', no_isda False after the fixture
Guesses:
- the Verify key 'thirty360' is spelled 'thirty/360' in the module, per the bead note [claude]
- the restore check relies on pytest running the pattern file's tests in file order [claude]
```

## T+23 auto framer-cap-unit-runner

Merge: `56c33cb`, Capability: unit layer runner and pattern test
read_depth: auto
Kind: capability

Checks:

- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 74, budget 120
- check-brief template: harness/unit/.gitignore has no template
- check-brief template: harness/unit/conftest.py has no template
- check-brief template: harness/unit/run has no template
- check-brief template: harness/unit/test_pattern.py has no template
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-cap-unit-runner-gate.4.log
- route: auto

Brief:

```text
# Brief: framer-cap-unit-runner
Proves: harness/run unit runs pytest over harness/unit/ against this tree's sut/, passes with no tests, and its pattern test catches an fvaf break. fvaf is a unit main's tests don't reach.
Oracle: none, capability
Break: sut/bond_pricing/present_value.py:74 changed (1+r)**n - 1 to (1+r)**(n-1) - 1
Fails: test_fvaf_ten_periods_at_ten_percent
Message: assert 13.57947691 == 15.9374246
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/run:15-16 devbox resets PYTHONPATH, so the runner passes it on, with this tree's sut/ first
- harness/unit/run:20 pytest exit 5 (no tests) counts as a pass
- harness/unit/test_pattern.py:25-26 asserts the doc-1 fvaf value and the closed form computed in the test
- harness/unit/test_pattern.py:37 asserts doc-1's fvaf(r=0, n=10) is 10.0
Guesses:
- pytest 9.2.0 comes from uv run --with, as recon's doctest run did, since the SUT's venv has no pytest [claude]
- harness/unit/requirements.txt is not on Files, so the mutation run gets no pytest pin from this bead [claude]
```

## T+24 stop framer-e2e-price-yield

Sent to the user's live read:

- stop: strict expected failure, pins a real bug: harness/e2e/test_price_yield.py:56 test_tiny_positive_yield_round_trips
- stop: oracle unclear: harness/e2e/test_price_yield.py:19 test_date_mode_uses_the_isda_daycounters (the assertions hold no value to compare with inv-1)
- stop: oracle unclear: harness/e2e/test_price_yield.py:30 test_yield_of_the_price_is_the_input_yield (the assertions hold no value to compare with inv-1. the assertions hold no value to compare with doc-14)

## T+28 stop framer-component-noscipy-solver

Sent to the user's live read:

- stop: oracle unclear: harness/component/test_noscipy_solver.py:22 test_my_irr_finds_the_doc17_root (the assertions hold no value to compare with doc-17. the assertions hold no value to compare with docstring sut/bond_pricing/utils.py:16)
- stop: oracle unclear: harness/component/test_noscipy_solver.py:58 test_bracket_root_returns_a_sign_change (definition root bracket (intermediate value theorem), but no assertion compares the SUT's value with one computed in the test. the assertions hold no value to compare with inv-2)

## T+31 live framer-component-noscipy-solver

Merge: `9882201`, Component: no-scipy root finder my_irr, bracket_root and bisection
read_depth: brief-lines

Checks:

- check-tests ok: 5 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 83, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-component-noscipy-solver-gate.log
- stop: oracle unclear: harness/component/test_noscipy_solver.py:22 test_my_irr_finds_the_doc17_root (the assertions hold no value to compare with doc-17. the assertions hold no value to compare with docstring sut/bond_pricing/utils.py:16)
- stop: oracle unclear: harness/component/test_noscipy_solver.py:58 test_bracket_root_returns_a_sign_change (definition root bracket (intermediate value theorem), but no assertion compares the SUT's value with one computed in the test. the assertions hold no value to compare with inv-2)
- note: harness/component/test_noscipy_solver.py:44 test_my_irr_of_a_par_bond_zeroes_npv rests on definition IRR as root of NPV and par bond yield equals coupon, computed in the test by npv, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, ch. 5, IRR)
- note: harness/component/test_noscipy_solver.py:72 test_bisection_stops_within_tolerance rests on definition bisection method, computed in the test by its own arithmetic, never by the SUT (Reference: Burden and Faires, Numerical Analysis, section 2.1)
- route: live

Brief:

```text
# Brief: framer-component-noscipy-solver
Proves: the no-scipy fallback finds doc-17's root 1.0, returns nan with no root, zeroes a par bond's npv at its coupon rate, and bisection stops within tol.
Oracle: doc-17: the fallback returns the root if found, nan otherwise. inv-2: npv at the irr is 0
Break: sut/bond_pricing/no_scipy_workarounds.py:94 flipped the sign test so bisection keeps the wrong half
Fails: test_bisection_stops_within_tolerance
Message: E       AssertionError
Pattern: harness/component/test_pattern.py
Key lines:
- harness/component/test_noscipy_solver.py:11-13 npv helper, the textbook formula, no SUT call
- harness/component/test_noscipy_solver.py:30 doc-17 example root 1.0
- harness/component/test_noscipy_solver.py:41 doc-17 example nan
- harness/component/test_noscipy_solver.py:54-55 npv at the root matches npv at the par yield, and the root is the coupon rate
- harness/component/test_noscipy_solver.py:69 the bracket holds the par yield
- harness/component/test_noscipy_solver.py:83 bisection within 1e-9 of 3/10
Guesses:
- the fallback functions have no docstrings, so doc-17 on newton_wrapper is their contract [claude]
- the bead's stake 6 is file line 6 of stakes.md, which is counted stake 4 [claude]
```

## T+32 stop framer-unit-bond-edges

Sent to the user's live read:

- stop: strict expected failure, pins a real bug: harness/unit/test_bond_edges.py:76 test_zero_yield_duration_is_cash_weighted_mean_time
- stop: oracle unclear: harness/unit/test_bond_edges.py:17 test_coupon_date_settle_has_zero_accrued (the assertions hold no value to compare with doc-13. the assertions hold no value to compare with docstring sut/bond_pricing/simple_bonds.py:156)
- stop: oracle unclear: harness/unit/test_bond_edges.py:43 test_bond_yield_is_nan_when_solver_fails (the assertions hold no value to compare with doc-14. the assertions hold no value to compare with docstring sut/bond_pricing/simple_bonds.py:427)

## T+35 live framer-unit-bond-edges

Merge: `5f65cde`, Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates
read_depth: brief-lines

Checks:

- check-tests xfail: harness/unit/test_bond_edges.py:76 test_zero_yield_duration_is_cash_weighted_mean_time: strict expected failure, pins a real bug
- check-tests ok: 5 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 88, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-unit-bond-edges-gate.log
- stop: strict expected failure, pins a real bug: harness/unit/test_bond_edges.py:76 test_zero_yield_duration_is_cash_weighted_mean_time
- stop: oracle unclear: harness/unit/test_bond_edges.py:17 test_coupon_date_settle_has_zero_accrued (the assertions hold no value to compare with doc-13. the assertions hold no value to compare with docstring sut/bond_pricing/simple_bonds.py:156)
- stop: oracle unclear: harness/unit/test_bond_edges.py:43 test_bond_yield_is_nan_when_solver_fails (the assertions hold no value to compare with doc-14. the assertions hold no value to compare with docstring sut/bond_pricing/simple_bonds.py:427)
- note: harness/unit/test_bond_edges.py:76 test_zero_yield_duration_is_cash_weighted_mean_time rests on definition Macaulay duration at zero yield, computed in the test by its own arithmetic, never by the SUT (Reference: Macaulay 1938, duration as the PV-weighted mean time, PV weights equal cash at y=0)
- note: not measured: harness/unit/test_bond_edges.py::test_coupon_date_settle_has_zero_accrued adds no line or branch over main, and the kill check ran 55 of the 106 live mutants on its lines, so it can't be judged
- note: not measured: harness/unit/test_bond_edges.py::test_coupon_dates_only_with_settle adds no line or branch over main, and the kill check ran 55 of the 106 live mutants on its lines, so it can't be judged
- route: live

Brief:

```text
# Brief: framer-unit-bond-edges
Proves: a coupon-date settle gives accrued 0, bond_yield gives 0.09000592 or nan, coupon dates need a settle, and zero-yield duration is the cash-weighted mean time.
Oracle: doc-13, doc-14, doc-27, char-1
Break: sut/bond_pricing/simple_bonds.py:68 set the ex-interest comparison to != 1
Fails: test_coupon_date_settle_has_zero_accrued
Message: assert -8.0 == 0.0
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_bond_edges.py:27-28 accrued 0, clean equals the 10 coupon hand formula
- harness/unit/test_bond_edges.py:40 documented yield 0.09000592
- harness/unit/test_bond_edges.py:53-54 price 0 gives nan
- harness/unit/test_bond_edges.py:69-70 coupon dates None without settle, dated with it
- harness/unit/test_bond_edges.py:87-88 strict xfail, duration is sum(t*cf)/sum(cf) at yield 0
Guesses:
- a price of 0 has no yield, so the root finder must fail [claude]
- duration is in years, as the docstring examples show [claude]
- the bead says stake 5, but the edge-case stake is line 3 of stakes.md, so tests cite stake 3 [claude]
```

## T+35 auto framer-unit-chk-zero-curve-bond-price-par-yld-to-zero

Merge: `741040c`, Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe
read_depth: auto

Checks:

- check-tests ok: 1 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 32, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.log
- note: harness/unit/checked_zero-curve-bond-price-par-yld-to-zero/test_par_yld_to_zero_defaults.py:17 test_defaults_give_annual_zeros_as_a_dict rests on definition par bond bootstrap, computed in the test by bootstrap_annual, never by the SUT (Reference: Hull, Options Futures and Other Derivatives, 10th ed, section 4.5 bootstrap method)
- route: auto

Brief:

```text
# Brief: framer-unit-chk-zero-curve-bond-price-par-yld-to-zero
Proves: a default call of par_yld_to_zero returns a dict of annual zeros that reprice each par bond to par.
Oracle: doc-15, inv-4: zeros bootstrapped from par yields reprice the par bonds, computed in the test
Break: sut/bond_pricing/zero_curve_bond_price.py:10 changed default freq=1 to freq=2
Fails: test_defaults_give_annual_zeros_as_a_dict
Message: comparison failed. Mismatched elements: 3 / 3:
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_zero-curve-bond-price-par-yld-to-zero/test_par_yld_to_zero_defaults.py:13 independent par bond bootstrap, Z_n = (1 - c sum Z) / (1 + c)
- harness/unit/checked_zero-curve-bond-price-par-yld-to-zero/test_par_yld_to_zero_defaults.py:27-28 asserts a dict with the three documented keys
- harness/unit/checked_zero-curve-bond-price-par-yld-to-zero/test_par_yld_to_zero_defaults.py:30-32 asserts zero prices and annual zero yields match the bootstrap
Guesses:
- freq=1 means annual coupons and annual compounding, as the docstring says [claude]
```

## T+35 auto framer-unit-chk-zero-curve-bond-price-zero-to-par

Merge: `336cf78`, Checked decisions: zero_curve_bond_price.py zero_to_par, survivors
read_depth: auto

Checks:

- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 42, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.log
- note: harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py:16 test_default_freq_is_annual rests on definition par yield from zero prices, computed in the test by par_yields, never by the SUT (Reference: Hull, Options Futures and Other Derivatives, 4.7 Determining par yields, c = m(1 - d)/A)
- note: harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py:30 test_zero_yields_semiannual rests on definition par yield from zero prices, computed in the test by par_yields, never by the SUT (Reference: Hull, Options Futures and Other Derivatives, 4.7 Determining par yields, c = m(1 - d)/A)
- route: auto

Brief:

```text
# Brief: framer-unit-chk-zero-curve-bond-price-zero-to-par
Proves: zero_to_par with no freq gives annual par yields, so freq=1 is the default, and freq 2 yields convert right.
Oracle: doc-24: zero_to_par converts zero curve to par yields, maturities 1/freq apart
Break: sut/bond_pricing/zero_curve_bond_price.py:75 default freq=1 changed to freq=2 (the survivor)
Fails: test_default_freq_is_annual
Message: assert [0.1052631578...1111111111112] == approx([0.052...56 ± 5.6e-10])
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py:13 par yield definition freq*(1-P_n)/sum(P_1..P_n), computed in the test
- harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py:26-27 default freq call asserted against annual par yields
- harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py:40-42 zero yields at freq 2 turned to prices and asserted
Guesses:
- par yield follows Hull's c = m(1-d)/A with zero prices as discount factors [claude]
```

## T+36 auto framer-unit-rate-values

Merge: `47e78ce`, Unit: pvaf, fvaf, npv and equiv_rate values against closed forms
read_depth: auto

Checks:

- check-tests ok: 6 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 121, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.log
- note: harness/unit/test_rate_values.py:44 test_pvaf_at_zero_rate_is_n_without_warning rests on definition annuity factor sum of n unit discount factors, computed in the test by its own arithmetic, never by the SUT (Reference: the annuity factor sum_{k=1..n} (1+r)^-k, which is n at r=0)
- note: not measured: harness/unit/test_rate_values.py::test_pvaf_ten_periods_at_ten_percent adds no line or branch over main, and the kill check ran 80 of the 93 live mutants on its lines, so it can't be judged
- note: not measured: harness/unit/test_rate_values.py::test_equiv_rate_both_directions adds no line or branch over main, and the kill check ran 80 of the 94 live mutants on its lines, so it can't be judged
- route: auto

Brief:

```text
# Brief: framer-unit-rate-values
Proves: pvaf, fvaf, npv and equiv_rate give their documented values and closed forms, and pvaf and fvaf at r=0 give n with no RuntimeWarning.
Oracle: doc-1, doc-2, doc-3
Break: sut/bond_pricing/present_value.py:43 and sut/bond_pricing/present_value.py:73 set np.seterr(invalid=None), as mutants pvaf_5 and fvaf_5 do
Fails: test_pvaf_at_zero_rate_is_n_without_warning
Message: AssertionError: assert ['invalid val...ed in divide'] == []
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_rate_values.py:37 pvaf(0.1, 10) is 6.14456711
- harness/unit/test_rate_values.py:56-57 pvaf at r=0 is n with no warning
- harness/unit/test_rate_values.py:71-72 fvaf at r=0 is 10 with no warning
- harness/unit/test_rate_values.py:90 npv hits each doc value
- harness/unit/test_rate_values.py:117-118 equiv_rate both ways against doc values
Guesses:
- a warning at r=0 is a defect, since the docstring example prints only the array [claude]
- pvaf at r=0 is n, the limit of the annuity factor, which no doc states [claude]
```

## T+36 auto framer-unit-surv-key-rates-make-krs-1

Merge: `7414356`, Untested (characterization): key_rates.py make_KRS, 4 mutants
read_depth: auto

Checks:

- check-tests char: harness/unit/test_survivor_key_rates_make_krs_1.py:22 test_make_krs_default_table: Driver survivor bond_pricing.key_rates.x_make_KRS__mutmut_1, survivor bond_pricing.key_rates.x_make_KRS__mutmut_8, survivor bond_pricing.key_rates.x_make_KRS__mutmut_9, survivor bond_pricing.key_rates.x_make_KRS__mutmut_10
- check-tests ok: 1 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 38, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.log
- route: auto

Brief:

```text
# Brief: framer-unit-surv-key-rates-make-krs-1
Proves: make_KRS() indexes maturities 0.5 to 30 by 0.5 and holds one tent column per key rate, plus all and none.
Oracle: char-5: make_KRS keeps its current outcomes, checked against a hand-built linear tent
Break: sut/bond_pricing/key_rates.py:80 krs_points[-1] to krs_points[+1]
Fails: test_make_krs_default_table
Message: ValueError: Length of values (60) does not match length of index (10)
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_key_rates_make_krs_1.py:16-18 tent weight between neighbor key rates, written in the test
- harness/unit/test_survivor_key_rates_make_krs_1.py:33-34 index is 0.5..30 by 0.5 and columns are 2, 5, 10, 30, all, none
- harness/unit/test_survivor_key_rates_make_krs_1.py:35-38 each column equals the tent, all is ones, none is zeros
Guesses:
- characterization only, the docstring gives no values [claude]
- linear interpolation flat past the end points matches what a key rate shift means [claude]
```

## T+37 auto framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1

Merge: `1f46371`, Untested (characterization): no_scipy_workarounds.py warn, 4 mutants
read_depth: auto

Checks:

- check-tests char: harness/unit/test_survivor_no_scipy_workarounds_no_scipy_warn_1.py:16 test_warn_once_per_name_across_names: Driver survivor bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_1, survivor bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_2, survivor bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_3, survivor bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_4
- check-tests ok: 1 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 26, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.log
- route: auto

Brief:

```text
# Brief: framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1
Proves: no_scipy.warn warns once per name, so six calls over three names give 3 warnings.
Oracle: char-4: warn keeps its current outcomes
Break: sut/bond_pricing/no_scipy_workarounds.py:11 changed "not in" to "in"
Fails: test_warn_once_per_name_across_names
Message: assert 0 == 3
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_no_scipy_workarounds_no_scipy_warn_1.py:9-14 resets the warned list and records every warning
- harness/unit/test_survivor_no_scipy_workarounds_no_scipy_warn_1.py:24-26 calls warn six times and asserts 3 warnings and the warned list
Guesses:
- characterization only, no doc says warn should warn once per name [claude]
- an unknown name such as brentq warns with no extra text today, so mutant 4 dies by KeyError [claude]
```

## T+41 stop framer-e2e-cashflow-roundtrips

Sent to the user's live read:

- stop: strict expected failure, pins a real bug: harness/e2e/test_cashflow_roundtrips.py:64 test_annuity_periods_at_zero_rate_counts_the_terminal_payment
- stop: spec test its oracle doesn't back: harness/e2e/test_cashflow_roundtrips.py:28 test_npv_at_irr_is_zero (asserts 1e-06, which inv-2 doesn't name)
- stop: oracle unclear: harness/e2e/test_cashflow_roundtrips.py:44 test_annuity_functions_invert_each_other (inv-3 names no value, so its words can't be held to 0.0001, 1e-05)
- stop: oracle unclear: harness/e2e/test_cashflow_roundtrips.py:77 test_equiv_rate_there_and_back_returns_the_rate (inv-4 names no value, so its words can't be held to 1e-09)

## T+41 auto framer-component-isda-daycount

Merge: `0991064`, Component: ISDA 30/360 against ACT/365 day counts
read_depth: auto

Checks:

- check-tests ok: 3 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 58, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.2.log
- note: not measured: harness/component/test_isda_daycount.py::test_isda_default_accrues_30_360_and_keeps_doc11_values adds no line or branch over main, and the kill check ran 70 of the 115 live mutants on its lines, so it can't be judged
- note: not measured: harness/component/test_isda_daycount.py::test_simple_daycount_accrues_act_365_fixed adds no line or branch over main, and the kill check ran 72 of the 112 live mutants on its lines, so it can't be judged
- route: auto

Brief:

```text
# Brief: framer-component-isda-daycount
Proves: the default day count is ISDA 30/360 with doc-11's values, and the ACT/365 fallback accrues 8 times 105 days over 365 and warns.
Oracle: doc-11: accrued 2.311111, clean 94.33211716, duration 6.67870867. doc-12: the isda_daycounters warning
Break: sut/bond_pricing/simple_bonds.py:520 divide by 360.0 in SimpleDayCount.year_fraction
Fails: test_simple_daycount_accrues_act_365_fixed
Message: assert 2.3333333333333335 == 2.3013698630136985
Pattern: harness/component/test_pattern.py
Key lines:
- harness/component/test_isda_daycount.py:25-27 asserts doc-11 accrued, clean price and duration
- harness/component/test_isda_daycount.py:41-42 ACT/365 accrued computed in the test, and not the 30/360 value
- harness/component/test_isda_daycount.py:56-58 asserts the warning text, keys and no_isda
Guesses:
- the duration example at simple_bonds.py:329 omits freq, so it runs at the default freq 2. doc-11 says freq 1, where the SUT gives 6.86879196 [claude]
- doc-12's stderr message is a UserWarning, checked with pytest.warns [claude]
```

## T+42 auto framer-unit-chk-simple-bonds-bond-coupon-periods

Merge: `e5bb8c4`, Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes
read_depth: auto

Checks:

- check-tests ok: 4 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 70, budget 160
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.3.log
- note: harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py:56 test_actual_365_daycount_counts_actual_days_over_365 rests on definition Actual/365 Fixed day count, computed in the test by pandas.Timestamp, never by the SUT (Reference: ISDA 2006 Definitions, section 4.16(d), Actual/365 (Fixed))
- route: auto

Brief:

```text
# Brief: framer-unit-chk-simple-bonds-bond-coupon-periods
Proves: bond_coupon_periods returns a DataFrame on request, keeps its 1 year semiannual defaults, and a named actual/365 daycount gives 72/365 x 2 and 110/365 x 2.
Oracle: doc-20, doc-19
Break: sut/bond_pricing/simple_bonds.py:147 changed if return_dataframe to if False
Fails: test_dataframe_form_holds_the_documented_dated_example
Message: AssertionError: assert False
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py:21-23 DataFrame row holds n 20, fractions 0.6 and 0.4, coupon dates
- harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py:37 defaults give n == 1 x 2
- harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py:51-53 unvectorized defaults and the 10.125 year case
- harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py:69-70 actual/365 fractions, day counts worked by hand
Guesses:
- User's "daycount simple" case maps to the key actual/365, since isda_daycounters has no 'simple' key and the module doc calls simple counting ACT/365 [claude]
```

## T+42 auto framer-unit-surv-no-scipy-workarounds-my-irr-0-4

Merge: `a7262dd`, Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants
read_depth: auto

Checks:

- check-tests char: harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py:14 test_midpoint_guess_inside_both_bounds_finds_root: Driver survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_6, survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_7, survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_8
- check-tests char: harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py:28 test_one_bound_alone_finds_root: Driver survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_4
- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 36, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.3.log
- route: auto

Brief:

```text
# Brief: framer-unit-surv-no-scipy-workarounds-my-irr-0-4
Proves: my_irr_0 starts at the midpoint of both bounds, or at the one bound given, and finds the root 0.8 of r - 0.8.
Oracle: char-9: my_irr_0 at no_scipy_workarounds.py:31-32 keeps its current outcomes
Break: sut/bond_pricing/no_scipy_workarounds.py:32 changed (lower + upper) / 2 to (lower + upper) * 2
Fails: test_midpoint_guess_inside_both_bounds_finds_root
Message: assert None is not None
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py:22-24 both bounds 0.6 and 1.0, asserts a result and 0.8 within 1e-5
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py:27 runs lower alone and upper alone
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py:36 asserts 0.8 within 1e-5
Guesses:
- the root of r - 0.8 is 0.8 by algebra, so the expected value needs no SUT run [claude]
- each mutant was applied by hand and failed the unit layer, mutmut_4 by a TypeError on None [claude]
```

## T+43 live framer-e2e-cashflow-roundtrips

Merge: `cff0970`, E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips
read_depth: brief-lines

Checks:

- check-tests xfail: harness/e2e/test_cashflow_roundtrips.py:64 test_annuity_periods_at_zero_rate_counts_the_terminal_payment: strict expected failure, pins a real bug
- check-tests ok: 5 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 100, budget 180
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-e2e-cashflow-roundtrips-gate.log
- stop: strict expected failure, pins a real bug: harness/e2e/test_cashflow_roundtrips.py:64 test_annuity_periods_at_zero_rate_counts_the_terminal_payment
- stop: spec test its oracle doesn't back: harness/e2e/test_cashflow_roundtrips.py:28 test_npv_at_irr_is_zero (asserts 1e-06, which inv-2 doesn't name)
- stop: oracle unclear: harness/e2e/test_cashflow_roundtrips.py:44 test_annuity_functions_invert_each_other (inv-3 names no value, so its words can't be held to 0.0001, 1e-05)
- stop: oracle unclear: harness/e2e/test_cashflow_roundtrips.py:77 test_equiv_rate_there_and_back_returns_the_rate (inv-4 names no value, so its words can't be held to 1e-09)
- note: not measured: harness/e2e/test_cashflow_roundtrips.py::test_equiv_rate_there_and_back_returns_the_rate adds no line or branch over main, and the kill check ran 30 of the 95 live mutants on its lines, so it can't be judged
- route: live

Brief:

```text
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
```

## T+44 stop framer-e2e-price-yield

Sent to the user's live read:

- stop: strict expected failure, pins a real bug: harness/e2e/test_price_yield.py:46 test_tiny_positive_yield_round_trips
- stop: oracle unclear: harness/e2e/test_price_yield.py:20 test_yield_of_the_price_is_the_input_yield (the assertions hold no value to compare with inv-1. the assertions hold no value to compare with doc-14)

## T+45 live framer-e2e-price-yield

Merge: `a443350`, E2E: price to yield round trip, years and date mode
read_depth: brief-lines

Checks:

- check-tests xfail: harness/e2e/test_price_yield.py:46 test_tiny_positive_yield_round_trips: strict expected failure, pins a real bug
- check-tests ok: 3 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 55, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-e2e-price-yield-gate.2.log
- stop: strict expected failure, pins a real bug: harness/e2e/test_price_yield.py:46 test_tiny_positive_yield_round_trips
- stop: oracle unclear: harness/e2e/test_price_yield.py:20 test_yield_of_the_price_is_the_input_yield (the assertions hold no value to compare with inv-1. the assertions hold no value to compare with doc-14)
- note: not measured: harness/e2e/test_price_yield.py::test_yield_of_the_price_is_the_input_yield adds no line or branch over main, and the kill check ran 20 of the 121 live mutants on its lines, so it can't be judged
- note: not measured: harness/e2e/test_price_yield.py::test_docstring_pair_round_trips adds no line or branch over main, and the kill check ran 20 of the 120 live mutants on its lines, so it can't be judged
- route: live

Brief:

```text
# Brief: framer-e2e-price-yield
Proves: bond_yield of the price bond_price gives returns the input yield, for each freq, in years mode and ISDA date mode, yield 0 and on-coupon settles included.
Oracle: inv-1, doc-14: the price to yield round trip holds, and bond_yield(mat=10.25, cpn=0.08, price=93.37, freq=2) is 0.09000592
Break: sut/bond_pricing/simple_bonds.py:258 clean = dirty + accrued, the accrued-interest sign flipped
Fails: test_docstring_pair_round_trips
Message: assert 0.096526
Pattern: harness/e2e/test_pattern.py
Key lines:
- harness/e2e/test_price_yield.py:14 yields in (0, 1e-6) are left to the xfail test
- harness/e2e/test_price_yield.py:32 the round trip, within 1e-6 in yield
- harness/e2e/test_price_yield.py:42 the doc-14 pair
- harness/e2e/test_price_yield.py:45 strict xfail for the pvaf bug
- harness/e2e/test_price_yield.py:55 yield 1e-12 must round trip
Guesses:
- a yield tolerance of 1e-6 (0.01 bp) is close enough for a round trip [claude]
- bond_yield gets guess=0.0. Guess 0.1 returns nan on a long zero-coupon bond at -0.5%, which doc-14 allows [claude]
- the sign break leaves the round trip green, since bond_yield inverts the same bond_price. The bead's Proof expected hypothesis to catch it. Only the doc-14 pair does [claude]
```

## T+46 auto framer-unit-surv-simple-bonds-bond-price-breakup-1

Merge: `eceaf2f`, Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants
read_depth: auto

Checks:

- check-tests char: harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py:13 test_defaults_give_one_year_zero_coupon_semiannual: Driver survivor bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_1, survivor bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_2, survivor bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_4
- check-tests char: harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py:27 test_default_yield_is_zero: Driver survivor bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_3
- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 38, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.5.log
- note: survivor bead merges on its checks (.134): its new tests kill bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_1, bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_2, bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_3, bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_4, clear the value bar and add something over main
- route: auto

Brief:

```text
# Brief: framer-unit-surv-simple-bonds-bond-price-breakup-1
Proves: left out, bond_price_breakup takes cpn=0, mat=1, yld=0 and freq=2, so all 4 default mutants at line 153 fail.
Oracle: char-6: bond_price_breakup at sut/bond_pricing/simple_bonds.py:153 keeps its current outcomes
Break: sut/bond_pricing/simple_bonds.py:153 set default freq=2 to freq=3
Fails: test_defaults_give_one_year_zero_coupon_semiannual
Message: assert 90.63139874458727 == 90.70294784580499
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py:7-10 textbook price, cash flows discounted at yld/freq
- harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py:22-24 yld=0.1 alone prices a 1 year zero at 100/1.05^2, no accrued
- harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py:36-38 cpn=0.1 alone prices undiscounted at 110
Guesses:
- the defaults are intended, as the signature shows them [claude]
- cpn, mat and freq mutants checked by hand too, logs framer-unit-surv-simple-bonds-bond-price-breakup-1-mut.log to .3.log
```

## T+46 auto framer-unit-chk-present-value-equiv-rate

Merge: `1ce20d5`, Checked decisions: present_value.py equiv_rate, 1 probe
read_depth: auto

Checks:

- check-tests ok: 3 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 56, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.5.log
- route: auto

Brief:

```text
# Brief: framer-unit-chk-present-value-equiv-rate
Proves: equiv_rate returns doc-3's converted rates, and its frequencies default to annual.
Oracle: doc-3: equiv_rate(0.1, 1, [1, 2, 12, 365, inf]) is [0.1, 0.0976177, 0.09568969, 0.09532262, 0.09531018], reverse gives [0.1, 0.1025, ...]
Break: sut/bond_pricing/present_value.py:141 set default to_freq=1 to to_freq=2
Fails: test_equiv_rate_defaults_are_annual
Message: assert 0.1 == 0.1025
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_checked_present_value_equiv_rate.py:25 asserts a value comes back, which catches the fn none probe
- harness/unit/test_checked_present_value_equiv_rate.py:27-29 asserts doc-3's annual-to-other values and the same annual growth
- harness/unit/test_checked_present_value_equiv_rate.py:43 asserts doc-3's reverse values
- harness/unit/test_checked_present_value_equiv_rate.py:54-56 asserts the defaults read and return annual rates
Guesses:
- the signature's default of 1 means annual, as doc-3 and README say from_freq=1 is annual [claude]
```

## T+46 auto framer-unit-chk-present-value-pvaf

Merge: `4bfef4a`, Checked decisions: present_value.py pvaf, 1 probe
read_depth: auto

Checks:

- check-tests ok: 1 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 24, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.5.log
- note: harness/unit/test_checked_present_value_pvaf.py:12 test_pvaf_ten_periods_at_ten_percent rests on definition present value annuity factor, computed in the test by annuity_factor, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity factor 1/r - 1/(r(1+r)^t))
- route: auto

Brief:

```text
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
```

## T+46 auto framer-unit-chk-zero-curve-bond-price-make-zero-price-fu

Merge: `2c0e2b0`, Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes
read_depth: auto

Checks:

- check-tests ok: 3 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 72, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.5.log
- note: harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:44 test_flat_curve_prices_at_annual_compounding rests on definition discount factor at a flat yield compounded freq times a year, computed in the test by its own arithmetic, never by the SUT (Reference: Hull, Options Futures and Other Derivatives, ch 4, discrete compounding)
- note: harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:59 test_nelson_siegel_prices_discount_at_the_ns_rate rests on definition Nelson Siegel zero rate continuously compounded, computed in the test by ns_rate, never by the SUT (Reference: Nelson and Siegel 1987, Journal of Business 60(4) 473-489)
- route: auto

Brief:

```text
# Brief: framer-unit-chk-zero-curve-bond-price-make-zero-price-fu
Proves: make_zero_price_fun returns a function whose zero prices match the docstring example, a flat 5 pct yield and Nelson Siegel rates.
Oracle: doc-18: returns a function that takes a maturity and returns its zero price
Break: sut/bond_pricing/zero_curve_bond_price.py:235 changed min(t) != 0 to min(t) != 1
Fails: test_par_at_knots_gives_the_docstring_zero_prices
Message: AssertionError: assert ['A knot poin...recommended.'] == []
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:24-25 build() turns a raise into a value, so the callable assert catches it
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:40-41 docstring example prices to 8 places, and no warning at a zero knot
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:56 flat 0.05 prices equal 1.05**-t
- harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py:72 Nelson Siegel prices equal exp(-r t), r by the textbook formula
Guesses:
- the docstring example's clean output means a knot at 0 warns nothing [claude]
- flat_curve at freq 1 compounds once a year, from "freq equals compounding frequency" [claude]
- Nelson Siegel rates are continuous, as the nelson_siegel_zero_rate docstring says [claude]
```

## T+47 rework framer-e2e-price-yield

Fix bead: framer-e2e-price-yield-fix

[user] rework after merge: Drop test_docstring_pair_round_trips. It repeats test_bond_yield_documented_example in harness/unit/test_bond_edges.py line for line and adds no line or branch. Keep the round trip property and the pvaf strict xfail.

## T+48 stop framer-unit-annuity-values

Sent to the user's live read:

- stop: strict expected failure, pins a real bug: harness/unit/test_annuity_values.py:98 test_zero_pv_needs_zero_instalment
- stop: strict expected failure, pins a real bug: harness/unit/test_annuity_values.py:111 test_zero_pv_needs_zero_periods

## T+48 live framer-unit-annuity-values

Merge: `4d7e387`, Unit: annuity values against Excel and the docstrings
read_depth: brief-lines

Checks:

- check-tests xfail: harness/unit/test_annuity_values.py:98 test_zero_pv_needs_zero_instalment: strict expected failure, pins a real bug
- check-tests xfail: harness/unit/test_annuity_values.py:111 test_zero_pv_needs_zero_periods: strict expected failure, pins a real bug
- check-tests ok: 7 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 121, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-unit-annuity-values-gate.log
- stop: strict expected failure, pins a real bug: harness/unit/test_annuity_values.py:98 test_zero_pv_needs_zero_instalment
- stop: strict expected failure, pins a real bug: harness/unit/test_annuity_values.py:111 test_zero_pv_needs_zero_periods
- note: harness/unit/test_annuity_values.py:20 test_annuity_pv_matches_excel_pv rests on definition ordinary annuity present value, computed in the test by pv_ordinary, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula)
- note: harness/unit/test_annuity_values.py:34 test_annuity_instalment_immediate_and_deferred_start rests on definition annuity due, computed in the test by pv_ordinary, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity due is ordinary times (1+r))
- note: harness/unit/test_annuity_values.py:51 test_perpetuity_rate rests on definition perpetuity pv = c/r, computed in the test by its own arithmetic, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, perpetuity formula)
- note: harness/unit/test_annuity_values.py:66 test_annuity_fv_ignores_immediate_start rests on definition ordinary annuity future value, computed in the test by fv_ordinary, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula)
- note: harness/unit/test_annuity_values.py:81 test_annuity_periods rests on definition NPER n = -ln(1 - pv*r/pmt)/ln(1+r), computed in the test by its own arithmetic, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula solved for n)
- note: harness/unit/test_annuity_values.py:98 test_zero_pv_needs_zero_instalment rests on definition PMT = pv * r / (1 - (1+r)^-n), computed in the test by pv_ordinary, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula solved for the payment)
- note: harness/unit/test_annuity_values.py:111 test_zero_pv_needs_zero_periods rests on definition NPER n = -ln(1 - pv*r/pmt)/ln(1+r), computed in the test by its own arithmetic, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity formula solved for n)
- route: live

Brief:

```text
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
```

## T+51 auto framer-unit-chk-present-value-fvaf

Merge: `3c003e7`, Checked decisions: present_value.py fvaf, 1 probe
read_depth: auto

Checks:

- check-tests ok: 1 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 18, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.6.log
- route: auto

Brief:

```text
# Brief: framer-unit-chk-present-value-fvaf
Proves: fvaf(r=[0, 0.1], n=10) returns an array equal to the documented [10.0, 15.9374246], held by assert.
Oracle: doc-1: fvaf(r=0.1, n=10) is 15.9374246 and fvaf at r=0 equals n (10.0)
Break: sut/bond_pricing/present_value.py:72 added return None at the top of fvaf
Fails: test_fvaf_returns_documented_array
Message: FAILED harness/unit/test_checked_present_value_fvaf.py::test_fvaf_returns_documented_array
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_checked_present_value_fvaf.py:15 calls fvaf with the docstring's rate list
- harness/unit/test_checked_present_value_fvaf.py:16-18 asserts an ndarray equal to [10.0, 15.9374246]
Guesses:
- rounding to 8 places matches the docstring's 8 place rounding [claude]
```

## T+51 stop framer-unit-chk-present-value-duration

Sent to the user's live read:

- stop: strict expected failure, pins a real bug: harness/unit/checked_present-value-duration/test_duration.py:57 test_duration_accepts_cf_t_as_a_list

## T+51 auto framer-unit-surv-no-scipy-workarounds-bracket-root-37

Merge: `304af82`, Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants
read_depth: auto

Checks:

- check-tests char: harness/unit/test_survivor_no_scipy_workarounds_bracket_root_37.py:7 test_root_below_guess_gets_one_percent_bracket: Driver survivor bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_37, survivor bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_38, survivor bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_40, survivor bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_36
- check-tests ok: 1 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 17, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.6.log
- route: auto

Brief:

```text
# Brief: framer-unit-surv-no-scipy-workarounds-bracket-root-37
Proves: bracket_root brackets a root at 0.305 under a guess of 1 as [0.30, 0.31], so the 4 downward-search mutants fail.
Oracle: char-10: bracket_root keeps its current outcomes at lines 75 and 76
Break: sut/bond_pricing/no_scipy_workarounds.py:76 set R = L - step
Fails: test_root_below_guess_gets_one_percent_bracket
Message: assert 0.2899999999999999 == 0.31 ± 1.0e-09
Pattern: harness/unit/test_survivor_no_scipy_workarounds_no_scipy_warn_1.py
Key lines:
- harness/unit/test_survivor_no_scipy_workarounds_bracket_root_37.py:15 calls bracket_root with f(x) = x - 0.305 and guess 1
- harness/unit/test_survivor_no_scipy_workarounds_bracket_root_37.py:16-17 asserts L 0.30 and R 0.31
Guesses:
- the expected bracket is the grid step around the root, from the 1% grid the code walks first [claude]
```

## T+52 auto framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2

Merge: `5a9cebc`, Checked decisions: zero_curve_bond_price.py zero_curve_bond_price, 1 probe
read_depth: auto

Checks:

- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 39, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.6.log
- note: harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py:13 test_defaults_price_a_one_year_zero_coupon_bond rests on definition bond price as discounted cash flows, computed in the test by dcf_price, never by the SUT (Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing)
- note: harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py:28 test_coupon_bond_on_flat_curve rests on definition bond price as discounted cash flows, computed in the test by dcf_price, never by the SUT (Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing)
- route: auto

Brief:

```text
# Brief: framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2
Proves: zero_curve_bond_price with default cpn 0, mat 1, face 100 prices at 100 times the one year zero price, and a 10 year coupon bond equals its discounted cash flows.
Oracle: doc-22: clean price of coupon bond using zero yields, computed by the discounted cash flow definition in the test
Break: sut/bond_pricing/zero_curve_bond_price.py:370 changed default cpn=0 to cpn=1
Fails: test_defaults_price_a_one_year_zero_coupon_bond
Message: assert 182.4341649025257 == 90.0 ± 9.0e-08
Pattern: harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py
Key lines:
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py:7-10 dcf_price, the textbook sum of discounted coupons and face
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py:23-25 defaults call, asserts not None and the 90.0 price
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py:37-39 flat 8 percent curve, 10 percent annual coupon
Guesses:
- with settle None and whole year maturity, accrued interest is 0, so clean equals the DCF price [claude]
```

## T+53 live framer-unit-chk-present-value-duration

Merge: `9de2f29`, Checked decisions: present_value.py duration, 1 probe
read_depth: brief-lines

Checks:

- check-tests xfail: harness/unit/checked_present-value-duration/test_duration.py:57 test_duration_accepts_cf_t_as_a_list: strict expected failure, pins a real bug
- check-tests ok: 4 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 67, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-unit-chk-present-value-duration-gate.log
- stop: strict expected failure, pins a real bug: harness/unit/checked_present-value-duration/test_duration.py:57 test_duration_accepts_cf_t_as_a_list
- note: harness/unit/checked_present-value-duration/test_duration.py:14 test_duration_doc_example_is_macaulay rests on definition Macaulay duration, computed in the test by macaulay, never by the SUT (Reference: Macaulay 1938, NBER, and Fabozzi, Bond Markets, Analysis and Strategies, ch. 4)
- note: harness/unit/checked_present-value-duration/test_duration.py:28 test_duration_semiannual_cash_flows_space_by_half_years rests on definition Macaulay duration, computed in the test by macaulay, never by the SUT (Reference: Macaulay 1938, NBER, and Fabozzi, Bond Markets, Analysis and Strategies, ch. 4)
- note: harness/unit/checked_present-value-duration/test_duration.py:42 test_duration_uses_given_cash_flow_times rests on definition Macaulay duration, computed in the test by macaulay, never by the SUT (Reference: Macaulay 1938, NBER, and Fabozzi, Bond Markets, Analysis and Strategies, ch. 4)
- note: harness/unit/checked_present-value-duration/test_duration.py:57 test_duration_accepts_cf_t_as_a_list rests on definition Macaulay duration, computed in the test by macaulay, never by the SUT (Reference: Macaulay 1938, NBER, and Fabozzi, Bond Markets, Analysis and Strategies, ch. 4)
- route: live

Brief:

```text
# Brief: framer-unit-chk-present-value-duration
Proves: duration is the Macaulay duration for the doc example, semi-annual flows and given cf_t times.
Oracle: doc-26: docstring example 1.99800731, Macaulay duration computed in the test
Break: sut/bond_pricing/present_value.py:226 changed 1/cf_freq to 1*cf_freq
Fails: test_duration_semiannual_cash_flows_space_by_half_years
Message: assert 2.956734847770761 == 1.456734847770761
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/checked_present-value-duration/test_duration.py:7-10 Macaulay helper, sum(t PV) / sum(PV) with discrete compounding
- harness/unit/checked_present-value-duration/test_duration.py:24-25 doc example 1.99800731 and the helper
- harness/unit/checked_present-value-duration/test_duration.py:39 semi-annual flows at 0.5, 1, 1.5 years
- harness/unit/checked_present-value-duration/test_duration.py:53 array cf_t at 0.25, 2, 5 years
- harness/unit/checked_present-value-duration/test_duration.py:67 list cf_t, strict xfail, real bug at present_value.py:232
Guesses:
- default duration means Macaulay, as the doc example's 1.998 at times 1 to 4 shows [claude]
- a plain list counts as the documented sequence of floats for cf_t [claude]
```

## T+56 stop framer-unit-chk-present-value-annuity-instalment-breakup

Sent to the user's live read:

- stop: orchestrator concern: kill check leaves mutmut_1 (the terminal_payment default) alive. The body never reads terminal_payment (doc-9 bug at present_value.py:688), so no test can kill it until the bug is fixed. The brief asks the user to set it aside. A send-back can't fix it.
- stop: strict expected failure, pins a real bug: harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:36 test_breakup_instalment_takes_fv_and_terminal_payment

## T+58 stop framer-e2e-price-yield-fix

Sent to the user's live read:

- stop: second rework of this bead (2 reworks)

## T+59 live framer-unit-chk-present-value-annuity-instalment-breakup

Merge: `047f5be`, Checked decisions: present_value.py annuity_instalment_breakup, 1 probe
read_depth: brief-lines

Checks:

- check-tests xfail: harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:36 test_breakup_instalment_takes_fv_and_terminal_payment: strict expected failure, pins a real bug
- check-tests ok: 3 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 65, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-unit-chk-present-value-annuity-instalment-breakup-gate.log
- stop: orchestrator concern: kill check leaves mutmut_1 (the terminal_payment default) alive. The body never reads terminal_payment (doc-9 bug at present_value.py:688), so no test can kill it until the bug is fixed. The brief asks the user to set it aside. A send-back can't fix it.
- stop: strict expected failure, pins a real bug: harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:36 test_breakup_instalment_takes_fv_and_terminal_payment
- note: harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:12 test_breakup_period_six_is_the_documented_dict rests on definition level payment amortization, computed in the test by level_payment, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity and loan amortization)
- note: harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:36 test_breakup_instalment_takes_fv_and_terminal_payment rests on definition level payment annuity with balloon, computed in the test by level_payment, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity present value)
- note: harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py:51 test_breakup_default_period_is_the_first rests on definition level payment amortization, computed in the test by its own arithmetic, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity and loan amortization)
- route: live

Brief:

```text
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
```

## T+59 live framer-e2e-price-yield-fix

Merge: `b10ace2`, Fix: E2E: price to yield round trip, years and date mode
read_depth: brief-lines

Checks:

- check-tests ok: 0 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 10, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-e2e-price-yield-fix-gate.log
- stop: second rework of this bead (2 reworks)
- note: not measured: harness/e2e/test_price_yield.py::test_yield_of_the_price_is_the_input_yield adds no line or branch over main, and the kill check ran 25 of the 94 live mutants on its lines, so it can't be judged
- note: not measured: harness/e2e/test_price_yield.py::test_tiny_positive_yield_round_trips adds no line or branch over main, and the kill check ran 25 of the 93 live mutants on its lines, so it can't be judged
- route: live

Brief:

```text
# Brief: framer-e2e-price-yield-fix
Proves: bond_yield of the price bond_price gives returns the input yield, for each freq, in years mode and ISDA date mode, yield 0 and on-coupon settles included. This fix only drops test_docstring_pair_round_trips.
Oracle: inv-1, doc-14: the price to yield round trip holds
Break: sut/bond_pricing/simple_bonds.py:421 the solver targets price * 1.001 instead of price
Fails: test_yield_of_the_price_is_the_input_yield
Message: AssertionError: ({'cpn': 0.0, 'mat': 0.25, 'freq': 1}, -0.005, -0.008970069865229607)
Pattern: harness/e2e/test_pattern.py
Key lines:
- harness/e2e/test_price_yield.py:32 the round trip, within 1e-6 in yield
- harness/e2e/test_price_yield.py:35 strict xfail for the pvaf bug, kept
Guesses:
- the bead's Proof break, the accrued sign at simple_bonds.py:258, leaves the round trip green, since bond_yield inverts the same bond_price. Red log .framer/logs/framer-e2e-price-yield-fix-red.log shows it. Only the dropped doc-14 pair caught it, and test_bond_yield_documented_example still does [claude]
```

## T+60 auto framer-unit-chk-present-value-annuity-pv

Merge: `fb98fec`, Checked decisions: present_value.py annuity_pv, 1 probe
read_depth: auto

Checks:

- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 37, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.8.log
- note: harness/unit/test_checked_present_value_annuity_pv.py:26 test_annuity_pv_default_instalment_is_one_per_period rests on definition present value of an ordinary annuity, computed in the test by its own arithmetic, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity PV = C (1/r - 1/(r(1+r)^t)))
- route: auto

Brief:

```text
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
```

## T+60 stop framer-unit-chk-present-value-annuity-rate

Sent to the user's live read:

- stop: check-tests didn't pass: provenance: .framer/briefs/framer-unit-chk-present-value-annuity-rate.md:13: [user] tag that no [user] line in picks.md or the notes backs
- stop: strict expected failure, pins a real bug: harness/unit/checked_present-value-annuity-rate/test_annuity_rate_fv.py:13 test_annuity_rate_meets_desired_future_value
- stop: second rework of this bead (2 reworks)

## T+61 live framer-unit-chk-present-value-annuity-rate

Merge: `ec9783f`, Checked decisions: present_value.py annuity_rate, 3 probes
read_depth: brief-lines

Checks:

- check-tests xfail: harness/unit/checked_present-value-annuity-rate/test_annuity_rate_fv.py:13 test_annuity_rate_meets_desired_future_value: strict expected failure, pins a real bug
- check-brief ok: brief matches the red run, lines: 25, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-unit-chk-present-value-annuity-rate-gate.log
- stop: check-tests didn't pass: provenance: .framer/briefs/framer-unit-chk-present-value-annuity-rate.md:13: [user] tag that no [user] line in picks.md or the notes backs
- stop: strict expected failure, pins a real bug: harness/unit/checked_present-value-annuity-rate/test_annuity_rate_fv.py:13 test_annuity_rate_meets_desired_future_value
- stop: second rework of this bead (2 reworks)
- note: harness/unit/checked_present-value-annuity-rate/test_annuity_rate_fv.py:13 test_annuity_rate_meets_desired_future_value rests on definition future value of an ordinary annuity, computed in the test by future_value_of_annuity, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, annuity future value FV = C((1+r)^n - 1)/r)
- route: live

Brief:

```text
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
```

## T+63 stop framer-unit-surv-simple-bonds-bond-price-1

Sent to the user's live read:

- stop: characterization test in a high-risk area: harness/unit/test_survivor_simple_bonds_bond_price_1.py:14 test_default_coupon_and_maturity_are_zero_and_one_year (bond_pricing/simple_bonds.py is a risk module)
- stop: characterization test in a high-risk area: harness/unit/test_survivor_simple_bonds_bond_price_1.py:26 test_default_yield_is_zero (bond_pricing/simple_bonds.py is a risk module)
- stop: characterization test in a high-risk area: harness/unit/test_survivor_simple_bonds_bond_price_1.py:38 test_default_frequency_is_semiannual (bond_pricing/simple_bonds.py is a risk module)

## T+65 rework framer-e2e-cashflow-roundtrips

Fix bead: framer-e2e-cashflow-roundtrips-fix

[user] rework after merge: test_npv_at_irr_is_zero fails at random. Hypothesis found irr of -80, 0, 0, 0, 0, 0, 36 gives 0.1001, where npv is -54.26. The IRR is 0.45 to the 1/6, minus 1, -12.5%. Pin that case as a strict xfail real bug per doc-17 and make the property deterministic.

## T+65 live framer-unit-surv-simple-bonds-bond-price-1

Merge: `dcb36a2`, Survivors (characterization): simple_bonds.py bond_price, 4 mutants
read_depth: brief-lines

Checks:

- check-tests char: harness/unit/test_survivor_simple_bonds_bond_price_1.py:14 test_default_coupon_and_maturity_are_zero_and_one_year: Driver survivor bond_pricing.simple_bonds.x_bond_price__mutmut_1, survivor bond_pricing.simple_bonds.x_bond_price__mutmut_2
- check-tests char: harness/unit/test_survivor_simple_bonds_bond_price_1.py:26 test_default_yield_is_zero: Driver survivor bond_pricing.simple_bonds.x_bond_price__mutmut_3
- check-tests char: harness/unit/test_survivor_simple_bonds_bond_price_1.py:38 test_default_frequency_is_semiannual: Driver survivor bond_pricing.simple_bonds.x_bond_price__mutmut_4
- check-tests ok: 3 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 48, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-unit-surv-simple-bonds-bond-price-1-gate.log
- stop: characterization test in a high-risk area: harness/unit/test_survivor_simple_bonds_bond_price_1.py:14 test_default_coupon_and_maturity_are_zero_and_one_year (bond_pricing/simple_bonds.py is a risk module)
- stop: characterization test in a high-risk area: harness/unit/test_survivor_simple_bonds_bond_price_1.py:26 test_default_yield_is_zero (bond_pricing/simple_bonds.py is a risk module)
- stop: characterization test in a high-risk area: harness/unit/test_survivor_simple_bonds_bond_price_1.py:38 test_default_frequency_is_semiannual (bond_pricing/simple_bonds.py is a risk module)
- note: not measured: harness/unit/test_survivor_simple_bonds_bond_price_1.py::test_default_frequency_is_semiannual adds no line or branch over main, and the kill check ran 84 of the 106 live mutants on its lines, so it can't be judged
- route: live

Brief:

```text
# Brief: framer-unit-surv-simple-bonds-bond-price-1
Proves: bond_price keeps its defaults cpn=0, mat=1, yld=0, freq=2, each checked by leaving it out.
Oracle: char-8: bond_price at simple_bonds.py:270, 271 keeps its current outcomes
Break: sut/bond_pricing/simple_bonds.py:270 changed the mat default 1 to 2
Fails: test_default_coupon_and_maturity_are_zero_and_one_year
Message: assert 120.0 == 110.0
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_simple_bonds_bond_price_1.py:7-11 textbook semiannual bond price, computed in the test
- harness/unit/test_survivor_simple_bonds_bond_price_1.py:23 bond_price(yld=0.1) equals a one year zero at 5 percent a half
- harness/unit/test_survivor_simple_bonds_bond_price_1.py:35 bond_price(cpn=0.1) equals 110, face plus coupons at zero yield
- harness/unit/test_survivor_simple_bonds_bond_price_1.py:47-48 bond_price(cpn=0.1, mat=1, yld=0.1) equals the semiannual price
Guesses:
- with settle None and a whole year maturity, accrued is zero, so clean equals the coupon-date price [claude]
- each of the 4 mutants was applied by hand and failed the unit layer [claude]
```

## T+67 auto framer-unit-surv-no-scipy-workarounds-my-irr-0-12

Merge: `038f5e6`, Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants
read_depth: auto

Checks:

- check-tests char: harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:14 test_no_bounds_starts_at_zero_and_finds_nearest_root: Driver survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_12, survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_11
- check-tests char: harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:25 test_lower_below_minus_one_is_refused_with_a_warning_by_default: Driver survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_1, survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_18
- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 37, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.10.log
- route: auto

Brief:

```text
# Brief: framer-unit-surv-no-scipy-workarounds-my-irr-0-12
Proves: my_irr_0 starts at 0 with no bounds, warns by default, and refuses lower below -1.
Oracle: char-12: my_irr_0 keeps its current outcomes at lines 28, 38, 41
Break: sut/bond_pricing/no_scipy_workarounds.py:38 set the default guess to 1
Fails: test_no_bounds_starts_at_zero_and_finds_nearest_root
Message: assert 0.9500006103515625 == 0.05 ± 1.0e-05
Pattern: harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py
Key lines:
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:9-11 a parabola with roots at 0.05 and 0.95
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:22 no bounds finds 0.05, the root next to 0
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:36 lower=-2 returns None
- harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py:37 one UserWarning with warn left at default
Guesses:
- all four mutants were checked by hand, each fails a test [claude]
```

## T+68 auto framer-unit-chk-simple-bonds-bond-price

Merge: `59dc609`, Checked decisions: simple_bonds.py bond_price, 1 probe
read_depth: auto

Checks:

- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 40, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.10.log
- note: harness/unit/test_checked_simple_bonds_bond_price.py:28 test_comp_freq_and_redeem_reach_the_price rests on definition bond price as discounted cash flows, computed in the test by dcf_price, never by the SUT (Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing)
- route: auto

Brief:

```text
# Brief: framer-unit-chk-simple-bonds-bond-price
Proves: bond_price returns the docstring's 93.37373582 in years mode, and comp_freq and redeem move the price as the discounted cash flow formula says.
Oracle: doc-11
Break: sut/bond_pricing/simple_bonds.py:320 made bond_price return None
Fails: test_docstring_years_mode_example
Message: assert None is not None
Pattern: harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py
Key lines:
- harness/unit/test_checked_simple_bonds_bond_price.py:10-12 dcf_price, the textbook formula with comp_freq converted to freq
- harness/unit/test_checked_simple_bonds_bond_price.py:24-25 asserts the docstring value 93.37373582
- harness/unit/test_checked_simple_bonds_bond_price.py:38-40 asserts comp_freq=1 and redeem=105 reach the price
Guesses:
- the yield is quoted at comp_freq and converted to the freq period rate, the usual convention [claude]
- the doc-11 date mode value is left out, since its daycount conflict is still open [claude]
```

## T+71 stop framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr

Sent to the user's live read:

- stop: second rework of this bead (2 reworks)

## T+72 live framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr

Merge: `481559a`, Checked decisions: zero_curve_bond_price.py zero_curve_bond_price_breakup, 2 probes
read_depth: brief-lines

Checks:

- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 45, budget 120
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-gate.log
- stop: second rework of this bead (2 reworks)
- note: harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr.py:14 test_defaults_price_a_one_year_zero_at_face rests on definition bond price as discounted cash flows, computed in the test by zero_price, never by the SUT (Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing)
- note: harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr.py:29 test_return_dataframe_gives_the_same_prices rests on definition bond price as discounted cash flows, computed in the test by zero_price, never by the SUT (Reference: Hull, Options Futures and Other Derivatives, 4.4 Bond pricing)
- route: live

Brief:

```text
# Brief: framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr
Proves: zero_curve_bond_price_breakup prices as discounted cash flows, as a dict by default and as a DataFrame on request.
Oracle: doc-21: dict or DataFrame, dirty: dirty price of the bond
Break: sut/bond_pricing/zero_curve_bond_price.py:365 returned the dict instead of dict_to_dataframe(result)
Fails: test_return_dataframe_gives_the_same_prices
Message: AssertionError: assert False
Key lines:
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr.py:23-26 defaults (cpn 0, mat 1) give dirty and clean of 100 P(1), accrued 0
- harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr.py:40-45 return_dataframe=True gives a DataFrame with 10 P(1) + 110 P(2)
Guesses:
- the expected price is the textbook sum of cash flows times zero prices, which doc-21 names but does not compute [claude]
- probe 343:5:fn:none is set aside, crash only. See the user's note in the bead notes [claude]
```

## T+73 read framer-cap-entry

The user read it after the merge.

## T+73 read framer-cap-component-runner

The user read it after the merge.

## T+73 read framer-cap-unit-runner

The user read it after the merge.

## T+73 stop framer-e2e-cashflow-roundtrips-fix

Sent to the user's live read:

- stop: strict expected failure, pins a real bug: harness/e2e/test_cashflow_roundtrips.py:44 test_irr_of_one_late_inflow_is_its_root_or_nan

## T+73 auto framer-unit-surv-simple-bonds-make-simple-day-counter-1

Merge: `355d244`, Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants
read_depth: auto

Checks:

- check-tests char: harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py:15 test_simple_day_count_is_actual_days_and_act365: Driver survivor bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_1
- check-tests char: harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py:34 test_simple_day_counter_warns_only_simple_is_available: Driver survivor bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_15, survivor bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_16, survivor bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_17
- check-tests ok: 2 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 45, budget 120
- files inside the Files line
- merge from main clean
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log logs/batch-gate.11.log
- note: survivor bead merges on its checks (.134): its new tests kill bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_1, bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_15, clear the value bar and add something over main
- route: auto

Brief:

```text
# Brief: framer-unit-surv-simple-bonds-make-simple-day-counter-1
Proves: the ACT/365 fallback counts actual days and warns with the exact line "Only 'simple' daycount (basically ACT/365) is available."
Oracle: char-7: _make_simple_day_counter keeps its current outcomes at simple_bonds.py:517, 527
Break: sut/bond_pricing/simple_bonds.py:527 prefixed the warning line with XX (mutant 15)
Fails: test_simple_day_counter_warns_only_simple_is_available
Message: assert "Only 'simple' daycount (basically ACT/365) is available." in ['Module isda_daycounters is not installed.', "XXOnly 'simple' daycount (basically ACT/365) is available.", 'To use other daycounts, install isda_daycounters from', 'https://github.com/miradulo/isda_daycounters']
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py:25-26 expected 60 days from toordinal, not the SUT
- harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py:27-31 asserts keys, default, no_isda, day_count and year_fraction 60/365
- harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py:43-45 splits the warning into lines and asserts one line equals the sentence exactly
Guesses:
- the warning text is a characterization of today's code, no doc gives it [claude]
```

## T+74 live framer-e2e-cashflow-roundtrips-fix

Merge: `f03b21c`, Fix: E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips
read_depth: brief-lines

Checks:

- check-tests xfail: harness/e2e/test_cashflow_roundtrips.py:44 test_irr_of_one_late_inflow_is_its_root_or_nan: strict expected failure, pins a real bug
- check-tests ok: 1 new tests carry provenance and an assertion
- check-brief ok: brief matches the red run, lines: 18, budget 180
- harness/run green: harness: PASS, 3 layers. Results in harness/results/summary.json, exit 0, log <run>/.framer/logs/framer-e2e-cashflow-roundtrips-fix-gate.log
- stop: strict expected failure, pins a real bug: harness/e2e/test_cashflow_roundtrips.py:44 test_irr_of_one_late_inflow_is_its_root_or_nan
- note: harness/e2e/test_cashflow_roundtrips.py:44 test_irr_of_one_late_inflow_is_its_root_or_nan rests on definition IRR of one outflow and one inflow, computed in the test by its own arithmetic, never by the SUT (Reference: Brealey, Myers and Allen, Principles of Corporate Finance, ch. 5, IRR)
- note: not measured: harness/e2e/test_cashflow_roundtrips.py::test_annuity_functions_invert_each_other adds no line or branch over main, and the kill check ran 34 of the 65 live mutants on its lines, so it can't be judged
- note: not measured: harness/e2e/test_cashflow_roundtrips.py::test_annuity_periods_at_zero_rate_counts_the_terminal_payment adds no line or branch over main, and the kill check ran 33 of the 58 live mutants on its lines, so it can't be judged
- note: not measured: harness/e2e/test_cashflow_roundtrips.py::test_equiv_rate_there_and_back_returns_the_rate adds no line or branch over main, and the kill check ran 33 of the 58 live mutants on its lines, so it can't be judged
- note: not measured: harness/e2e/test_cashflow_roundtrips.py::test_par_to_zero_and_back_returns_the_par_yields adds no line or branch over main, and the kill check ran 33 of the 58 live mutants on its lines, so it can't be judged
- route: live

Brief:

```text
# Brief: framer-e2e-cashflow-roundtrips-fix
Proves: the cash flow round trips of stake 4 hold, the npv at irr property runs the same 200 cases each time, and the irr case newton gets wrong is pinned as a real bug.
Oracle: inv-2, inv-3, inv-4. The pinned irr case computes the IRR definition in the test.
Break: sut/bond_pricing/present_value.py:340 dropped the terminal_payment term in annuity_pv
Fails: test_cashflow_roundtrips.py::test_annuity_functions_invert_each_other
Message: AssertionError: assert False
Pattern: harness/e2e/test_cashflow_roundtrips.py
Key lines:
- harness/e2e/test_cashflow_roundtrips.py:27 derandomize=True on the npv at irr property
- harness/e2e/test_cashflow_roundtrips.py:43 strict xfail, doc-17 real bug at sut/bond_pricing/utils.py:48
- harness/e2e/test_cashflow_roundtrips.py:51-55 irr of -80, 0 x5, 36 is (36/80)**(1/6) - 1 or nan
Guesses:
- doc-17 lets irr return nan, so the pinned test accepts nan or the true root [claude]
- utils.py:48 trusts newton's converged flag, which is where a non-root gets out [claude]
```

## T+76 read framer-unit-chk-zero-curve-bond-price-par-yld-to-zero

The user read it after the merge.
