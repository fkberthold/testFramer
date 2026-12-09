# Build: bond_pricing harness

The build is where agents wrote the new tests, one task (a bead) at a time. Each merged once its checks passed. In each table, Confirm links the file behind a row, and a dotted word shows its meaning on hover. Every term is also in Terms at the end.

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **Planned** | Beads planned | 16 planned: capability 4, test 12, plus 2 in reserve and 26 added during the build from the reserve queue, 44 beads to build. 1 more were left out of the plan, 45 beads in all | [plan.json](plan.json) |
| **Done** | Merges | 35 merged: capability 4, test 31 | [timeline](#merge-timeline) |
| **Pending** | Read queue | 22 merged on their checks alone, 13 read by the user before merging, 4 of 22 read since | [gate log](gate-log.md) |
| **Unfinished** | Beads not merged | 9 not finished by the build's stop at minute 75 | [beads](#beads) |
| **Skipped** | Skipped beads | 1 skipped: unit 1 | [plan.json](plan.json) |
| **Reserve** | Reserve | 0 left in reserve, 0 min of estimates. 11 pulled into the build, the beads added during the build | [queue](reserve.tsv) |
| **Found** | Line coverage | 76.1% before, 93.3% after | [gain.md](gain.md) |

- **Beads planned:** Counted from the plan as the user approved it. A capability builds shared test machinery, not a test. Reserve beads wait for spare time, and left out beads were never started.
- **Merges:** A merge adds one finished task to the main branch. Counted from git log main --merges when this page was made. Each merge's minute is in the Merge timeline.
- **Read queue:** A merge on its checks alone lands at once and waits for the user to read it later. During the run they say `read <id>` or `rework <id> <why>`.
- **Beads not merged:** Each one is in the Beads table with its note.
- **Skipped beads:** The planner left them out of the plan. Each one's reason is in Gaps and skips.
- **Reserve:** Extra tasks held back. The build starts them, top first, when a worker (one agent on one task) is free and no planned task is ready.
- **Line coverage:** The share of the project's code lines some test runs. Before is the project's own tests, as recon measured them at the start. After counts a line, branch or mutant when either that measure or a run of the new tests alone at the end covers or kills it.

**Why it matters:** The build merged 35 beads, 4 of machinery and 31 of tests, and stopped at minute 75 of a 90 minute clock with 9 unfinished. Line coverage began high from the doctests, 76.1%, and ended at 93.3%. Branches, mutants killed and deliberately checked decisions began lower and have more room, now 78.6%, 85.2% and 63.9%.

## Bead graph

Every planned task, and which waits on which.

16 planned beads, 15 merged, 0 in progress. 11 reserve beads, extra tasks held back for spare time, were started, 10 of them merged.
1 more are skipped: unit 1.

```mermaid
flowchart LR
  %% Arrows point from a bead to the beads that wait on it. Fill shows status.
  n_framer_cap_entry["framer-cap-entry"]:::done
  n_framer_cap_unit_runner["framer-cap-unit-runner"]:::done
  n_framer_cap_e2e_runner["framer-cap-e2e-runner"]:::done
  n_framer_cap_component_runner["framer-cap-component-runner"]:::done
  n_framer_unit_bond_edges["framer-unit-bond-edges"]:::done
  n_framer_unit_annuity_values["framer-unit-annuity-values"]:::done
  n_framer_unit_rate_values["framer-unit-rate-values"]:::done
  n_framer_e2e_price_yield["framer-e2e-price-yield"]:::done
  n_framer_e2e_cashflow_roundtrips["framer-e2e-cashflow-roundtrips"]:::done
  n_framer_component_noscipy_solver["framer-component-noscipy-solver"]:::done
  n_framer_component_isda_daycount["framer-component-isda-daycount"]:::done
  n_framer_unit_chk_present_value_annuity_instalment_breakup["framer-unit-chk-present-value-annuity-instalment-breakup"]:::done
  n_framer_unit_chk_present_value_annuity_rate["framer-unit-chk-present-value-annuity-rate"]:::done
  n_framer_unit_chk_simple_bonds_bond_coupon_periods["framer-unit-chk-simple-bonds-bond-coupon-periods"]:::done
  n_framer_unit_chk_utils_newton_wrapper["framer-unit-chk-utils-newton-wrapper"]:::unfinished
  n_framer_unit_chk_zero_curve_bond_price_par_yld_to_zero["framer-unit-chk-zero-curve-bond-price-par-yld-to-zero"]:::done
  n_framer_unit_chk_zero_curve_bond_price_zero_to_par["framer-unit-chk-zero-curve-bond-price-zero-to-par"]:::done
  n_framer_unit_chk_present_value_duration["framer-unit-chk-present-value-duration"]:::done
  n_framer_unit_skipped_rest["framer-unit-skipped-rest"]:::skipped
  n_framer_e2e_cashflow_roundtrips_fix["framer-e2e-cashflow-roundtrips-fix"]:::done
  n_framer_e2e_price_yield_fix["framer-e2e-price-yield-fix"]:::done
  n_framer_unit_chk_present_value_annuity_pv["framer-unit-chk-present-value-annuity-pv"]:::done
  n_framer_unit_chk_present_value_equiv_rate["framer-unit-chk-present-value-equiv-rate"]:::done
  n_framer_unit_chk_present_value_fvaf["framer-unit-chk-present-value-fvaf"]:::done
  n_framer_unit_chk_present_value_pvaf["framer-unit-chk-present-value-pvaf"]:::done
  n_framer_unit_chk_simple_bonds_bond_price["framer-unit-chk-simple-bonds-bond-price"]:::done
  n_framer_unit_chk_zero_curve_bond_price_make_zero_price_fu["framer-unit-chk-zero-curve-bond-price-make-zero-price-fu"]:::done
  n_framer_unit_chk_zero_curve_bond_price_zero_curve_bond_pr["framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr"]:::done
  n_framer_unit_chk_zero_curve_bond_price_zero_curve_bond_pr_2["framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2"]:::done
  n_framer_unit_surv_key_rates_make_krs_1["framer-unit-surv-key-rates-make-krs-1"]:::done
  n_framer_unit_surv_no_scipy_workarounds_bracket_root_37["framer-unit-surv-no-scipy-workarounds-bracket-root-37"]:::done
  n_framer_unit_surv_no_scipy_workarounds_my_irr_0_12["framer-unit-surv-no-scipy-workarounds-my-irr-0-12"]:::done
  n_framer_unit_surv_no_scipy_workarounds_my_irr_0_4["framer-unit-surv-no-scipy-workarounds-my-irr-0-4"]:::done
  n_framer_unit_surv_no_scipy_workarounds_no_scipy_warn_1["framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1"]:::done
  n_framer_unit_surv_simple_bonds_bond_price_1["framer-unit-surv-simple-bonds-bond-price-1"]:::done
  n_framer_unit_surv_simple_bonds_bond_price_breakup_1["framer-unit-surv-simple-bonds-bond-price-breakup-1"]:::done
  n_framer_unit_surv_simple_bonds_make_simple_day_counter_1["framer-unit-surv-simple-bonds-make-simple-day-counter-1"]:::done
  n_framer_cap_entry --> n_framer_cap_unit_runner
  n_framer_cap_entry --> n_framer_cap_e2e_runner
  n_framer_cap_entry --> n_framer_cap_component_runner
  n_framer_cap_entry --> n_framer_unit_bond_edges
  n_framer_cap_unit_runner --> n_framer_unit_bond_edges
  n_framer_cap_entry --> n_framer_unit_annuity_values
  n_framer_cap_unit_runner --> n_framer_unit_annuity_values
  n_framer_cap_entry --> n_framer_unit_rate_values
  n_framer_cap_unit_runner --> n_framer_unit_rate_values
  n_framer_cap_entry --> n_framer_e2e_price_yield
  n_framer_cap_e2e_runner --> n_framer_e2e_price_yield
  n_framer_cap_entry --> n_framer_e2e_cashflow_roundtrips
  n_framer_cap_e2e_runner --> n_framer_e2e_cashflow_roundtrips
  n_framer_cap_entry --> n_framer_component_noscipy_solver
  n_framer_cap_component_runner --> n_framer_component_noscipy_solver
  n_framer_cap_entry --> n_framer_component_isda_daycount
  n_framer_cap_component_runner --> n_framer_component_isda_daycount
  n_framer_cap_entry --> n_framer_unit_chk_present_value_annuity_instalment_breakup
  n_framer_cap_unit_runner --> n_framer_unit_chk_present_value_annuity_instalment_breakup
  n_framer_cap_entry --> n_framer_unit_chk_present_value_annuity_rate
  n_framer_cap_unit_runner --> n_framer_unit_chk_present_value_annuity_rate
  n_framer_cap_entry --> n_framer_unit_chk_simple_bonds_bond_coupon_periods
  n_framer_cap_unit_runner --> n_framer_unit_chk_simple_bonds_bond_coupon_periods
  n_framer_cap_entry --> n_framer_unit_chk_utils_newton_wrapper
  n_framer_cap_unit_runner --> n_framer_unit_chk_utils_newton_wrapper
  n_framer_cap_entry --> n_framer_unit_chk_zero_curve_bond_price_par_yld_to_zero
  n_framer_cap_unit_runner --> n_framer_unit_chk_zero_curve_bond_price_par_yld_to_zero
  n_framer_cap_entry --> n_framer_unit_chk_zero_curve_bond_price_zero_to_par
  n_framer_cap_unit_runner --> n_framer_unit_chk_zero_curve_bond_price_zero_to_par
  n_framer_cap_entry --> n_framer_unit_chk_present_value_duration
  n_framer_cap_unit_runner --> n_framer_unit_chk_present_value_duration
  classDef done fill:#d4edda,stroke:#2e7d32
  classDef unfinished fill:#f8d7da,stroke:#c62828
  classDef skipped fill:#ffffff,stroke:#9e9e9e,stroke-dasharray:4
```

## Harness layers

The new tests, grouped by how they reach the project's code.

One command, harness/run, runs the layers that are present and fails if any layer fails. The 3 layers hold real tests now: unit 65, component 10 and e2e 11. The last run made 90 test runs and passed, with 9 expected failures: annuity period count 2, annuity instalment 1, instalment breakup 1, annuity rate 1, bond duration 1, zero yield duration 1, root finder 1, annuity factor 1.

```mermaid
flowchart TD
  run["harness/run"] --> unit
  run["harness/run"] --> component
  run["harness/run"] --> e2e
```

| Status | Layer | Tool | Tests | Checks | Confirm |
|---|---|---|---|---|---|
| **Done** | unit | pytest 9.2.0 | 65 tests, 69 test runs: breakup 3, annuity rate fv 1, duration 4, bond coupon periods 4, par yld to zero defaults 1, zero to par 2, annuity values 7, bond edges 5, checked present value annuity pv 2, checked present value equiv rate 3, checked present value fvaf 1, checked present value pvaf 1, checked simple bonds bond price 2, checked zero curve bond price make zero price fu 3, checked zero curve bond price zero curve bond pr 2, checked zero curve bond price zero curve bond pr 2 2, pattern 2, rate values 6, survivor key rates make krs 1 1, survivor no scipy workarounds bracket root 37 1, survivor no scipy workarounds my irr 0 12 2, survivor no scipy workarounds my irr 0 4 2, survivor no scipy workarounds no scipy warn 1 1, survivor simple bonds bond price 1 3, survivor simple bonds bond price breakup 1 2, survivor simple bonds make simple day counter 1 2 | doc-9, doc-16, doc-26, doc-20, doc-19, doc-15, inv-4, doc-24, doc-4, doc-5, doc-6, doc-7, doc-8, char-2, doc-13, doc-14, doc-27, char-1, doc-3, doc-1, doc-11, doc-18, doc-21, doc-22, doc-2, char-5, char-10, char-12, char-9, char-4, char-8, char-6, char-7 | [summary.json](../harness/results/summary.json) |
| **Done** | component | pytest 9.2.0 | 10 tests: isda daycount 3, noscipy solver 5, pattern 2 | doc-11, doc-12, doc-17, inv-2 | [summary.json](../harness/results/summary.json) |
| **Done** | e2e | pytest with Hypothesis | 11 tests: cashflow roundtrips 6, pattern 3, price yield 2 | inv-2, doc-17, inv-3, inv-4, inv-1, doc-14 | [summary.json](../harness/results/summary.json) |

- **unit:** 65 tests, 69 test runs, 6 expected to fail, each recording a bug that fails until it's fixed, 2 s in the last run. A test runs once per input set, so there are more runs than tests.
- **component:** 10 tests, 0 skipped, 1 s in the last run.
- **e2e:** 11 tests, 3 expected to fail, each recording a bug that fails until it's fixed, 7 s in the last run.

## Beads

Every task, what it proves and how far it got.

35 merged, 21 sent back for rework, 9 unfinished and 1 skipped: unit 1.

| Status | Item | Proves | Checks | Tests | Confirm |
|---|---|---|---|---|---|
| **Done** | Capability: harness entry point (framer-cap-entry) | harness/run runs every present layer and exits 0 only when all pass. | none | 0 | [brief](briefs/framer-cap-entry.md), [gate log](logs/framer-cap-entry-gate.log) |
| **Done** | Capability: unit layer runner and pattern test (framer-cap-unit-runner) | harness/run unit runs pytest over harness/unit/ against this tree's sut/, passes with no tests, and its pattern test catches an fvaf break. fvaf is a unit main's tests don't reach. | none | 2 | [brief](briefs/framer-cap-unit-runner.md), [gate log](logs/framer-cap-unit-runner-gate.4.log) |
| **Done** | Capability: e2e property runner and bond input generators (framer-cap-e2e-runner) | harness/run e2e installs pinned Hypothesis, runs property tests, and exits 0 with no tests. The generators reach yield 0, freq 12 and a coupon-date settle. | none | 3 | [brief](briefs/framer-cap-e2e-runner.md), [gate log](logs/framer-cap-e2e-runner-gate.4.log) |
| **Done** | Capability: component runner and day count mode fixture (framer-cap-component-runner) | the component layer runs, and simple_daycount puts simple_bonds in ACT/365 mode, then ISDA mode comes back. | none | 2 | [brief](briefs/framer-cap-component-runner.md), [gate log](logs/framer-cap-component-runner-gate.4.log) |
| **Done** | Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates (framer-unit-bond-edges) | a coupon-date settle gives accrued 0, bond_yield gives 0.09000592 or nan, coupon dates need a settle, and zero-yield duration is the cash-weighted mean time. | doc-13, doc-14, doc-27, char-1 | 5 | [brief](briefs/framer-unit-bond-edges.md), [gate log](logs/framer-unit-bond-edges-gate.log) |
| **Done** | Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values) | annuity pv, fv, instalment, perpetuity rate and periods match Excel, issues 8, 9, 11 and the closed forms, and pv=0 gives 0. | doc-4, doc-5, doc-6, doc-7, doc-8, char-2 | 7 | [brief](briefs/framer-unit-annuity-values.md), [gate log](logs/framer-unit-annuity-values-gate.log) |
| **Done** | Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values) | pvaf, fvaf, npv and equiv_rate give their documented values and closed forms, and pvaf and fvaf at r=0 give n with no RuntimeWarning. | doc-1, doc-2, doc-3 | 6 | [brief](briefs/framer-unit-rate-values.md), [gate log](logs/framer-unit-rate-values-gate.log) |
| **Done** | E2E: price to yield round trip, years and date mode (framer-e2e-price-yield) | bond_yield of the price bond_price gives returns the input yield, for each freq, in years mode and ISDA date mode, yield 0 and on-coupon settles included. | inv-1, doc-14 | 3 | [brief](briefs/framer-e2e-price-yield.md), [gate log](logs/framer-e2e-price-yield-gate.2.log) |
| **Done** | E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips) | npv at irr is 0, the four annuity functions invert each other with immediate_start and terminal_payment, equiv_rate a to b and back returns the rate, and par to zero to par returns the par yields. | inv-2, inv-3, inv-4 | 5 | [brief](briefs/framer-e2e-cashflow-roundtrips.md), [gate log](logs/framer-e2e-cashflow-roundtrips-gate.log) |
| **Done** | Component: no-scipy root finder my_irr, bracket_root and bisection (framer-component-noscipy-solver) | the no-scipy fallback finds doc-17's root 1.0, returns nan with no root, zeroes a par bond's npv at its coupon rate, and bisection stops within tol. | doc-17, inv-2 | 5 | [brief](briefs/framer-component-noscipy-solver.md), [gate log](logs/framer-component-noscipy-solver-gate.log) |
| **Done** | Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount) | the default day count is ISDA 30/360 with doc-11's values, and the ACT/365 fallback accrues 8 times 105 days over 365 and warns. | doc-11, doc-12 | 3 | [brief](briefs/framer-component-isda-daycount.md), [gate log](logs/framer-component-isda-daycount-gate.log) |
| **Done** | Checked decisions: present_value.py annuity_instalment_breakup, 1 probe (framer-unit-chk-present-value-annuity-instalment-breakup) | annuity_instalment_breakup returns the documented period 6 dict, defaults to period 1, and its Instalment should count fv and the balloon payment. | doc-9 | 3 | [brief](briefs/framer-unit-chk-present-value-annuity-instalment-breakup.md), [gate log](logs/framer-unit-chk-present-value-annuity-instalment-breakup-gate.log) |
| **Done** | Checked decisions: present_value.py annuity_rate, 3 probes (framer-unit-chk-present-value-annuity-rate) | annuity_rate with n_periods 10, instalment 100 and fv 1593.74246 should give 0.10, as the user and Excel's RATE say. It ignores fv today, so the test strict-xfails as a real bug. | doc-16 | 1 | [brief](briefs/framer-unit-chk-present-value-annuity-rate.md), [gate log](logs/framer-unit-chk-present-value-annuity-rate-gate.log) |
| **Done** | Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods) | bond_coupon_periods returns a DataFrame on request, keeps its 1 year semiannual defaults, and a named actual/365 daycount gives 72/365 x 2 and 110/365 x 2. | doc-20, doc-19 | 4 | [brief](briefs/framer-unit-chk-simple-bonds-bond-coupon-periods.md), [gate log](logs/framer-unit-chk-simple-bonds-bond-coupon-periods-gate.log) |
| **Unfinished** | Checked decisions: utils.py newton_wrapper, 2 probes (framer-unit-chk-utils-newton-wrapper) | newton_wrapper returns the root when Newton converges, nan with a warning by default when it fails, and the root through the no-scipy fallback. | doc-17 | 0 | [brief](briefs/framer-unit-chk-utils-newton-wrapper.md), [gate log](logs/framer-unit-chk-utils-newton-wrapper-gate.log) |
| **Done** | Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero) | a default call of par_yld_to_zero returns a dict of annual zeros that reprice each par bond to par. | doc-15, inv-4 | 1 | [brief](briefs/framer-unit-chk-zero-curve-bond-price-par-yld-to-zero.md), [gate log](logs/framer-unit-chk-zero-curve-bond-price-par-yld-to-zero-gate.log) |
| **Done** | Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par) | zero_to_par with no freq gives annual par yields, so freq=1 is the default, and freq 2 yields convert right. | doc-24 | 2 | [brief](briefs/framer-unit-chk-zero-curve-bond-price-zero-to-par.md), [gate log](logs/framer-unit-chk-zero-curve-bond-price-zero-to-par-gate.log) |
| **Done** | Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration) | duration is the Macaulay duration for the doc example, semi-annual flows and given cf_t times. | doc-26 | 4 | [brief](briefs/framer-unit-chk-present-value-duration.md), [gate log](logs/framer-unit-chk-present-value-duration-gate.log) |
| **Done** | Fix: E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips-fix) | the cash flow round trips of [stake 4](viewer/index.html#explore/stake/stake-4) hold, the npv at irr property runs the same 200 cases each time, and the irr case newton gets wrong is pinned as a real bug. | inv-2, inv-3, inv-4 | 1 | [brief](briefs/framer-e2e-cashflow-roundtrips-fix.md), [gate log](logs/framer-e2e-cashflow-roundtrips-fix-gate.log) |
| **Done** | Fix: E2E: price to yield round trip, years and date mode (framer-e2e-price-yield-fix) | bond_yield of the price bond_price gives returns the input yield, for each freq, in years mode and ISDA date mode, yield 0 and on-coupon settles included. This fix only drops test_docstring_pair_round_trips. | inv-1, doc-14 | 0 | [brief](briefs/framer-e2e-price-yield-fix.md), [gate log](logs/framer-e2e-price-yield-fix-gate.log) |
| **Unfinished** | Checked decisions: present_value.py annuity_fv, 1 probe (framer-unit-chk-present-value-annuity-fv) | annuity_fv returns the docstring example and, with defaults, the textbook FV of 1 per period in arrears. | doc-23 | 0 | [brief](briefs/framer-unit-chk-present-value-annuity-fv.md) |
| **Unfinished** | Checked decisions: present_value.py annuity_instalment, 5 probes (framer-unit-chk-present-value-annuity-instalment) | annuity_instalment pays doc-5's 110 and 121 for pv 210, the sinking fund payment for fv only, and adds discounted fv to pv. | doc-5 | 0 | [brief](briefs/framer-unit-chk-present-value-annuity-instalment.md) |
| **Done** | Checked decisions: present_value.py annuity_pv, 1 probe (framer-unit-chk-present-value-annuity-pv) | annuity_pv at 10% matches the documented 3803.03975315 and 3072.28355285, and pays 1 per period by default. | doc-4 | 2 | [brief](briefs/framer-unit-chk-present-value-annuity-pv.md), [gate log](logs/framer-unit-chk-present-value-annuity-pv-gate.log) |
| **Done** | Checked decisions: present_value.py equiv_rate, 1 probe (framer-unit-chk-present-value-equiv-rate) | equiv_rate returns doc-3's converted rates, and its frequencies default to annual. | doc-3 | 3 | [brief](briefs/framer-unit-chk-present-value-equiv-rate.md), [gate log](logs/framer-unit-chk-present-value-equiv-rate-gate.log) |
| **Done** | Checked decisions: present_value.py fvaf, 1 probe (framer-unit-chk-present-value-fvaf) | fvaf(r=[0, 0.1], n=10) returns an array equal to the documented [10.0, 15.9374246], held by assert. | doc-1 | 1 | [brief](briefs/framer-unit-chk-present-value-fvaf.md), [gate log](logs/framer-unit-chk-present-value-fvaf-gate.log) |
| **Unfinished** | Checked decisions: present_value.py npv, 3 probes (framer-unit-chk-present-value-npv) | npv gives the docstring's values for [-100, 150, -50, 75], and cf_freq=2 spaces flows half a year apart. | doc-2 | 0 | [brief](briefs/framer-unit-chk-present-value-npv.md) |
| **Done** | Checked decisions: present_value.py pvaf, 1 probe (framer-unit-chk-present-value-pvaf) | pvaf(r=0.1, n=10) is the documented 6.14456711 and the closed form (1-(1+r)^-n)/r. | doc-1 | 1 | [brief](briefs/framer-unit-chk-present-value-pvaf.md), [gate log](logs/framer-unit-chk-present-value-pvaf-gate.log) |
| **Unfinished** | Checked decisions: simple_bonds.py _bond_coupon_periods_0, 6 probes (framer-unit-chk-simple-bonds-bond-coupon-periods-0) | _bond_coupon_periods_0 returns the documented five tuple, counts coupons back from maturity, names an unknown daycount, and accrues 1.0 over a full 30/360 period. | doc-19 | 0 | [brief](briefs/framer-unit-chk-simple-bonds-bond-coupon-periods-0.md) |
| **Unfinished** | Checked decisions: simple_bonds.py bond_coupon_periods, 1 probe (framer-unit-chk-simple-bonds-bond-coupon-periods-2) | mat=[10.125, 2.375] semiannual gives float arrays n [21, 5], discounting [0.25, 0.75], accrual [0.75, 0.25]. | doc-20 | 0 | [brief](briefs/framer-unit-chk-simple-bonds-bond-coupon-periods-2.md) |
| **Done** | Checked decisions: simple_bonds.py bond_price, 1 probe (framer-unit-chk-simple-bonds-bond-price) | bond_price returns the docstring's 93.37373582 in years mode, and comp_freq and redeem move the price as the discounted cash flow formula says. | doc-11 | 2 | [brief](briefs/framer-unit-chk-simple-bonds-bond-price.md), [gate log](logs/framer-unit-chk-simple-bonds-bond-price-gate.log) |
| **Done** | Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu) | make_zero_price_fun returns a function whose zero prices match the docstring example, a flat 5 pct yield and Nelson Siegel rates. | doc-18 | 3 | [brief](briefs/framer-unit-chk-zero-curve-bond-price-make-zero-price-fu.md), [gate log](logs/framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-gate.log) |
| **Unfinished** | Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-2) | make_zero_price_fun turns par yields at coupon dates, par knots off zero with max_maturity, and zero knots into textbook zero prices. | doc-18 | 0 | [brief](briefs/framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-2.md) |
| **Done** | Checked decisions: zero_curve_bond_price.py zero_curve_bond_price_breakup, 2 probes (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr) | zero_curve_bond_price_breakup prices as discounted cash flows, as a dict by default and as a DataFrame on request. | doc-21 | 2 | [brief](briefs/framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr.md), [gate log](logs/framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-gate.log) |
| **Done** | Checked decisions: zero_curve_bond_price.py zero_curve_bond_price, 1 probe (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2) | zero_curve_bond_price with default cpn 0, mat 1, face 100 prices at 100 times the one year zero price, and a 10 year coupon bond equals its discounted cash flows. | doc-22 | 2 | [brief](briefs/framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2.md), [gate log](logs/framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2-gate.log) |
| **Unfinished** | Checked decisions: zero_curve_bond_price.py zero_to_par, 3 probes (framer-unit-chk-zero-curve-bond-price-zero-to-par-2) | zero_to_par turns zero prices into par yields freq(1 - P_n)/sum(P_1..P_n), and ignores zero_yields when prices are given. | doc-24 | 0 | [brief](briefs/framer-unit-chk-zero-curve-bond-price-zero-to-par-2.md) |
| **Done** | Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1) | [make_KRS()](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/make_KRS) indexes maturities 0.5 to 30 by 0.5 and holds one tent column per key rate, plus all and none. | char-5 | 1 | [brief](briefs/framer-unit-surv-key-rates-make-krs-1.md), [gate log](logs/framer-unit-surv-key-rates-make-krs-1-gate.log) |
| **Done** | Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37) | bracket_root brackets a root at 0.305 under a guess of 1 as [0.30, 0.31], so the 4 downward-search mutants fail. | char-10 | 1 | [brief](briefs/framer-unit-surv-no-scipy-workarounds-bracket-root-37.md), [gate log](logs/framer-unit-surv-no-scipy-workarounds-bracket-root-37-gate.log) |
| **Done** | Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12) | my_irr_0 starts at 0 with no bounds, warns by default, and refuses lower below -1. | char-12 | 2 | [brief](briefs/framer-unit-surv-no-scipy-workarounds-my-irr-0-12.md), [gate log](logs/framer-unit-surv-no-scipy-workarounds-my-irr-0-12-gate.log) |
| **Done** | Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4) | my_irr_0 starts at the midpoint of both bounds, or at the one bound given, and finds the root 0.8 of r - 0.8. | char-9 | 2 | [brief](briefs/framer-unit-surv-no-scipy-workarounds-my-irr-0-4.md), [gate log](logs/framer-unit-surv-no-scipy-workarounds-my-irr-0-4-gate.log) |
| **Done** | Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1) | no_scipy.warn warns once per name, so six calls over three names give 3 warnings. | char-4 | 1 | [brief](briefs/framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1.md), [gate log](logs/framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1-gate.log) |
| **Unfinished** | Survivors (characterization): simple_bonds.py bond_duration, 4 mutants (framer-unit-surv-simple-bonds-bond-duration-1) | bond_duration defaults (cpn 0, mat 1, yld 0, face 100) give the Macaulay duration a textbook calc gives. | char-11 | 0 | [brief](briefs/framer-unit-surv-simple-bonds-bond-duration-1.md) |
| **Done** | Survivors (characterization): simple_bonds.py bond_price, 4 mutants (framer-unit-surv-simple-bonds-bond-price-1) | bond_price keeps its defaults cpn=0, mat=1, yld=0, freq=2, each checked by leaving it out. | char-8 | 3 | [brief](briefs/framer-unit-surv-simple-bonds-bond-price-1.md), [gate log](logs/framer-unit-surv-simple-bonds-bond-price-1-gate.log) |
| **Done** | Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1) | left out, bond_price_breakup takes cpn=0, mat=1, yld=0 and freq=2, so all 4 default mutants at line 153 fail. | char-6 | 2 | [brief](briefs/framer-unit-surv-simple-bonds-bond-price-breakup-1.md), [gate log](logs/framer-unit-surv-simple-bonds-bond-price-breakup-1-gate.log) |
| **Done** | Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1) | the ACT/365 fallback counts actual days and warns with the exact line "Only 'simple' daycount (basically ACT/365) is available." | char-7 | 2 | [brief](briefs/framer-unit-surv-simple-bonds-make-simple-day-counter-1.md), [gate log](logs/framer-unit-surv-simple-bonds-make-simple-day-counter-1-gate.log) |

- **Capability: harness entry point (framer-cap-entry):** Merged at minute 6 of the build as `828d858`. Its test was seen failing on a change planted on purpose: harness/unit/run:2 added a layer that exits 1.
- **Capability: unit layer runner and pattern test (framer-cap-unit-runner):** Merged at minute 23 of the build as `56c33cb`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:74](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L74) changed (1+r)**n - 1 to (1+r)**(n-1) - 1.
- **Capability: e2e property runner and bond input generators (framer-cap-e2e-runner):** Merged at minute 16 of the build as `5262736`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:254](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L254) halved the coupon term.
- **Capability: component runner and day count mode fixture (framer-cap-component-runner):** Merged at minute 20 of the build as `ed3edc9`. Its test was seen failing on a change planted on purpose: [harness/component/conftest.py:24](../harness/component/conftest.py#L24) replaced the setattr swap with pass.
- **Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates (framer-unit-bond-edges):** Merged at minute 35 of the build as `5f65cde`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:68](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L68) set the ex-interest comparison to != 1. It found a real bug, pinned by `test_zero_yield_duration_is_cash_weighted_mean_time` as an expected failure.
- **Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values):** Seen failing when the start-of-period discount was dropped. Its zero present value tests for instalment and periods are expected failures that mark real library bugs. It found real bugs in [`annuity_instalment`](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/annuity_instalment) and [`annuity_periods`](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/annuity_periods), pinned by `test_zero_pv_needs_zero_instalment`, `test_zero_pv_needs_zero_periods` as expected failures.
- **Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values):** Merged at minute 36 of the build as `47e78ce`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:43](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L43) and [sut/bond_pricing/present_value.py:73](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L73) set np.seterr(invalid=None), as mutants pvaf_5 and fvaf_5 do.
- **E2E: price to yield round trip, years and date mode (framer-e2e-price-yield):** Merged at minute 45 of the build as `a443350`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:258](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L258) clean = dirty + accrued, the accrued-interest sign flipped. It found a real bug, pinned by `test_tiny_positive_yield_round_trips` as an expected failure.
- **E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips):** Merged at minute 43 of the build as `cff0970`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:175](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L175) changed log1p(rate/from_freq) to log1p(2*rate/from_freq), one direction of equiv_rate. It found a real bug, pinned by `test_annuity_periods_at_zero_rate_counts_the_terminal_payment` as an expected failure.
- **Component: no-scipy root finder my_irr, bracket_root and bisection (framer-component-noscipy-solver):** Merged at minute 31 of the build as `9882201`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/no_scipy_workarounds.py:94](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L94) flipped the sign test so bisection keeps the wrong half.
- **Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount):** Merged at minute 41 of the build as `0991064`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:520](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L520) divide by 360.0 in SimpleDayCount.year_fraction.
- **Checked decisions: present_value.py annuity_instalment_breakup, 1 probe (framer-unit-chk-present-value-annuity-instalment-breakup):** Merged at minute 59 of the build as `047f5be`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:615](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L615) changed the period_no default from 1 to 2, as mutmut_5 does. It found a real bug, pinned by `test_breakup_instalment_takes_fv_and_terminal_payment` as an expected failure.
- **Checked decisions: present_value.py annuity_rate, 3 probes (framer-unit-chk-present-value-annuity-rate):** Merged at minute 61 of the build as `ec9783f`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:601](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L601) fixed the bug by subtracting fv / (1 + r) ** n_periods, so the strict xfail passed and failed the run. It found a real bug, pinned by `test_annuity_rate_meets_desired_future_value` as an expected failure.
- **Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods):** Merged at minute 42 of the build as `e5bb8c4`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:147](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L147) changed if return_dataframe to if False.
- **Checked decisions: utils.py newton_wrapper, 2 probes (framer-unit-chk-utils-newton-wrapper):** Not finished by the build's stop. Its work in progress is kept on its own branch.
- **Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero):** Merged at minute 35 of the build as `741040c`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/zero_curve_bond_price.py:10](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L10) changed default freq=1 to freq=2.
- **Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par):** Merged at minute 35 of the build as `336cf78`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/zero_curve_bond_price.py:75](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L75) default freq=1 changed to freq=2 (the survivor).
- **Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration):** Merged at minute 53 of the build as `9de2f29`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:226](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L226) changed 1/cf_freq to 1*cf_freq. It found a real bug, pinned by `test_duration_accepts_cf_t_as_a_list` as an expected failure.
- **Fix: E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips-fix):** Merged at minute 74 of the build as `f03b21c`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:340](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L340) dropped the terminal_payment term in annuity_pv. It found a real bug, pinned by `test_irr_of_one_late_inflow_is_its_root_or_nan` as an expected failure.
- **Fix: E2E: price to yield round trip, years and date mode (framer-e2e-price-yield-fix):** Merged at minute 59 of the build as `b10ace2`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:421](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L421) the solver targets price * 1.001 instead of price.
- **Checked decisions: present_value.py annuity_fv, 1 probe (framer-unit-chk-present-value-annuity-fv):** Not finished by the build's stop. Its work in progress is kept on its own branch.
- **Checked decisions: present_value.py annuity_instalment, 5 probes (framer-unit-chk-present-value-annuity-instalment):** Not finished by the build's stop. Its work in progress is kept on its own branch.
- **Checked decisions: present_value.py annuity_pv, 1 probe (framer-unit-chk-present-value-annuity-pv):** Merged at minute 60 of the build as `fb98fec`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:299](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L299) default instalment=1 changed to 2.
- **Checked decisions: present_value.py equiv_rate, 1 probe (framer-unit-chk-present-value-equiv-rate):** Merged at minute 46 of the build as `1ce20d5`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:141](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L141) set default to_freq=1 to to_freq=2.
- **Checked decisions: present_value.py fvaf, 1 probe (framer-unit-chk-present-value-fvaf):** Merged at minute 51 of the build as `3c003e7`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:72](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L72) added return None at the top of fvaf.
- **Checked decisions: present_value.py npv, 3 probes (framer-unit-chk-present-value-npv):** Not finished by the build's stop. Its work in progress is kept on its own branch.
- **Checked decisions: present_value.py pvaf, 1 probe (framer-unit-chk-present-value-pvaf):** Merged at minute 46 of the build as `4bfef4a`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/present_value.py:40](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L40) return None at the top of pvaf.
- **Checked decisions: simple_bonds.py _bond_coupon_periods_0, 6 probes (framer-unit-chk-simple-bonds-bond-coupon-periods-0):** Not finished by the build's stop. Its work in progress is kept on its own branch.
- **Checked decisions: simple_bonds.py bond_coupon_periods, 1 probe (framer-unit-chk-simple-bonds-bond-coupon-periods-2):** Not finished by the build's stop. Its work in progress is kept on its own branch.
- **Checked decisions: simple_bonds.py bond_price, 1 probe (framer-unit-chk-simple-bonds-bond-price):** Merged at minute 68 of the build as `59dc609`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:320](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L320) made bond_price return None.
- **Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu):** Merged at minute 46 of the build as `2c0e2b0`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/zero_curve_bond_price.py:235](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L235) changed min(t) != 0 to min(t) != 1.
- **Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-2):** Not finished by the build's stop. Its work in progress is kept on its own branch.
- **Checked decisions: zero_curve_bond_price.py zero_curve_bond_price_breakup, 2 probes (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr):** Merged at minute 72 of the build as `481559a`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/zero_curve_bond_price.py:365](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L365) returned the dict instead of dict_to_dataframe(result).
- **Checked decisions: zero_curve_bond_price.py zero_curve_bond_price, 1 probe (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2):** Merged at minute 52 of the build as `5a9cebc`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/zero_curve_bond_price.py:370](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L370) changed default cpn=0 to cpn=1.
- **Checked decisions: zero_curve_bond_price.py zero_to_par, 3 probes (framer-unit-chk-zero-curve-bond-price-zero-to-par-2):** Not finished by the build's stop. Its work in progress is kept on its own branch.
- **Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1):** Merged at minute 36 of the build as `7414356`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/key_rates.py:80](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/L80) krs_points[-1] to krs_points[+1].
- **Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37):** Merged at minute 51 of the build as `304af82`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/no_scipy_workarounds.py:76](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L76) set R = L - step.
- **Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12):** Merged at minute 67 of the build as `038f5e6`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/no_scipy_workarounds.py:38](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L38) set the default guess to 1.
- **Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4):** Merged at minute 42 of the build as `a7262dd`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/no_scipy_workarounds.py:32](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L32) changed (lower + upper) / 2 to (lower + upper) * 2.
- **Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1):** Merged at minute 37 of the build as `1f46371`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/no_scipy_workarounds.py:11](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L11) changed "not in" to "in".
- **Survivors (characterization): simple_bonds.py bond_duration, 4 mutants (framer-unit-surv-simple-bonds-bond-duration-1):** Not finished by the build's stop. Its work in progress is kept on its own branch.
- **Survivors (characterization): simple_bonds.py bond_price, 4 mutants (framer-unit-surv-simple-bonds-bond-price-1):** Merged at minute 65 of the build as `dcb36a2`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:270](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L270) changed the mat default 1 to 2.
- **Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1):** Merged at minute 46 of the build as `eceaf2f`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:153](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L153) set default freq=2 to freq=3.
- **Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1):** Merged at minute 73 of the build as `355d244`. Its test was seen failing on a change planted on purpose: [sut/bond_pricing/simple_bonds.py:527](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L527) prefixed the warning line with XX (mutant 15).

## Read queue

Tasks that merged on their checks alone and wait for the user to read them.

Of the merged beads, 22 went in on their checks alone, without waiting for the user, and the user has read 4 of them since. During the run the user says `read <id>` or `rework <id> <why>`.

| Status | Item | Merged at minute | Proves | Confirm |
|---|---|---|---|---|
| **Read** | Capability: harness entry point (framer-cap-entry) | 6 | This capability gives the tests one command, `harness/run`, that finds every test layer and reports a single pass or fail. | [brief](briefs/framer-cap-entry.md), [gate log](gate-log.md) |
| **Read** | Capability: component runner and day count mode fixture (framer-cap-component-runner) | 20 | This capability gives the tests a pytest runner for the component layer and a fixture, `simple_daycount`, that puts `simple_bonds` into its ACT/365 fallback mode. | [brief](briefs/framer-cap-component-runner.md), [gate log](gate-log.md) |
| **Read** | Capability: unit layer runner and pattern test (framer-cap-unit-runner) | 23 | This capability gives the unit tests a ready pytest runner, aimed at this tree's `sut/`, plus one pattern test to copy. | [brief](briefs/framer-cap-unit-runner.md), [gate log](gate-log.md) |
| **Read** | Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero) | 35 | a default call of par_yld_to_zero returns a dict of annual zeros that reprice each par bond to par. | [brief](briefs/framer-unit-chk-zero-curve-bond-price-par-yld-to-zero.md), [gate log](gate-log.md) |
| **Unread** | Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par) | 35 | zero_to_par with no freq gives annual par yields, so freq=1 is the default, and freq 2 yields convert right. | [brief](briefs/framer-unit-chk-zero-curve-bond-price-zero-to-par.md), [gate log](gate-log.md) |
| **Unread** | Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values) | 36 | pvaf, fvaf, npv and equiv_rate give their documented values and closed forms, and pvaf and fvaf at r=0 give n with no RuntimeWarning. | [brief](briefs/framer-unit-rate-values.md), [gate log](gate-log.md) |
| **Unread** | Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1) | 36 | [make_KRS()](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/make_KRS) indexes maturities 0.5 to 30 by 0.5 and holds one tent column per key rate, plus all and none. | [brief](briefs/framer-unit-surv-key-rates-make-krs-1.md), [gate log](gate-log.md) |
| **Unread** | Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1) | 37 | no_scipy.warn warns once per name, so six calls over three names give 3 warnings. | [brief](briefs/framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1.md), [gate log](gate-log.md) |
| **Unread** | Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount) | 41 | the default day count is ISDA 30/360 with doc-11's values, and the ACT/365 fallback accrues 8 times 105 days over 365 and warns. | [brief](briefs/framer-component-isda-daycount.md), [gate log](gate-log.md) |
| **Unread** | Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods) | 42 | bond_coupon_periods returns a DataFrame on request, keeps its 1 year semiannual defaults, and a named actual/365 daycount gives 72/365 x 2 and 110/365 x 2. | [brief](briefs/framer-unit-chk-simple-bonds-bond-coupon-periods.md), [gate log](gate-log.md) |
| **Unread** | Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4) | 42 | my_irr_0 starts at the midpoint of both bounds, or at the one bound given, and finds the root 0.8 of r - 0.8. | [brief](briefs/framer-unit-surv-no-scipy-workarounds-my-irr-0-4.md), [gate log](gate-log.md) |
| **Unread** | Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1) | 46 | left out, bond_price_breakup takes cpn=0, mat=1, yld=0 and freq=2, so all 4 default mutants at line 153 fail. | [brief](briefs/framer-unit-surv-simple-bonds-bond-price-breakup-1.md), [gate log](gate-log.md) |
| **Unread** | Checked decisions: present_value.py equiv_rate, 1 probe (framer-unit-chk-present-value-equiv-rate) | 46 | equiv_rate returns doc-3's converted rates, and its frequencies default to annual. | [brief](briefs/framer-unit-chk-present-value-equiv-rate.md), [gate log](gate-log.md) |
| **Unread** | Checked decisions: present_value.py pvaf, 1 probe (framer-unit-chk-present-value-pvaf) | 46 | pvaf(r=0.1, n=10) is the documented 6.14456711 and the closed form (1-(1+r)^-n)/r. | [brief](briefs/framer-unit-chk-present-value-pvaf.md), [gate log](gate-log.md) |
| **Unread** | Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu) | 46 | make_zero_price_fun returns a function whose zero prices match the docstring example, a flat 5 pct yield and Nelson Siegel rates. | [brief](briefs/framer-unit-chk-zero-curve-bond-price-make-zero-price-fu.md), [gate log](gate-log.md) |
| **Unread** | Checked decisions: present_value.py fvaf, 1 probe (framer-unit-chk-present-value-fvaf) | 51 | fvaf(r=[0, 0.1], n=10) returns an array equal to the documented [10.0, 15.9374246], held by assert. | [brief](briefs/framer-unit-chk-present-value-fvaf.md), [gate log](gate-log.md) |
| **Unread** | Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37) | 51 | bracket_root brackets a root at 0.305 under a guess of 1 as [0.30, 0.31], so the 4 downward-search mutants fail. | [brief](briefs/framer-unit-surv-no-scipy-workarounds-bracket-root-37.md), [gate log](gate-log.md) |
| **Unread** | Checked decisions: zero_curve_bond_price.py zero_curve_bond_price, 1 probe (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2) | 52 | zero_curve_bond_price with default cpn 0, mat 1, face 100 prices at 100 times the one year zero price, and a 10 year coupon bond equals its discounted cash flows. | [brief](briefs/framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2.md), [gate log](gate-log.md) |
| **Unread** | Checked decisions: present_value.py annuity_pv, 1 probe (framer-unit-chk-present-value-annuity-pv) | 60 | annuity_pv at 10% matches the documented 3803.03975315 and 3072.28355285, and pays 1 per period by default. | [brief](briefs/framer-unit-chk-present-value-annuity-pv.md), [gate log](gate-log.md) |
| **Unread** | Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12) | 67 | my_irr_0 starts at 0 with no bounds, warns by default, and refuses lower below -1. | [brief](briefs/framer-unit-surv-no-scipy-workarounds-my-irr-0-12.md), [gate log](gate-log.md) |
| **Unread** | Checked decisions: simple_bonds.py bond_price, 1 probe (framer-unit-chk-simple-bonds-bond-price) | 68 | bond_price returns the docstring's 93.37373582 in years mode, and comp_freq and redeem move the price as the discounted cash flow formula says. | [brief](briefs/framer-unit-chk-simple-bonds-bond-price.md), [gate log](gate-log.md) |
| **Unread** | Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1) | 73 | the ACT/365 fallback counts actual days and warns with the exact line "Only 'simple' daycount (basically ACT/365) is available." | [brief](briefs/framer-unit-surv-simple-bonds-make-simple-day-counter-1.md), [gate log](gate-log.md) |

- **Capability: harness entry point (framer-cap-entry):** Summary: This capability gives the tests one command, `harness/run`, that finds every test layer and reports a single pass or fail. A test never calls it directly. You add a file under `harness/<layer>/`, and `harness/run` finds that layer's `run` script. It runs the layers cheapest first (`unit`, `component`, `api`, `e2e`) and exits 0 only if all pass (`harness/run:69` for `--list`). It also sets variables like `HARNESS_RUN_ID` and `HARNESS_RESULTS`. It sources each capability's `env.sh` and waits on `ready.sh` before any layer starts. It writes `harness/results/summary.json` and logs. It tears down very little. It deletes `__pycache__/` under `sut/` and leaves the results directory ignored by git (`harness/.gitignore`). A break would look like the brief's example. A layer exits 1, and `harness/run` prints "harness: FAIL, 1 of 1 layers failed: unit." and exits 1 (`harness/run:273`, `harness/run:289`). A silent break would be exit 0 despite a failed layer.
- **Capability: component runner and day count mode fixture (framer-cap-component-runner):** Summary: This capability gives the tests a pytest runner for the component layer and a fixture, `simple_daycount`, that puts `simple_bonds` into its ACT/365 fallback mode. A test names `simple_daycount` as an argument and gets the module back. It can then check that `daycounters` holds only `simple` and that `no_isda` is True. It can also check accrued interest against ACT/365 ([`harness/component/test_pattern.py:29-30`](viewer/index.html#explore/code/harness/component/test_pattern.py/L29-L30)). The fixture builds a fallback day counter with [`_make_simple_day_counter()`](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/_make_simple_day_counter). It then swaps `daycounters`, `default_daycounter` and `no_isda` using monkeypatch ([`harness/component/conftest.py:24-25`](../harness/component/conftest.py#L24-L25)). Pytest puts the originals back at teardown. It never hides `isda_daycounters`. The `run` script is at `harness/component/run`. It exits 0 when no tests are collected. A break would be the swap line replaced with `pass`. The module would then stay in ISDA mode and the first pattern test would fail on its keys assertion. The second test, `test_isda_mode_is_back_after_the_fixture` (`test_pattern.py:44-45`), catches a restore that fails. It depends on running after the first test, in file order.
- **Capability: unit layer runner and pattern test (framer-cap-unit-runner):** Summary: This capability gives the unit tests a ready pytest runner, aimed at this tree's `sut/`, plus one pattern test to copy. **Use:** a test goes in `harness/unit/test_*.py` and imports `bond_pricing` directly. It can take the `rel` fixture (1e-8) for float comparisons ([`harness/unit/conftest.py:12-14`](../harness/unit/conftest.py#L12-L14)). It checks a documented value against a closed form computed in the test ([`harness/unit/test_pattern.py:25-26`](viewer/index.html#explore/code/harness/unit/test_pattern.py/L25-L26)). Known SUT bugs get a strict xfail marker (`harness/unit/run:9`). **Setup and teardown:** there is almost none, because the SUT is a pure library. The runner only puts this tree's `sut/` first on `PYTHONPATH` and runs pytest through devbox and uv (`harness/unit/run:15-16`). It writes JUnit to `$HARNESS_JUNIT`. Nothing needs tearing down. **A break looks like:** - If [`fvaf`](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/fvaf) breaks, `test_fvaf_ten_periods_at_ten_percent` fails with `13.57947691 == 15.9374246`. - If the path setup breaks, the tests fail on import. - If pytest collects no tests, exit 5 is mapped to a pass (`harness/unit/run:20`).
- **Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero):** Change planted to see it fail: [sut/bond_pricing/zero_curve_bond_price.py:10](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L10) changed default freq=1 to freq=2. Guesses the worker made: freq=1 means annual coupons and annual compounding, as the docstring says [claude].
- **Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par):** Change planted to see it fail: [sut/bond_pricing/zero_curve_bond_price.py:75](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L75) default freq=1 changed to freq=2 (the survivor). Guesses the worker made: par yield follows Hull's c = m(1-d)/A with zero prices as discount factors [claude].
- **Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values):** Change planted to see it fail: [sut/bond_pricing/present_value.py:43](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L43) and [sut/bond_pricing/present_value.py:73](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L73) set np.seterr(invalid=None), as mutants pvaf_5 and fvaf_5 do. Guesses the worker made: a warning at r=0 is a defect, since the docstring example prints only the array [claude], pvaf at r=0 is n, the limit of the annuity factor, which no doc states [claude].
- **Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1):** Change planted to see it fail: [sut/bond_pricing/key_rates.py:80](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/L80) krs_points[-1] to krs_points[+1]. Guesses the worker made: characterization only, the docstring gives no values [claude], linear interpolation flat past the end points matches what a key rate shift means [claude].
- **Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1):** Change planted to see it fail: [sut/bond_pricing/no_scipy_workarounds.py:11](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L11) changed "not in" to "in". Guesses the worker made: characterization only, no doc says warn should warn once per name [claude], an unknown name such as brentq warns with no extra text today, so mutant 4 dies by KeyError [claude].
- **Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount):** Change planted to see it fail: [sut/bond_pricing/simple_bonds.py:520](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L520) divide by 360.0 in SimpleDayCount.year_fraction. Guesses the worker made: the duration example at [simple_bonds.py:329](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L329) omits freq, so it runs at the default freq 2. doc-11 says freq 1, where the SUT gives 6.86879196 [claude], doc-12's stderr message is a UserWarning, checked with pytest.warns [claude].
- **Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods):** Change planted to see it fail: [sut/bond_pricing/simple_bonds.py:147](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L147) changed if return_dataframe to if False. Guesses the worker made: the user's "daycount simple" case maps to the key actual/365, since isda_daycounters has no 'simple' key and the module doc calls simple counting ACT/365 [claude].
- **Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4):** Change planted to see it fail: [sut/bond_pricing/no_scipy_workarounds.py:32](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L32) changed (lower + upper) / 2 to (lower + upper) * 2. Guesses the worker made: the root of r - 0.8 is 0.8 by algebra, so the expected value needs no SUT run [claude], each mutant was applied by hand and failed the unit layer, mutmut_4 by a TypeError on None [claude].
- **Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1):** Change planted to see it fail: [sut/bond_pricing/simple_bonds.py:153](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L153) set default freq=2 to freq=3. Guesses the worker made: the defaults are intended, as the signature shows them [claude], cpn, mat and freq mutants checked by hand too, logs framer-unit-surv-simple-bonds-bond-price-breakup-1-mut.log to .3.log.
- **Checked decisions: present_value.py equiv_rate, 1 probe (framer-unit-chk-present-value-equiv-rate):** Change planted to see it fail: [sut/bond_pricing/present_value.py:141](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L141) set default to_freq=1 to to_freq=2. Guesses the worker made: the signature's default of 1 means annual, as doc-3 and README say from_freq=1 is annual [claude].
- **Checked decisions: present_value.py pvaf, 1 probe (framer-unit-chk-present-value-pvaf):** Change planted to see it fail: [sut/bond_pricing/present_value.py:40](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L40) return None at the top of pvaf. Guesses the worker made: none.
- **Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu):** Change planted to see it fail: [sut/bond_pricing/zero_curve_bond_price.py:235](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L235) changed min(t) != 0 to min(t) != 1. Guesses the worker made: the docstring example's clean output means a knot at 0 warns nothing [claude], flat_curve at freq 1 compounds once a year, from "freq equals compounding frequency" [claude], Nelson Siegel rates are continuous, as the nelson_siegel_zero_rate docstring says [claude].
- **Checked decisions: present_value.py fvaf, 1 probe (framer-unit-chk-present-value-fvaf):** Change planted to see it fail: [sut/bond_pricing/present_value.py:72](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L72) added return None at the top of fvaf. Guesses the worker made: rounding to 8 places matches the docstring's 8 place rounding [claude].
- **Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37):** Change planted to see it fail: [sut/bond_pricing/no_scipy_workarounds.py:76](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L76) set R = L - step. Guesses the worker made: the expected bracket is the grid step around the root, from the 1% grid the code walks first [claude].
- **Checked decisions: zero_curve_bond_price.py zero_curve_bond_price, 1 probe (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2):** Change planted to see it fail: [sut/bond_pricing/zero_curve_bond_price.py:370](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L370) changed default cpn=0 to cpn=1. Guesses the worker made: with settle None and whole year maturity, accrued interest is 0, so clean equals the DCF price [claude].
- **Checked decisions: present_value.py annuity_pv, 1 probe (framer-unit-chk-present-value-annuity-pv):** Change planted to see it fail: [sut/bond_pricing/present_value.py:299](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L299) default instalment=1 changed to 2. Guesses the worker made: the documented value scales linearly with instalment, so pmt 1 gives 3803.03975315 / 500 [claude].
- **Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12):** Change planted to see it fail: [sut/bond_pricing/no_scipy_workarounds.py:38](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L38) set the default guess to 1. Guesses the worker made: all four mutants were checked by hand, each fails a test [claude].
- **Checked decisions: simple_bonds.py bond_price, 1 probe (framer-unit-chk-simple-bonds-bond-price):** Change planted to see it fail: [sut/bond_pricing/simple_bonds.py:320](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L320) made bond_price return None. Guesses the worker made: the yield is quoted at comp_freq and converted to the freq period rate, the usual convention [claude], the doc-11 date mode value is left out, since its daycount conflict is still open [claude].
- **Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1):** Change planted to see it fail: [sut/bond_pricing/simple_bonds.py:527](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L527) prefixed the warning line with XX (mutant 15). Guesses the worker made: the warning text is a characterization of today's code, no doc gives it [claude].

## Seen failing

Proof that each new test can fail when the code is wrong.

Each worker broke the code on purpose and watched its test fail, to show the test can catch a bug. 44 worker briefs record a planted break, one per brief: capability 4, test 40. A brief is written before the bead reaches the gate, so it counts beads that didn't merge too. The gate checked the break for each merged bead.

| Status | Item | Break | Red message | Confirm |
|---|---|---|---|---|
| **Red** | Capability: harness entry point (framer-cap-entry) | harness/unit/run:2 added a layer that exits 1 | `harness: FAIL, 1 of 1 layers failed: unit.` | [red log](logs/framer-cap-entry-red.2.log) |
| **Red** | Capability: unit layer runner and pattern test (framer-cap-unit-runner) | [sut/bond_pricing/present_value.py:74](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L74) changed (1+r)**n - 1 to (1+r)**(n-1) - 1 | `assert 13.57947691 == 15.9374246` | [red log](logs/framer-cap-unit-runner-red.3.log) |
| **Red** | Capability: e2e property runner and bond input generators (framer-cap-e2e-runner) | [sut/bond_pricing/simple_bonds.py:254](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L254) halved the coupon term | `np.float64(110.00000000000001), 120.0` | [red log](logs/framer-cap-e2e-runner-red.2.log) |
| **Red** | Capability: component runner and day count mode fixture (framer-cap-component-runner) | [harness/component/conftest.py:24](../harness/component/conftest.py#L24) replaced the setattr swap with pass | `AssertionError: assert {'actual/360'` | [red log](logs/framer-cap-component-runner-red.log) |
| **Red** | Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates (framer-unit-bond-edges) | [sut/bond_pricing/simple_bonds.py:68](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L68) set the ex-interest comparison to != 1 | `assert -8.0 == 0.0` | [red log](logs/framer-unit-bond-edges-red.2.log) |
| **Red** | Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values) | [sut/bond_pricing/present_value.py:442](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L442) dropped the immediate_start divide by (1+r) | `assert 120.99999999999994 == 110 ± 1.1e-06` | [red log](logs/framer-unit-annuity-values-red.2.log) |
| **Red** | Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values) | [sut/bond_pricing/present_value.py:43](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L43) and [sut/bond_pricing/present_value.py:73](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L73) set np.seterr(invalid=None), as mutants pvaf_5 and fvaf_5 do | `AssertionError: assert ['invalid val...ed in divide'] == []` | [red log](logs/framer-unit-rate-values-red.log) |
| **Red** | E2E: price to yield round trip, years and date mode (framer-e2e-price-yield) | [sut/bond_pricing/simple_bonds.py:258](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L258) clean = dirty + accrued, the accrued-interest sign flipped | `assert 0.096526` | [red log](logs/framer-e2e-price-yield-red.2.log) |
| **Red** | E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips) | [sut/bond_pricing/present_value.py:175](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L175) changed log1p(rate/from_freq) to log1p(2*rate/from_freq), one direction of equiv_rate | `FAILED test_cashflow_roundtrips.py::test_equiv_rate_there_and_back_returns_the_rate` | [red log](logs/framer-e2e-cashflow-roundtrips-red.2.log) |
| **Red** | Component: no-scipy root finder my_irr, bracket_root and bisection (framer-component-noscipy-solver) | [sut/bond_pricing/no_scipy_workarounds.py:94](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L94) flipped the sign test so bisection keeps the wrong half | `E       AssertionError` | [red log](logs/framer-component-noscipy-solver-red.2.log) |
| **Red** | Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount) | [sut/bond_pricing/simple_bonds.py:520](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L520) divide by 360.0 in SimpleDayCount.year_fraction | `assert 2.3333333333333335 == 2.3013698630136985` | [red log](logs/framer-component-isda-daycount-red.2.log) |
| **Red** | Checked decisions: present_value.py annuity_instalment_breakup, 1 probe (framer-unit-chk-present-value-annuity-instalment-breakup) | [sut/bond_pricing/present_value.py:615](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L615) changed the period_no default from 1 to 2, as mutmut_5 does | `assert 2 == 1` | [red log](logs/framer-unit-chk-present-value-annuity-instalment-breakup-red.2.log) |
| **Red** | Checked decisions: present_value.py annuity_rate, 3 probes (framer-unit-chk-present-value-annuity-rate) | [sut/bond_pricing/present_value.py:601](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L601) fixed the bug by subtracting fv / (1 + r) ** n_periods, so the strict xfail passed and failed the run | `[XPASS(strict)] doc-16 real bug: sut/bond_pricing/present_value.py:587 drops fv when it is given` | [red log](logs/framer-unit-chk-present-value-annuity-rate-red.2.log) |
| **Red** | Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods) | [sut/bond_pricing/simple_bonds.py:147](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L147) changed if return_dataframe to if False | `AssertionError: assert False` | [red log](logs/framer-unit-chk-simple-bonds-bond-coupon-periods-red.log) |
| **Red** | Checked decisions: utils.py newton_wrapper, 2 probes (framer-unit-chk-utils-newton-wrapper) | [sut/bond_pricing/utils.py:46](viewer/index.html#explore/code/sut/bond_pricing/utils.py/L46) pass None to my_irr in place of f, as mutmut_5 does | `TypeError: 'NoneType' object is not callable` | [red log](logs/framer-unit-chk-utils-newton-wrapper-red.3.log) |
| **Red** | Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero) | [sut/bond_pricing/zero_curve_bond_price.py:10](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L10) changed default freq=1 to freq=2 | `comparison failed. Mismatched elements: 3 / 3:` | [red log](logs/framer-unit-chk-zero-curve-bond-price-par-yld-to-zero-red.log) |
| **Red** | Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par) | [sut/bond_pricing/zero_curve_bond_price.py:75](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L75) default freq=1 changed to freq=2 (the survivor) | `assert [0.1052631578...1111111111112] == approx([0.052...56 ± 5.6e-10])` | [red log](logs/framer-unit-chk-zero-curve-bond-price-zero-to-par-red.log) |
| **Red** | Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration) | [sut/bond_pricing/present_value.py:226](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L226) changed 1/cf_freq to 1*cf_freq | `assert 2.956734847770761 == 1.456734847770761` | [red log](logs/framer-unit-chk-present-value-duration-red.log) |
| **Red** | Fix: E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips-fix) | [sut/bond_pricing/present_value.py:340](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L340) dropped the terminal_payment term in annuity_pv | `AssertionError: assert False` | [red log](logs/framer-e2e-cashflow-roundtrips-fix-red.3.log) |
| **Red** | Fix: E2E: price to yield round trip, years and date mode (framer-e2e-price-yield-fix) | [sut/bond_pricing/simple_bonds.py:421](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L421) the solver targets price * 1.001 instead of price | `AssertionError: ({'cpn': 0.0, 'mat': 0.25, 'freq': 1}, -0.005, -0.008970069865229607)` | [red log](logs/framer-e2e-price-yield-fix-red.3.log) |
| **Red** | Checked decisions: present_value.py annuity_fv, 1 probe (framer-unit-chk-present-value-annuity-fv) | [sut/bond_pricing/present_value.py:386](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L386) return None instead of tv[()] | `assert None == 31.77248169415656` | [red log](logs/framer-unit-chk-present-value-annuity-fv-red.log) |
| **Red** | Checked decisions: present_value.py annuity_instalment, 5 probes (framer-unit-chk-present-value-annuity-instalment) | [sut/bond_pricing/present_value.py:435](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L435) return 0.0 before the fv check | `Obtained: 0.0` | [red log](logs/framer-unit-chk-present-value-annuity-instalment-red.log) |
| **Red** | Checked decisions: present_value.py annuity_pv, 1 probe (framer-unit-chk-present-value-annuity-pv) | [sut/bond_pricing/present_value.py:299](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L299) default instalment=1 changed to 2 | `assert 15.212159012616732 == 7.6060795062999995` | [red log](logs/framer-unit-chk-present-value-annuity-pv-red.log) |
| **Red** | Checked decisions: present_value.py equiv_rate, 1 probe (framer-unit-chk-present-value-equiv-rate) | [sut/bond_pricing/present_value.py:141](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L141) set default to_freq=1 to to_freq=2 | `assert 0.1 == 0.1025` | [red log](logs/framer-unit-chk-present-value-equiv-rate-red.log) |
| **Red** | Checked decisions: present_value.py fvaf, 1 probe (framer-unit-chk-present-value-fvaf) | [sut/bond_pricing/present_value.py:72](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L72) added return None at the top of fvaf | `FAILED harness/unit/test_checked_present_value_fvaf.py::test_fvaf_returns_documented_array` | [red log](logs/framer-unit-chk-present-value-fvaf-red.2.log) |
| **Red** | Checked decisions: present_value.py npv, 3 probes (framer-unit-chk-present-value-npv) | [sut/bond_pricing/present_value.py:133](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L133) one_npv returns 0.0 | `FAILED harness/unit/test_checked_present_value_npv.py::test_npv_documented_end_of_period_value` | [red log](logs/framer-unit-chk-present-value-npv-red.log) |
| **Red** | Checked decisions: present_value.py pvaf, 1 probe (framer-unit-chk-present-value-pvaf) | [sut/bond_pricing/present_value.py:40](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L40) return None at the top of pvaf | `assert None is not None` | [red log](logs/framer-unit-chk-present-value-pvaf-red.log) |
| **Red** | Checked decisions: simple_bonds.py _bond_coupon_periods_0, 6 probes (framer-unit-chk-simple-bonds-bond-coupon-periods-0) | [sut/bond_pricing/simple_bonds.py:32](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L32) return 0 at the top of the function | `FAILED harness/unit/test_checked_simple_bonds_bond_coupon_periods_0.py::test_dated_example_gives_the_documented_five_tuple` | [red log](logs/framer-unit-chk-simple-bonds-bond-coupon-periods-0-red.2.log) |
| **Red** | Checked decisions: simple_bonds.py bond_coupon_periods, 1 probe (framer-unit-chk-simple-bonds-bond-coupon-periods-2) | [sut/bond_pricing/simple_bonds.py:137](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L137) set discounting_fraction to res[2, :], the accrual row | `Max absolute difference: 0.5` | [red log](logs/framer-unit-chk-simple-bonds-bond-coupon-periods-2-red.2.log) |
| **Red** | Checked decisions: simple_bonds.py bond_price, 1 probe (framer-unit-chk-simple-bonds-bond-price) | [sut/bond_pricing/simple_bonds.py:320](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L320) made bond_price return None | `assert None is not None` | [red log](logs/framer-unit-chk-simple-bonds-bond-price-red.2.log) |
| **Red** | Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu) | [sut/bond_pricing/zero_curve_bond_price.py:235](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L235) changed min(t) != 0 to min(t) != 1 | `AssertionError: assert ['A knot poin...recommended.'] == []` | [red log](logs/framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-red.log) |
| **Red** | Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-2) | [sut/bond_pricing/zero_curve_bond_price.py:245](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L245) made the par_at_coupon_dates branch never run | `AssertionError('No yield curve provided')` | [red log](logs/framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-2-red.2.log) |
| **Red** | Checked decisions: zero_curve_bond_price.py zero_curve_bond_price_breakup, 2 probes (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr) | [sut/bond_pricing/zero_curve_bond_price.py:365](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L365) returned the dict instead of dict_to_dataframe(result) | `AssertionError: assert False` | [red log](logs/framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-red.log) |
| **Red** | Checked decisions: zero_curve_bond_price.py zero_curve_bond_price, 1 probe (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2) | [sut/bond_pricing/zero_curve_bond_price.py:370](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L370) changed default cpn=0 to cpn=1 | `assert 182.4341649025257 == 90.0 ± 9.0e-08` | [red log](logs/framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2-red.log) |
| **Red** | Checked decisions: zero_curve_bond_price.py zero_to_par, 3 probes (framer-unit-chk-zero-curve-bond-price-zero-to-par-2) | [sut/bond_pricing/zero_curve_bond_price.py:119](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L119) return None at the top of the body | `AssertionError` | [red log](logs/framer-unit-chk-zero-curve-bond-price-zero-to-par-2-red.2.log) |
| **Red** | Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1) | [sut/bond_pricing/key_rates.py:80](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/L80) krs_points[-1] to krs_points[+1] | `ValueError: Length of values (60) does not match length of index (10)` | [red log](logs/framer-unit-surv-key-rates-make-krs-1-red.log) |
| **Red** | Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37) | [sut/bond_pricing/no_scipy_workarounds.py:76](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L76) set R = L - step | `assert 0.2899999999999999 == 0.31 ± 1.0e-09` | [red log](logs/framer-unit-surv-no-scipy-workarounds-bracket-root-37-red.log) |
| **Red** | Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12) | [sut/bond_pricing/no_scipy_workarounds.py:38](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L38) set the default guess to 1 | `assert 0.9500006103515625 == 0.05 ± 1.0e-05` | [red log](logs/framer-unit-surv-no-scipy-workarounds-my-irr-0-12-red.log) |
| **Red** | Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4) | [sut/bond_pricing/no_scipy_workarounds.py:32](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L32) changed (lower + upper) / 2 to (lower + upper) * 2 | `assert None is not None` | [red log](logs/framer-unit-surv-no-scipy-workarounds-my-irr-0-4-red.log) |
| **Red** | Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1) | [sut/bond_pricing/no_scipy_workarounds.py:11](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L11) changed "not in" to "in" | `assert 0 == 3` | [red log](logs/framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1-red.log) |
| **Red** | Survivors (characterization): simple_bonds.py bond_duration, 4 mutants (framer-unit-surv-simple-bonds-bond-duration-1) | [sut/bond_pricing/simple_bonds.py:327](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L327) set face default 100 to 101 | `assert 0.9759747173829307 == 0.9761904761904762` | [red log](logs/framer-unit-surv-simple-bonds-bond-duration-1-red.log) |
| **Red** | Survivors (characterization): simple_bonds.py bond_price, 4 mutants (framer-unit-surv-simple-bonds-bond-price-1) | [sut/bond_pricing/simple_bonds.py:270](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L270) changed the mat default 1 to 2 | `assert 120.0 == 110.0` | [red log](logs/framer-unit-surv-simple-bonds-bond-price-1-red.log) |
| **Red** | Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1) | [sut/bond_pricing/simple_bonds.py:153](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L153) set default freq=2 to freq=3 | `assert 90.63139874458727 == 90.70294784580499` | [red log](logs/framer-unit-surv-simple-bonds-bond-price-breakup-1-red.log) |
| **Red** | Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1) | [sut/bond_pricing/simple_bonds.py:527](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L527) prefixed the warning line with XX (mutant 15) | `assert "Only 'simple' daycount (basically ACT/365) is available." in ['Module isda_daycounters is not installed.', "XXOnly 'simple' daycount (basically ACT/365) is available.", 'To use other daycounts, install isda_daycounters from', 'https://github.com/miradulo/isda_daycounters']` | [red log](logs/framer-unit-surv-simple-bonds-make-simple-day-counter-1-red.2.log) |

- **Capability: harness entry point (framer-cap-entry):** It failed `unit` with the break in place.
- **Capability: unit layer runner and pattern test (framer-cap-unit-runner):** It failed [`test_fvaf_ten_periods_at_ten_percent`](viewer/index.html#explore/test/harness/unit/test_pattern.py::test_fvaf_ten_periods_at_ten_percent) with the break in place.
- **Capability: e2e property runner and bond input generators (framer-cap-e2e-runner):** It failed [`test_zero_yield_price_is_face_plus_coupons`](viewer/index.html#explore/test/harness/e2e/test_pattern.py::test_zero_yield_price_is_face_plus_coupons) with the break in place.
- **Capability: component runner and day count mode fixture (framer-cap-component-runner):** It failed [`test_fallback_mode_has_only_simple_and_accrues_act365`](viewer/index.html#explore/test/harness/component/test_pattern.py::test_fallback_mode_has_only_simple_and_accrues_act365) with the break in place.
- **Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates (framer-unit-bond-edges):** It failed [`test_coupon_date_settle_has_zero_accrued`](viewer/index.html#explore/test/harness/unit/test_bond_edges.py::test_coupon_date_settle_has_zero_accrued) with the break in place.
- **Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values):** It failed [`test_annuity_instalment_immediate_and_deferred_start`](viewer/index.html#explore/test/harness/unit/test_annuity_values.py::test_annuity_instalment_immediate_and_deferred_start) with the break in place.
- **Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values):** It failed [`test_pvaf_at_zero_rate_is_n_without_warning`](viewer/index.html#explore/test/harness/unit/test_rate_values.py::test_pvaf_at_zero_rate_is_n_without_warning) with the break in place.
- **E2E: price to yield round trip, years and date mode (framer-e2e-price-yield):** It failed `test_docstring_pair_round_trips` with the break in place.
- **E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips):** It failed [`test_equiv_rate_there_and_back_returns_the_rate`](viewer/index.html#explore/test/harness/e2e/test_cashflow_roundtrips.py::test_equiv_rate_there_and_back_returns_the_rate) with the break in place.
- **Component: no-scipy root finder my_irr, bracket_root and bisection (framer-component-noscipy-solver):** It failed [`test_bisection_stops_within_tolerance`](viewer/index.html#explore/test/harness/component/test_noscipy_solver.py::test_bisection_stops_within_tolerance) with the break in place.
- **Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount):** It failed [`test_simple_daycount_accrues_act_365_fixed`](viewer/index.html#explore/test/harness/component/test_isda_daycount.py::test_simple_daycount_accrues_act_365_fixed) with the break in place.
- **Checked decisions: present_value.py annuity_instalment_breakup, 1 probe (framer-unit-chk-present-value-annuity-instalment-breakup):** It failed [`test_breakup_default_period_is_the_first`](viewer/index.html#explore/test/harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py::test_breakup_default_period_is_the_first) with the break in place.
- **Checked decisions: present_value.py annuity_rate, 3 probes (framer-unit-chk-present-value-annuity-rate):** It failed [`test_annuity_rate_meets_desired_future_value`](viewer/index.html#explore/test/harness/unit/checked_present-value-annuity-rate/test_annuity_rate_fv.py::test_annuity_rate_meets_desired_future_value) with the break in place.
- **Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods):** It failed [`test_dataframe_form_holds_the_documented_dated_example`](viewer/index.html#explore/test/harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py::test_dataframe_form_holds_the_documented_dated_example) with the break in place.
- **Checked decisions: utils.py newton_wrapper, 2 probes (framer-unit-chk-utils-newton-wrapper):** It failed `test_without_scipy_falls_back_and_finds_the_root` with the break in place.
- **Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero):** It failed [`test_defaults_give_annual_zeros_as_a_dict`](viewer/index.html#explore/test/harness/unit/checked_zero-curve-bond-price-par-yld-to-zero/test_par_yld_to_zero_defaults.py::test_defaults_give_annual_zeros_as_a_dict) with the break in place.
- **Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par):** It failed [`test_default_freq_is_annual`](viewer/index.html#explore/test/harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py::test_default_freq_is_annual) with the break in place.
- **Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration):** It failed [`test_duration_semiannual_cash_flows_space_by_half_years`](viewer/index.html#explore/test/harness/unit/checked_present-value-duration/test_duration.py::test_duration_semiannual_cash_flows_space_by_half_years) with the break in place.
- **Fix: E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips-fix):** It failed `test_cashflow_roundtrips.py::test_annuity_functions_invert_each_other` with the break in place.
- **Fix: E2E: price to yield round trip, years and date mode (framer-e2e-price-yield-fix):** It failed [`test_yield_of_the_price_is_the_input_yield`](viewer/index.html#explore/test/harness/e2e/test_price_yield.py::test_yield_of_the_price_is_the_input_yield) with the break in place.
- **Checked decisions: present_value.py annuity_fv, 1 probe (framer-unit-chk-present-value-annuity-fv):** It failed `test_annuity_fv_defaults_are_unit_instalment_paid_in_arrears` with the break in place.
- **Checked decisions: present_value.py annuity_instalment, 5 probes (framer-unit-chk-present-value-annuity-instalment):** It failed `test_instalment_for_pv_and_fv_adds_discounted_fv` with the break in place.
- **Checked decisions: present_value.py annuity_pv, 1 probe (framer-unit-chk-present-value-annuity-pv):** It failed [`test_annuity_pv_default_instalment_is_one_per_period`](viewer/index.html#explore/test/harness/unit/test_checked_present_value_annuity_pv.py::test_annuity_pv_default_instalment_is_one_per_period) with the break in place.
- **Checked decisions: present_value.py equiv_rate, 1 probe (framer-unit-chk-present-value-equiv-rate):** It failed [`test_equiv_rate_defaults_are_annual`](viewer/index.html#explore/test/harness/unit/test_checked_present_value_equiv_rate.py::test_equiv_rate_defaults_are_annual) with the break in place.
- **Checked decisions: present_value.py fvaf, 1 probe (framer-unit-chk-present-value-fvaf):** It failed [`test_fvaf_returns_documented_array`](viewer/index.html#explore/test/harness/unit/test_checked_present_value_fvaf.py::test_fvaf_returns_documented_array) with the break in place.
- **Checked decisions: present_value.py npv, 3 probes (framer-unit-chk-present-value-npv):** It failed `test_npv_documented_end_of_period_value` with the break in place.
- **Checked decisions: present_value.py pvaf, 1 probe (framer-unit-chk-present-value-pvaf):** It failed [`test_pvaf_ten_periods_at_ten_percent`](viewer/index.html#explore/test/harness/unit/test_rate_values.py::test_pvaf_ten_periods_at_ten_percent) with the break in place.
- **Checked decisions: simple_bonds.py _bond_coupon_periods_0, 6 probes (framer-unit-chk-simple-bonds-bond-coupon-periods-0):** It failed `test_dated_example_gives_the_documented_five_tuple` with the break in place.
- **Checked decisions: simple_bonds.py bond_coupon_periods, 1 probe (framer-unit-chk-simple-bonds-bond-coupon-periods-2):** It failed `test_array_maturities_give_per_bond_fractions` with the break in place.
- **Checked decisions: simple_bonds.py bond_price, 1 probe (framer-unit-chk-simple-bonds-bond-price):** It failed [`test_docstring_years_mode_example`](viewer/index.html#explore/test/harness/unit/test_checked_simple_bonds_bond_price.py::test_docstring_years_mode_example) with the break in place.
- **Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu):** It failed [`test_par_at_knots_gives_the_docstring_zero_prices`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py::test_par_at_knots_gives_the_docstring_zero_prices) with the break in place.
- **Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-2):** It failed `test_par_at_coupon_dates_bootstrap_to_zero_prices` with the break in place.
- **Checked decisions: zero_curve_bond_price.py zero_curve_bond_price_breakup, 2 probes (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr):** It failed [`test_return_dataframe_gives_the_same_prices`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr.py::test_return_dataframe_gives_the_same_prices) with the break in place.
- **Checked decisions: zero_curve_bond_price.py zero_curve_bond_price, 1 probe (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2):** It failed [`test_defaults_price_a_one_year_zero_coupon_bond`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py::test_defaults_price_a_one_year_zero_coupon_bond) with the break in place.
- **Checked decisions: zero_curve_bond_price.py zero_to_par, 3 probes (framer-unit-chk-zero-curve-bond-price-zero-to-par-2):** It failed `test_zero_prices_give_par_yields_and_ignore_yields` with the break in place.
- **Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1):** It failed [`test_make_krs_default_table`](viewer/index.html#explore/test/harness/unit/test_survivor_key_rates_make_krs_1.py::test_make_krs_default_table) with the break in place.
- **Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37):** It failed [`test_root_below_guess_gets_one_percent_bracket`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_bracket_root_37.py::test_root_below_guess_gets_one_percent_bracket) with the break in place.
- **Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12):** It failed [`test_no_bounds_starts_at_zero_and_finds_nearest_root`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py::test_no_bounds_starts_at_zero_and_finds_nearest_root) with the break in place.
- **Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4):** It failed [`test_midpoint_guess_inside_both_bounds_finds_root`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py::test_midpoint_guess_inside_both_bounds_finds_root) with the break in place.
- **Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1):** It failed [`test_warn_once_per_name_across_names`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_no_scipy_warn_1.py::test_warn_once_per_name_across_names) with the break in place.
- **Survivors (characterization): simple_bonds.py bond_duration, 4 mutants (framer-unit-surv-simple-bonds-bond-duration-1):** It failed `test_default_face_sets_redemption_ratio` with the break in place.
- **Survivors (characterization): simple_bonds.py bond_price, 4 mutants (framer-unit-surv-simple-bonds-bond-price-1):** It failed [`test_default_coupon_and_maturity_are_zero_and_one_year`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_bond_price_1.py::test_default_coupon_and_maturity_are_zero_and_one_year) with the break in place.
- **Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1):** It failed [`test_defaults_give_one_year_zero_coupon_semiannual`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py::test_defaults_give_one_year_zero_coupon_semiannual) with the break in place.
- **Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1):** It failed [`test_simple_day_counter_warns_only_simple_is_available`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py::test_simple_day_counter_warns_only_simple_is_available) with the break in place.

## Tests, key lines

The lines in each new test that do the checking.

**List the present layers.** The list option prints the present layers and exits cleanly. [run:69-69](../harness/run#L69-L69)

```text
--list) present; exit 0 ;;
```

**Fail summary.** A failed layer prints the failure summary and the run exits nonzero. [run:289-289](../harness/run#L289-L289)

```text
echo "harness: FAIL, ${#failed[@]} of ${#rows[@]} layers failed: ${failed[*]}. Results in harness/results/summary.json"
```

**Runner accepts no tests.** The runner counts a run that collects no tests as a pass, so an empty layer does not fail the whole run. [run:19-19](../harness/e2e/run#L19-L19)

```text
[[ $rc -eq 5 ]] && rc=0
```

**Zero yield price.** At a zero yield, a bond's price must equal face plus its coupons. Halving the coupon term made it fail with np.float64(110.00000000000001), 120.0. [test_pattern.py:36-36](viewer/index.html#explore/code/harness/e2e/test_pattern.py/L36)

```python
assert math.isclose(bond_price(**bond), expected, rel_tol=1e-9, abs_tol=1e-9)
```

**Generators reach the edges.** The input generators are checked to reach a zero yield and monthly coupons. [test_pattern.py:45-46](viewer/index.html#explore/code/harness/e2e/test_pattern.py/L45-L46)

```python
assert find(rate(), lambda r: r == 0.0) == 0.0
assert find(years_bond(), lambda b: b["freq"] == 12)["freq"] == 12
```

**Fvaf closed form.** The test checks the future value of an annuity against its closed form. Changing the exponent made it fail with assert 13.57947691 == 15.9374246. [test_pattern.py:25-26](viewer/index.html#explore/code/harness/unit/test_pattern.py/L25-L26)

```python
assert round(got, 8) == 15.9374246
assert got == pytest.approx(future_annuity_factor(0.1, 10), rel=rel)
```

**Fallback day count mode.** In the simple mode the test expects one registered day count. Removing the swap made it fail with AssertionError: assert {'actual/360'. [test_pattern.py:29-30](viewer/index.html#explore/code/harness/component/test_pattern.py/L29-L30)

```python
assert set(simple_daycount.daycounters) == {"simple"}
assert simple_daycount.no_isda is True
```

## Shared setups

Setup code the tests share, such as builders for test data.

Tests take their setup from 1 shared setup under harness/support/.

| Status | Setup | Provides | Confirm |
|---|---|---|---|
| **Done** | Capability: e2e property runner and bond input generators (framer-cap-e2e-runner) | `rate`, `years_bond`, `dated_bond`, `cash_flows`, `annuity` | [__init__.py:16](../harness/support/generators/__init__.py#L16) |

- **Capability: e2e property runner and bond input generators (framer-cap-e2e-runner):** Hypothesis strategies for valid bond_pricing inputs.

## Coverage gain

How much more of the project's code runs and is checked with the new tests than without them.

The harness adds 84 lines, +17.1 points: 76.1% before, 93.3% after.

| Status | Run | Lines | Percent | Confirm |
|---|---|---|---|---|
| **Done** | Before: the project's own tests | 373 of 490 | 76.1% | [gain.md](gain.md) |
| **Done** | Harness alone | 416 of 490 | 84.9% | [gain.md](gain.md) |
| **Done** | After: both | 457 of 490 | 93.3% | [gain.md](gain.md) |
| **Found** | Gain | +84 lines | +17.1 points | [gain.md](gain.md) |

- **Before: the project's own tests:** Lines some test runs, out of all the project's code lines.
- **Harness alone:** Lines some test runs, out of all the project's code lines.
- **After: both:** Lines some test runs, out of all the project's code lines.
- **Gain:** By module: [`present_value.py`](viewer/index.html#explore/file/present_value.py) +2, [`simple_bonds.py`](viewer/index.html#explore/file/simple_bonds.py) +14, [`utils.py`](viewer/index.html#explore/file/utils.py) +2, [`zero_curve_bond_price.py`](viewer/index.html#explore/file/zero_curve_bond_price.py) +1, other files +65.

### Per risk module

| Status | Module | Before | Harness alone | After | Gain |
|---|---|---|---|---|---|
| **Found** | [`present_value.py`](viewer/index.html#explore/file/present_value.py) | 113 of 118, 95.8% | 114, 96.6% | 115, 97.5% | +2 |
| **Found** | [`simple_bonds.py`](viewer/index.html#explore/file/simple_bonds.py) | 78 of 96, 81.2% | 90, 93.8% | 92, 95.8% | +14 |
| **Found** | [`utils.py`](viewer/index.html#explore/file/utils.py) | 22 of 27, 81.5% | 24, 88.9% | 24, 88.9% | +2 |
| **Found** | [`zero_curve_bond_price.py`](viewer/index.html#explore/file/zero_curve_bond_price.py) | 113 of 131, 86.3% | 89, 67.9% | 114, 87.0% | +1 |

- **`present_value.py`:** The harness alone runs 114 of its 118 lines.
- **`simple_bonds.py`:** The harness alone runs 90 of its 96 lines.
- **`utils.py`:** The harness alone runs 24 of its 27 lines.
- **`zero_curve_bond_price.py`:** The harness alone runs 89 of its 131 lines.

### Branches

Branches: 42.9% before, 78.6% after, +35.7 points.

| Status | Run | Branches | Percent | Confirm |
|---|---|---|---|---|
| **Done** | Before: the project's own tests | 54 of 126 | 42.9% | [gain.md](gain.md) |
| **Done** | Harness alone | 85 of 126 | 67.5% | [gain.md](gain.md) |
| **Done** | After: both | 99 of 126 | 78.6% | [gain.md](gain.md) |

- **Before: the project's own tests:** Branches some test takes, out of all of them. A branch is one way through an if or a loop.
- **Harness alone:** Branches some test takes, out of all of them. A branch is one way through an if or a loop.
- **After: both:** Branches some test takes, out of all of them. A branch is one way through an if or a loop.

### Mutation on the risk modules

Recon made 1990 mutants. All of them ran. Of the 1990 run, 60 are left out as equivalent or wording-only, so 1930 are scored. Over all 1930 scored mutants: before 1380 killed, 71.5%. After 1644 killed, 85.2%. Of them, 548 are meaningful mutants: before 349 killed, after 460.

| Status | Module | Mutants scored | Killed before | Killed after | Newly killed |
|---|---|---|---|---|---|
| **Found** | [`key_rates.py`](viewer/index.html#explore/file/key_rates.py) (often fixed) | 138 | 75, 54.3% | 105, 76.1% | +30 |
| **Found** | [`no_scipy_workarounds.py`](viewer/index.html#explore/file/no_scipy_workarounds.py) (often fixed) | 145 | 0, 0.0% | 120, 82.8% | +120 |
| **Found** | [`present_value.py`](viewer/index.html#explore/file/present_value.py) | 646 | 518, 80.2% | 571, 88.4% | +53 |
| **Found** | [`simple_bonds.py`](viewer/index.html#explore/file/simple_bonds.py) | 453 | 335, 74.0% | 380, 83.9% | +45 |
| **Found** | [`utils.py`](viewer/index.html#explore/file/utils.py) | 57 | 40, 70.2% | 46, 80.7% | +6 |
| **Found** | [`zero_curve_bond_price.py`](viewer/index.html#explore/file/zero_curve_bond_price.py) | 491 | 412, 83.9% | 422, 85.9% | +10 |
| **Found** | All | 1930 | 1380, 71.5% | 1644, 85.2% | +264 |

- **`key_rates.py` (often fixed):** Survivors, mutants no test caught, left: 33: behavior 33.
- **`no_scipy_workarounds.py` (often fixed):** Survivors, mutants no test caught, left: 25: behavior 25.
- **`present_value.py`:** Survivors, mutants no test caught, left: 67: behavior 67.
- **`simple_bonds.py`:** Survivors, mutants no test caught, left: 65: behavior 65.
- **`utils.py`:** Survivors, mutants no test caught, left: 10: behavior 10.
- **`zero_curve_bond_price.py`:** Survivors, mutants no test caught, left: 67: behavior 67.
- **All:** Every scored mutant, run both before and after.

## Why each test exists

Why each test was written, grouped by the stake it serves, a behavior the user said matters most.

Each test names its driver, the reason it was written. Counted once each, by the first reason listed, the 86 tests are: 38 stake, 22 survivor, 21 probe, 4 pick, 1 doc. [TRACE.md](../harness/TRACE.md)

| Status | Stake | Tests | Mutants killed | Reruns | Confirm |
|---|---|---|---|---|---|
| **Found** | [stake 4](viewer/index.html#explore/stake/stake-4) | 16 | 271 of 1397 run against them | 48/48 | [TRACE.md](../harness/TRACE.md#by-stake) |
| **Found** | [stake 3](viewer/index.html#explore/stake/stake-3) | 17 | 16 of 1541 run against them | 60/60 | [TRACE.md](../harness/TRACE.md#by-stake) |
| **Found** | no stake: probe | 21 | 32 of 1809 run against them | 63/63 | [TRACE.md](../harness/TRACE.md#by-stake) |
| **Found** | no stake: pick | 4 | 0 of 157 run against them | 12/12 | [TRACE.md](../harness/TRACE.md#by-stake) |
| **Found** | no stake: survivor | 22 | 209 of 2050 run against them | 69/69 | [TRACE.md](../harness/TRACE.md#by-stake) |
| **Found** | no stake: doc | 1 | 0 of 35 run against them | 3/3 | [TRACE.md](../harness/TRACE.md#by-stake) |
| **Found** | [stake 1](viewer/index.html#explore/stake/stake-1) | 5 | 0 of 509 run against them | 15/15 | [TRACE.md](../harness/TRACE.md#by-stake) |

- **stake 4:** Tests: [`test_isda_default_accrues_30_360_and_keeps_doc11_values`](viewer/index.html#explore/test/harness/component/test_isda_daycount.py::test_isda_default_accrues_30_360_and_keeps_doc11_values), [`test_simple_daycount_accrues_act_365_fixed`](viewer/index.html#explore/test/harness/component/test_isda_daycount.py::test_simple_daycount_accrues_act_365_fixed), [`test_simple_daycount_warns_isda_missing`](viewer/index.html#explore/test/harness/component/test_isda_daycount.py::test_simple_daycount_warns_isda_missing), [`test_my_irr_finds_the_doc17_root`](viewer/index.html#explore/test/harness/component/test_noscipy_solver.py::test_my_irr_finds_the_doc17_root), [`test_my_irr_returns_nan_with_no_root`](viewer/index.html#explore/test/harness/component/test_noscipy_solver.py::test_my_irr_returns_nan_with_no_root), [`test_my_irr_of_a_par_bond_zeroes_npv`](viewer/index.html#explore/test/harness/component/test_noscipy_solver.py::test_my_irr_of_a_par_bond_zeroes_npv), [`test_bracket_root_returns_a_sign_change`](viewer/index.html#explore/test/harness/component/test_noscipy_solver.py::test_bracket_root_returns_a_sign_change), [`test_bisection_stops_within_tolerance`](viewer/index.html#explore/test/harness/component/test_noscipy_solver.py::test_bisection_stops_within_tolerance), [`test_npv_at_irr_is_zero`](viewer/index.html#explore/test/harness/e2e/test_cashflow_roundtrips.py::test_npv_at_irr_is_zero), [`test_irr_of_one_late_inflow_is_its_root_or_nan`](viewer/index.html#explore/test/harness/e2e/test_cashflow_roundtrips.py::test_irr_of_one_late_inflow_is_its_root_or_nan), [`test_annuity_functions_invert_each_other`](viewer/index.html#explore/test/harness/e2e/test_cashflow_roundtrips.py::test_annuity_functions_invert_each_other), [`test_annuity_periods_at_zero_rate_counts_the_terminal_payment`](viewer/index.html#explore/test/harness/e2e/test_cashflow_roundtrips.py::test_annuity_periods_at_zero_rate_counts_the_terminal_payment), [`test_equiv_rate_there_and_back_returns_the_rate`](viewer/index.html#explore/test/harness/e2e/test_cashflow_roundtrips.py::test_equiv_rate_there_and_back_returns_the_rate), [`test_par_to_zero_and_back_returns_the_par_yields`](viewer/index.html#explore/test/harness/e2e/test_cashflow_roundtrips.py::test_par_to_zero_and_back_returns_the_par_yields), [`test_yield_of_the_price_is_the_input_yield`](viewer/index.html#explore/test/harness/e2e/test_price_yield.py::test_yield_of_the_price_is_the_input_yield), [`test_tiny_positive_yield_round_trips`](viewer/index.html#explore/test/harness/e2e/test_price_yield.py::test_tiny_positive_yield_round_trips).
- **stake 3:** Tests: [`test_fallback_mode_has_only_simple_and_accrues_act365`](viewer/index.html#explore/test/harness/component/test_pattern.py::test_fallback_mode_has_only_simple_and_accrues_act365), [`test_isda_mode_is_back_after_the_fixture`](viewer/index.html#explore/test/harness/component/test_pattern.py::test_isda_mode_is_back_after_the_fixture), [`test_every_drawn_bond_prices_to_a_finite_number`](viewer/index.html#explore/test/harness/e2e/test_pattern.py::test_every_drawn_bond_prices_to_a_finite_number), [`test_zero_yield_price_is_face_plus_coupons`](viewer/index.html#explore/test/harness/e2e/test_pattern.py::test_zero_yield_price_is_face_plus_coupons), [`test_generators_reach_the_stake_3_edges`](viewer/index.html#explore/test/harness/e2e/test_pattern.py::test_generators_reach_the_stake_3_edges), [`test_coupon_date_settle_has_zero_accrued`](viewer/index.html#explore/test/harness/unit/test_bond_edges.py::test_coupon_date_settle_has_zero_accrued), [`test_bond_yield_documented_example`](viewer/index.html#explore/test/harness/unit/test_bond_edges.py::test_bond_yield_documented_example), [`test_bond_yield_is_nan_when_solver_fails`](viewer/index.html#explore/test/harness/unit/test_bond_edges.py::test_bond_yield_is_nan_when_solver_fails), [`test_zero_yield_duration_is_cash_weighted_mean_time`](viewer/index.html#explore/test/harness/unit/test_bond_edges.py::test_zero_yield_duration_is_cash_weighted_mean_time), [`test_fvaf_ten_periods_at_ten_percent`](viewer/index.html#explore/test/harness/unit/test_pattern.py::test_fvaf_ten_periods_at_ten_percent), [`test_fvaf_at_zero_rate_is_n`](viewer/index.html#explore/test/harness/unit/test_pattern.py::test_fvaf_at_zero_rate_is_n), [`test_pvaf_ten_periods_at_ten_percent`](viewer/index.html#explore/test/harness/unit/test_rate_values.py::test_pvaf_ten_periods_at_ten_percent), [`test_pvaf_at_zero_rate_is_n_without_warning`](viewer/index.html#explore/test/harness/unit/test_rate_values.py::test_pvaf_at_zero_rate_is_n_without_warning), [`test_fvaf_at_zero_rate_is_n_without_warning`](viewer/index.html#explore/test/harness/unit/test_rate_values.py::test_fvaf_at_zero_rate_is_n_without_warning), [`test_npv_matches_docstring_and_discounting`](viewer/index.html#explore/test/harness/unit/test_rate_values.py::test_npv_matches_docstring_and_discounting), [`test_npv_cf_t_at_eight_percent`](viewer/index.html#explore/test/harness/unit/test_rate_values.py::test_npv_cf_t_at_eight_percent), [`test_equiv_rate_both_directions`](viewer/index.html#explore/test/harness/unit/test_rate_values.py::test_equiv_rate_both_directions).
- **no stake: probe:** Tests: [`test_breakup_period_six_is_the_documented_dict`](viewer/index.html#explore/test/harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py::test_breakup_period_six_is_the_documented_dict), [`test_duration_doc_example_is_macaulay`](viewer/index.html#explore/test/harness/unit/checked_present-value-duration/test_duration.py::test_duration_doc_example_is_macaulay), [`test_duration_uses_given_cash_flow_times`](viewer/index.html#explore/test/harness/unit/checked_present-value-duration/test_duration.py::test_duration_uses_given_cash_flow_times), [`test_duration_accepts_cf_t_as_a_list`](viewer/index.html#explore/test/harness/unit/checked_present-value-duration/test_duration.py::test_duration_accepts_cf_t_as_a_list), [`test_dataframe_form_holds_the_documented_dated_example`](viewer/index.html#explore/test/harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py::test_dataframe_form_holds_the_documented_dated_example), [`test_actual_365_daycount_counts_actual_days_over_365`](viewer/index.html#explore/test/harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py::test_actual_365_daycount_counts_actual_days_over_365), [`test_defaults_give_annual_zeros_as_a_dict`](viewer/index.html#explore/test/harness/unit/checked_zero-curve-bond-price-par-yld-to-zero/test_par_yld_to_zero_defaults.py::test_defaults_give_annual_zeros_as_a_dict), [`test_annuity_pv_documented_values`](viewer/index.html#explore/test/harness/unit/test_checked_present_value_annuity_pv.py::test_annuity_pv_documented_values), [`test_equiv_rate_annual_to_other_frequencies`](viewer/index.html#explore/test/harness/unit/test_checked_present_value_equiv_rate.py::test_equiv_rate_annual_to_other_frequencies), [`test_equiv_rate_other_frequencies_to_annual`](viewer/index.html#explore/test/harness/unit/test_checked_present_value_equiv_rate.py::test_equiv_rate_other_frequencies_to_annual), [`test_fvaf_returns_documented_array`](viewer/index.html#explore/test/harness/unit/test_checked_present_value_fvaf.py::test_fvaf_returns_documented_array), [`test_pvaf_ten_periods_at_ten_percent`](viewer/index.html#explore/test/harness/unit/test_rate_values.py::test_pvaf_ten_periods_at_ten_percent), [`test_docstring_years_mode_example`](viewer/index.html#explore/test/harness/unit/test_checked_simple_bonds_bond_price.py::test_docstring_years_mode_example), [`test_comp_freq_and_redeem_reach_the_price`](viewer/index.html#explore/test/harness/unit/test_checked_simple_bonds_bond_price.py::test_comp_freq_and_redeem_reach_the_price), [`test_par_at_knots_gives_the_docstring_zero_prices`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py::test_par_at_knots_gives_the_docstring_zero_prices), [`test_flat_curve_prices_at_annual_compounding`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py::test_flat_curve_prices_at_annual_compounding), [`test_nelson_siegel_prices_discount_at_the_ns_rate`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_make_zero_price_fu.py::test_nelson_siegel_prices_discount_at_the_ns_rate), [`test_defaults_price_a_one_year_zero_at_face`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr.py::test_defaults_price_a_one_year_zero_at_face), [`test_return_dataframe_gives_the_same_prices`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr.py::test_return_dataframe_gives_the_same_prices), [`test_defaults_price_a_one_year_zero_coupon_bond`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py::test_defaults_price_a_one_year_zero_coupon_bond), [`test_coupon_bond_on_flat_curve`](viewer/index.html#explore/test/harness/unit/test_checked_zero_curve_bond_price_zero_curve_bond_pr_2.py::test_coupon_bond_on_flat_curve).
- **no stake: pick:** Tests: [`test_breakup_instalment_takes_fv_and_terminal_payment`](viewer/index.html#explore/test/harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py::test_breakup_instalment_takes_fv_and_terminal_payment), [`test_zero_pv_needs_zero_instalment`](viewer/index.html#explore/test/harness/unit/test_annuity_values.py::test_zero_pv_needs_zero_instalment), [`test_zero_pv_needs_zero_periods`](viewer/index.html#explore/test/harness/unit/test_annuity_values.py::test_zero_pv_needs_zero_periods), [`test_coupon_dates_only_with_settle`](viewer/index.html#explore/test/harness/unit/test_bond_edges.py::test_coupon_dates_only_with_settle).
- **no stake: survivor:** Tests: [`test_breakup_default_period_is_the_first`](viewer/index.html#explore/test/harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py::test_breakup_default_period_is_the_first), [`test_duration_semiannual_cash_flows_space_by_half_years`](viewer/index.html#explore/test/harness/unit/checked_present-value-duration/test_duration.py::test_duration_semiannual_cash_flows_space_by_half_years), [`test_defaults_are_one_year_semiannual`](viewer/index.html#explore/test/harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py::test_defaults_are_one_year_semiannual), [`test_unvectorized_defaults_and_fractional_years`](viewer/index.html#explore/test/harness/unit/checked_simple-bonds-bond-coupon-periods/test_bond_coupon_periods.py::test_unvectorized_defaults_and_fractional_years), [`test_default_freq_is_annual`](viewer/index.html#explore/test/harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py::test_default_freq_is_annual), [`test_zero_yields_semiannual`](viewer/index.html#explore/test/harness/unit/checked_zero-curve-bond-price-zero-to-par/test_zero_to_par.py::test_zero_yields_semiannual), [`test_annuity_pv_default_instalment_is_one_per_period`](viewer/index.html#explore/test/harness/unit/test_checked_present_value_annuity_pv.py::test_annuity_pv_default_instalment_is_one_per_period), [`test_equiv_rate_defaults_are_annual`](viewer/index.html#explore/test/harness/unit/test_checked_present_value_equiv_rate.py::test_equiv_rate_defaults_are_annual), [`test_make_krs_default_table`](viewer/index.html#explore/test/harness/unit/test_survivor_key_rates_make_krs_1.py::test_make_krs_default_table), [`test_root_below_guess_gets_one_percent_bracket`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_bracket_root_37.py::test_root_below_guess_gets_one_percent_bracket), [`test_no_bounds_starts_at_zero_and_finds_nearest_root`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py::test_no_bounds_starts_at_zero_and_finds_nearest_root), [`test_lower_below_minus_one_is_refused_with_a_warning_by_default`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_12.py::test_lower_below_minus_one_is_refused_with_a_warning_by_default), [`test_midpoint_guess_inside_both_bounds_finds_root`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py::test_midpoint_guess_inside_both_bounds_finds_root), [`test_one_bound_alone_finds_root`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_my_irr_0_4.py::test_one_bound_alone_finds_root), [`test_warn_once_per_name_across_names`](viewer/index.html#explore/test/harness/unit/test_survivor_no_scipy_workarounds_no_scipy_warn_1.py::test_warn_once_per_name_across_names), [`test_default_coupon_and_maturity_are_zero_and_one_year`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_bond_price_1.py::test_default_coupon_and_maturity_are_zero_and_one_year), [`test_default_yield_is_zero`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py::test_default_yield_is_zero), [`test_default_frequency_is_semiannual`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_bond_price_1.py::test_default_frequency_is_semiannual), [`test_defaults_give_one_year_zero_coupon_semiannual`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py::test_defaults_give_one_year_zero_coupon_semiannual), [`test_default_yield_is_zero`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_bond_price_breakup_1.py::test_default_yield_is_zero), [`test_simple_day_count_is_actual_days_and_act365`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py::test_simple_day_count_is_actual_days_and_act365), [`test_simple_day_counter_warns_only_simple_is_available`](viewer/index.html#explore/test/harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py::test_simple_day_counter_warns_only_simple_is_available).
- **no stake: doc:** Tests: [`test_annuity_rate_meets_desired_future_value`](viewer/index.html#explore/test/harness/unit/checked_present-value-annuity-rate/test_annuity_rate_fv.py::test_annuity_rate_meets_desired_future_value).
- **stake 1:** Tests: [`test_annuity_pv_matches_excel_pv`](viewer/index.html#explore/test/harness/unit/test_annuity_values.py::test_annuity_pv_matches_excel_pv), [`test_annuity_instalment_immediate_and_deferred_start`](viewer/index.html#explore/test/harness/unit/test_annuity_values.py::test_annuity_instalment_immediate_and_deferred_start), [`test_perpetuity_rate`](viewer/index.html#explore/test/harness/unit/test_annuity_values.py::test_perpetuity_rate), [`test_annuity_fv_ignores_immediate_start`](viewer/index.html#explore/test/harness/unit/test_annuity_values.py::test_annuity_fv_ignores_immediate_start), [`test_annuity_periods`](viewer/index.html#explore/test/harness/unit/test_annuity_values.py::test_annuity_periods).

## Gaps and skips

What the build left out or didn't finish, and why.

1 beads left out of the plan: unit 1.
9 not finished by the build's stop.
Test runs 9 expected to fail, each recording a bug that fails until it's fixed.

| Status | Gap | Fact | Confirm |
|---|---|---|---|
| **Skipped** | Skipped: remaining checked-decision groups, key_rates and char-3 (framer-unit-skipped-rest) | left out of the plan | [plan.json](plan.json) |
| **Unfinished** | Checked decisions: utils.py newton_wrapper, 2 probes (framer-unit-chk-utils-newton-wrapper) | not finished by the build's stop | [beads](#beads) |
| **Unfinished** | Checked decisions: present_value.py annuity_fv, 1 probe (framer-unit-chk-present-value-annuity-fv) | not finished by the build's stop | [beads](#beads) |
| **Unfinished** | Checked decisions: present_value.py annuity_instalment, 5 probes (framer-unit-chk-present-value-annuity-instalment) | not finished by the build's stop | [beads](#beads) |
| **Unfinished** | Checked decisions: present_value.py npv, 3 probes (framer-unit-chk-present-value-npv) | not finished by the build's stop | [beads](#beads) |
| **Unfinished** | Checked decisions: simple_bonds.py _bond_coupon_periods_0, 6 probes (framer-unit-chk-simple-bonds-bond-coupon-periods-0) | not finished by the build's stop | [beads](#beads) |
| **Unfinished** | Checked decisions: simple_bonds.py bond_coupon_periods, 1 probe (framer-unit-chk-simple-bonds-bond-coupon-periods-2) | not finished by the build's stop | [beads](#beads) |
| **Unfinished** | Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-2) | not finished by the build's stop | [beads](#beads) |
| **Unfinished** | Checked decisions: zero_curve_bond_price.py zero_to_par, 3 probes (framer-unit-chk-zero-curve-bond-price-zero-to-par-2) | not finished by the build's stop | [beads](#beads) |
| **Unfinished** | Survivors (characterization): simple_bonds.py bond_duration, 4 mutants (framer-unit-surv-simple-bonds-bond-duration-1) | not finished by the build's stop | [beads](#beads) |

- **Skipped: remaining checked-decision groups, key_rates and char-3 (framer-unit-skipped-rest):** Twelve writer.py groups wait for the refill as workers free up: make_zero_price_fun (5 crash-only probes), equiv_rate, pvaf and fvaf probes, zero_curve_bond_price and its breakup, npv (3 probes), annuity_pv, annuity_fv, annuity_instalment (4 unreached probes), bond_price and nelson_siegel_zero_rate. key_rates.py at 54% line coverage has no planned bead. char-3, the AssertionError for an unknown daycount, has no intent pick and the stakes don't name it. [utils.dict_to_dataframe](viewer/index.html#explore/code/sut/bond_pricing/utils.py/dict_to_dataframe) has no doc passage, so a test would copy the code. The graph cap of 20 beads is why. With another hour, the refill takes these in writer.py's order, then a key_rates shift test.
- **Checked decisions: utils.py newton_wrapper, 2 probes (framer-unit-chk-utils-newton-wrapper):** Its brief, the worker's plan for it, says it proves: newton_wrapper returns the root when Newton converges, nan with a warning by default when it fails, and the root through the no-scipy fallback.
- **Checked decisions: present_value.py annuity_fv, 1 probe (framer-unit-chk-present-value-annuity-fv):** Its brief, the worker's plan for it, says it proves: annuity_fv returns the docstring example and, with defaults, the textbook FV of 1 per period in arrears.
- **Checked decisions: present_value.py annuity_instalment, 5 probes (framer-unit-chk-present-value-annuity-instalment):** Its brief, the worker's plan for it, says it proves: annuity_instalment pays doc-5's 110 and 121 for pv 210, the sinking fund payment for fv only, and adds discounted fv to pv.
- **Checked decisions: present_value.py npv, 3 probes (framer-unit-chk-present-value-npv):** Its brief, the worker's plan for it, says it proves: npv gives the docstring's values for [-100, 150, -50, 75], and cf_freq=2 spaces flows half a year apart.
- **Checked decisions: simple_bonds.py _bond_coupon_periods_0, 6 probes (framer-unit-chk-simple-bonds-bond-coupon-periods-0):** Its brief, the worker's plan for it, says it proves: _bond_coupon_periods_0 returns the documented five tuple, counts coupons back from maturity, names an unknown daycount, and accrues 1.0 over a full 30/360 period.
- **Checked decisions: simple_bonds.py bond_coupon_periods, 1 probe (framer-unit-chk-simple-bonds-bond-coupon-periods-2):** Its brief, the worker's plan for it, says it proves: mat=[10.125, 2.375] semiannual gives float arrays n [21, 5], discounting [0.25, 0.75], accrual [0.75, 0.25].
- **Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu-2):** Its brief, the worker's plan for it, says it proves: make_zero_price_fun turns par yields at coupon dates, par knots off zero with max_maturity, and zero knots into textbook zero prices.
- **Checked decisions: zero_curve_bond_price.py zero_to_par, 3 probes (framer-unit-chk-zero-curve-bond-price-zero-to-par-2):** Its brief, the worker's plan for it, says it proves: zero_to_par turns zero prices into par yields freq(1 - P_n)/sum(P_1..P_n), and ignores zero_yields when prices are given.
- **Survivors (characterization): simple_bonds.py bond_duration, 4 mutants (framer-unit-surv-simple-bonds-bond-duration-1):** Its brief, the worker's plan for it, says it proves: bond_duration defaults (cpn 0, mat 1, yld 0, face 100) give the Macaulay duration a textbook calc gives.

Beads closed early, since other merges covered their code: not measured. Code decisions set aside with no test: 1. Distinct forced code changes a merged test's assert caught after its merge: 13.

| Status | Gap | Fact | Confirm |
|---|---|---|---|
| **Skipped** | `sut/bond_pricing/utils.py:dict_to_dataframe` | set aside, no doc says what the value should be | [writer-gaps.tsv](writer-gaps.tsv#L2) |

- **`sut/bond_pricing/utils.py:dict_to_dataframe`:** Not measured, with no test written for it: no doc passage: no docstring, entry or doc prose names it, so a test would take its expected value from the code.

## Reserve

Extra tasks held back for spare time.

Reserve beads are extra tasks held back, started only when time allows. Estimates are half the planner's guess and half this run's median, 13 min per merged test bead over 31. 11 reserve beads: merged 10, started, not finished 1.

| Status | Item | Rank | Estimate | Fact | Confirm |
|---|---|---|---|---|---|
| **Done** | Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12) | 1 | 12 min | merged | [queue](reserve.tsv) |
| **Done** | Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37) | 1 | 12 min | merged | [queue](reserve.tsv) |
| **Done** | Survivors (characterization): simple_bonds.py bond_price, 4 mutants (framer-unit-surv-simple-bonds-bond-price-1) | 1 | 12 min | merged | [queue](reserve.tsv) |
| **Done** | Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1) | 1 | 12 min | merged | [queue](reserve.tsv) |
| **Done** | Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1) | 1 | 12 min | merged | [queue](reserve.tsv) |
| **Done** | Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par) | 1 | 13 min | merged | [queue](reserve.tsv) |
| **Unfinished** | Survivors (characterization): simple_bonds.py bond_duration, 4 mutants (framer-unit-surv-simple-bonds-bond-duration-1) | 2 | 12 min | started, not finished | [queue](reserve.tsv) |
| **Done** | Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4) | 2 | 12 min | merged | [queue](reserve.tsv) |
| **Done** | Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1) | 2 | 12 min | merged | [queue](reserve.tsv) |
| **Done** | Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1) | 2 | 12 min | merged | [queue](reserve.tsv) |
| **Done** | Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration) | 2 | 13 min | merged | [queue](reserve.tsv) |

- **Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12):** Its state in the reserve list: merged.
- **Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37):** Its state in the reserve list: merged.
- **Survivors (characterization): simple_bonds.py bond_price, 4 mutants (framer-unit-surv-simple-bonds-bond-price-1):** Its state in the reserve list: merged.
- **Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1):** Its state in the reserve list: merged.
- **Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1):** Its state in the reserve list: merged.
- **Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par):** Its state in the reserve list: merged.
- **Survivors (characterization): simple_bonds.py bond_duration, 4 mutants (framer-unit-surv-simple-bonds-bond-duration-1):** Its state in the reserve list: started.
- **Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4):** Its state in the reserve list: merged.
- **Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1):** Its state in the reserve list: merged.
- **Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1):** Its state in the reserve list: merged.
- **Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration):** Its state in the reserve list: merged.

Each time the build started a reserve bead, as `reserve.log` holds it:

```text
pulled in Checked decisions: zero_curve_bond_price.py zero_to_par, survivors at T+25, estimate 12 min, 1 left
pulled in Checked decisions: present_value.py duration, 1 probe at T+26, estimate 12 min, 0 left
from untested bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_1: what `warn` decides at sut/bond_pricing/no_scipy_workarounds.py:11, 12, 14, with bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_2, bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_3, bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_4
from untested bond_pricing.key_rates.x_make_KRS__mutmut_1: what `make_KRS` decides at sut/bond_pricing/key_rates.py:61, 80, 81, with bond_pricing.key_rates.x_make_KRS__mutmut_8, bond_pricing.key_rates.x_make_KRS__mutmut_9, bond_pricing.key_rates.x_make_KRS__mutmut_10
pulled in Untested (characterization): no_scipy_workarounds.py warn, 4 mutants at T+26, estimate 10 min, 1 left
pulled in Untested (characterization): key_rates.py make_KRS, 4 mutants at T+27, estimate 10 min, 0 left
from survivor bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_1: what `bond_price_breakup` decides at sut/bond_pricing/simple_bonds.py:153, with bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_2, bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_3, bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_4
from survivor bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_1: what `_make_simple_day_counter` decides at sut/bond_pricing/simple_bonds.py:517, 527, with bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_15, bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_16, bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_17
pulled in Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants at T+30, estimate 10 min, 1 left
pulled in Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants at T+30, estimate 10 min, 0 left
from survivor bond_pricing.simple_bonds.x_bond_price__mutmut_1: what `bond_price` decides at sut/bond_pricing/simple_bonds.py:270, 271, with bond_pricing.simple_bonds.x_bond_price__mutmut_2, bond_pricing.simple_bonds.x_bond_price__mutmut_3, bond_pricing.simple_bonds.x_bond_price__mutmut_4
from untested bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_4: what `my_irr_0` decides at sut/bond_pricing/no_scipy_workarounds.py:31, 32, with bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_6, bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_7, bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_8
pulled in Survivors (characterization): simple_bonds.py bond_price, 4 mutants at T+32, estimate 10 min, 1 left
pulled in Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants at T+33, estimate 10 min, 0 left
from untested bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_37: what `bracket_root` decides at sut/bond_pricing/no_scipy_workarounds.py:75, 76, with bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_38, bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_40, bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_36
pulled in Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants at T+38, estimate 10 min, 1 left
pulled in Survivors (characterization): simple_bonds.py bond_duration, 4 mutants at T+38, estimate 10 min, 0 left
from survivor bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_12: what `my_irr_0` decides at sut/bond_pricing/no_scipy_workarounds.py:28, 38, 41, with bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_11, bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_1, bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_18
pulled in Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants at T+52, estimate 12 min, 0 left
```

## Merge timeline

When each task merged, in minutes from the start of the build.

Minutes count from the start of the build. The first merge landed at minute 6 and the last at minute 74. New work stopped at minute 75. 35 merged.

```mermaid
gantt
  %% Minutes after the build started. Each bar runs from the worker's commit to the merge.
  dateFormat m
  axisFormat min %M
  section Beads
  framer-cap-entry :5, 6
  framer-cap-e2e-runner :8, 16
  framer-cap-component-runner :19, 20
  framer-cap-unit-runner :21, 23
  framer-component-noscipy-solver :28, 31
  framer-unit-bond-edges :31, 35
  framer-unit-chk-zero-curve-bond-price-par-yld-to-zero :35, 35
  framer-unit-chk-zero-curve-bond-price-zero-to-par :34, 35
  framer-unit-rate-values :34, 36
  framer-unit-surv-key-rates-make-krs-1 :34, 36
  framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1 :34, 37
  framer-component-isda-daycount :40, 41
  framer-unit-chk-simple-bonds-bond-coupon-periods :40, 42
  framer-unit-surv-no-scipy-workarounds-my-irr-0-4 :40, 42
  framer-e2e-cashflow-roundtrips :27, 43
  framer-e2e-price-yield :40, 45
  framer-unit-chk-present-value-equiv-rate :43, 46
  framer-unit-chk-present-value-pvaf :43, 46
  framer-unit-chk-zero-curve-bond-price-make-zero-price-fu :44, 46
  framer-unit-surv-simple-bonds-bond-price-breakup-1 :43, 46
  framer-unit-annuity-values :31, 48
  framer-unit-chk-present-value-fvaf :49, 51
  framer-unit-surv-no-scipy-workarounds-bracket-root-37 :49, 51
  framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2 :49, 52
  framer-unit-chk-present-value-duration :34, 53
  framer-e2e-price-yield-fix :56, 59
  framer-unit-chk-present-value-annuity-instalment-breakup :58, 59
  framer-unit-chk-present-value-annuity-pv :56, 60
  framer-unit-chk-present-value-annuity-rate :61, 61
  framer-unit-surv-simple-bonds-bond-price-1 :40, 65
  framer-unit-surv-no-scipy-workarounds-my-irr-0-12 :63, 67
  framer-unit-chk-simple-bonds-bond-price :63, 68
  framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr :72, 72
  framer-unit-surv-simple-bonds-make-simple-day-counter-1 :71, 73
  framer-e2e-cashflow-roundtrips-fix :72, 74
```

| Status | Done at minute | Merged at minute | Item | Review | Merge |
|---|---|---|---|---|---|
| **Done** | 5 | 6 | Capability: harness entry point (framer-cap-entry) | checks alone, 533 lines | `828d858` |
| **Done** | 8 | 16 | Capability: e2e property runner and bond input generators (framer-cap-e2e-runner) | full, 54 s, 153 lines | `5262736` |
| **Done** | 19 | 20 | Capability: component runner and day count mode fixture (framer-cap-component-runner) | checks alone, 95 lines | `ed3edc9` |
| **Done** | 21 | 23 | Capability: unit layer runner and pattern test (framer-cap-unit-runner) | checks alone, 74 lines | `56c33cb` |
| **Done** | 28 | 31 | Component: no-scipy root finder my_irr, bracket_root and bisection (framer-component-noscipy-solver) | The user read its key lines, 122 s, 83 lines | `9882201` |
| **Done** | 31 | 35 | Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates (framer-unit-bond-edges) | The user read its key lines, 173 s, 88 lines | `5f65cde` |
| **Done** | 35 | 35 | Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero) | checks alone, 32 lines | `741040c` |
| **Done** | 34 | 35 | Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par) | checks alone, 42 lines | `336cf78` |
| **Done** | 34 | 36 | Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values) | checks alone, 121 lines | `47e78ce` |
| **Done** | 34 | 36 | Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1) | checks alone, 38 lines | `7414356` |
| **Done** | 34 | 37 | Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1) | checks alone, 26 lines | `1f46371` |
| **Done** | 40 | 41 | Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount) | checks alone, 58 lines | `0991064` |
| **Done** | 40 | 42 | Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods) | checks alone, 70 lines | `e5bb8c4` |
| **Done** | 40 | 42 | Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4) | checks alone, 36 lines | `a7262dd` |
| **Done** | 27 | 43 | E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips) | The user read its key lines, 160 s, 100 lines | `cff0970` |
| **Done** | 40 | 45 | E2E: price to yield round trip, years and date mode (framer-e2e-price-yield) | The user read its key lines, 222 s, 55 lines | `a443350` |
| **Done** | 43 | 46 | Checked decisions: present_value.py equiv_rate, 1 probe (framer-unit-chk-present-value-equiv-rate) | checks alone, 56 lines | `1ce20d5` |
| **Done** | 43 | 46 | Checked decisions: present_value.py pvaf, 1 probe (framer-unit-chk-present-value-pvaf) | checks alone, 24 lines | `4bfef4a` |
| **Done** | 44 | 46 | Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu) | checks alone, 72 lines | `2c0e2b0` |
| **Done** | 43 | 46 | Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1) | checks alone, 38 lines | `eceaf2f` |
| **Done** | 31 | 48 | Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values) | The user read its key lines, 46 s, 121 lines | `4d7e387` |
| **Done** | 49 | 51 | Checked decisions: present_value.py fvaf, 1 probe (framer-unit-chk-present-value-fvaf) | checks alone, 18 lines | `3c003e7` |
| **Done** | 49 | 51 | Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37) | checks alone, 17 lines | `304af82` |
| **Done** | 49 | 52 | Checked decisions: zero_curve_bond_price.py zero_curve_bond_price, 1 probe (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2) | checks alone, 39 lines | `5a9cebc` |
| **Done** | 34 | 53 | Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration) | The user read its key lines, 143 s, 67 lines | `9de2f29` |
| **Done** | 56 | 59 | Fix: E2E: price to yield round trip, years and date mode (framer-e2e-price-yield-fix) | The user read its key lines, 49 s, 10 lines | `b10ace2` |
| **Done** | 58 | 59 | Checked decisions: present_value.py annuity_instalment_breakup, 1 probe (framer-unit-chk-present-value-annuity-instalment-breakup) | The user read its key lines, 60 s, 65 lines | `047f5be` |
| **Done** | 56 | 60 | Checked decisions: present_value.py annuity_pv, 1 probe (framer-unit-chk-present-value-annuity-pv) | checks alone, 37 lines | `fb98fec` |
| **Done** | 61 | 61 | Checked decisions: present_value.py annuity_rate, 3 probes (framer-unit-chk-present-value-annuity-rate) | The user read its key lines, 64 s, 25 lines | `ec9783f` |
| **Done** | 40 | 65 | Survivors (characterization): simple_bonds.py bond_price, 4 mutants (framer-unit-surv-simple-bonds-bond-price-1) | The user read its key lines, 138 s, 48 lines | `dcb36a2` |
| **Done** | 63 | 67 | Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12) | checks alone, 37 lines | `038f5e6` |
| **Done** | 63 | 68 | Checked decisions: simple_bonds.py bond_price, 1 probe (framer-unit-chk-simple-bonds-bond-price) | checks alone, 40 lines | `59dc609` |
| **Done** | 72 | 72 | Checked decisions: zero_curve_bond_price.py zero_curve_bond_price_breakup, 2 probes (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr) | The user read its key lines, 55 s, 45 lines | `481559a` |
| **Done** | 71 | 73 | Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1) | checks alone, 45 lines | `355d244` |
| **Done** | 72 | 74 | Fix: E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips-fix) | The user read its key lines, 59 s, 18 lines | `f03b21c` |

- **Capability: harness entry point (framer-cap-entry):** Merged on its scripted checks, with no wait for the user.
- **Capability: e2e property runner and bond input generators (framer-cap-e2e-runner):** Merged after the user read it.
- **Capability: component runner and day count mode fixture (framer-cap-component-runner):** Merged on its scripted checks, with no wait for the user.
- **Capability: unit layer runner and pattern test (framer-cap-unit-runner):** Merged on its scripted checks, with no wait for the user.
- **Component: no-scipy root finder my_irr, bracket_root and bisection (framer-component-noscipy-solver):** Merged after the user read it.
- **Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates (framer-unit-bond-edges):** Merged after the user read it.
- **Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero):** Merged on its scripted checks, with no wait for the user.
- **Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par):** Merged on its scripted checks, with no wait for the user.
- **Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values):** Merged on its scripted checks, with no wait for the user.
- **Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1):** Merged on its scripted checks, with no wait for the user.
- **Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1):** Merged on its scripted checks, with no wait for the user.
- **Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount):** Merged on its scripted checks, with no wait for the user.
- **Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods):** Merged on its scripted checks, with no wait for the user.
- **Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4):** Merged on its scripted checks, with no wait for the user.
- **E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips):** Merged after the user read it.
- **E2E: price to yield round trip, years and date mode (framer-e2e-price-yield):** Merged after the user read it.
- **Checked decisions: present_value.py equiv_rate, 1 probe (framer-unit-chk-present-value-equiv-rate):** Merged on its scripted checks, with no wait for the user.
- **Checked decisions: present_value.py pvaf, 1 probe (framer-unit-chk-present-value-pvaf):** Merged on its scripted checks, with no wait for the user.
- **Checked decisions: zero_curve_bond_price.py make_zero_price_fun, 6 probes (framer-unit-chk-zero-curve-bond-price-make-zero-price-fu):** Merged on its scripted checks, with no wait for the user.
- **Survivors (characterization): simple_bonds.py bond_price_breakup, 4 mutants (framer-unit-surv-simple-bonds-bond-price-breakup-1):** Merged on its scripted checks, with no wait for the user.
- **Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values):** Merged after the user read it.
- **Checked decisions: present_value.py fvaf, 1 probe (framer-unit-chk-present-value-fvaf):** Merged on its scripted checks, with no wait for the user.
- **Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37):** Merged on its scripted checks, with no wait for the user.
- **Checked decisions: zero_curve_bond_price.py zero_curve_bond_price, 1 probe (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr-2):** Merged on its scripted checks, with no wait for the user.
- **Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration):** Merged after the user read it.
- **Fix: E2E: price to yield round trip, years and date mode (framer-e2e-price-yield-fix):** Merged after the user read it.
- **Checked decisions: present_value.py annuity_instalment_breakup, 1 probe (framer-unit-chk-present-value-annuity-instalment-breakup):** Merged after the user read it.
- **Checked decisions: present_value.py annuity_pv, 1 probe (framer-unit-chk-present-value-annuity-pv):** Merged on its scripted checks, with no wait for the user.
- **Checked decisions: present_value.py annuity_rate, 3 probes (framer-unit-chk-present-value-annuity-rate):** Merged after the user read it.
- **Survivors (characterization): simple_bonds.py bond_price, 4 mutants (framer-unit-surv-simple-bonds-bond-price-1):** Merged after the user read it.
- **Survivors (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-12):** Merged on its scripted checks, with no wait for the user.
- **Checked decisions: simple_bonds.py bond_price, 1 probe (framer-unit-chk-simple-bonds-bond-price):** Merged on its scripted checks, with no wait for the user.
- **Checked decisions: zero_curve_bond_price.py zero_curve_bond_price_breakup, 2 probes (framer-unit-chk-zero-curve-bond-price-zero-curve-bond-pr):** Merged after the user read it.
- **Survivors (characterization): simple_bonds.py _make_simple_day_counter, 4 mutants (framer-unit-surv-simple-bonds-make-simple-day-counter-1):** Merged on its scripted checks, with no wait for the user.
- **Fix: E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips-fix):** Merged after the user read it.

## Sources

The run's files behind this page.

| File | Holds |
|---|---|
| [plan.json](plan.json) | the plan: its tasks and which waits on which, as approved |
| [gate-log.md](gate-log.md) | every gate event: each merge's checks, and any read by the user |
| [reserve.tsv](reserve.tsv) | the reserve list, extra tasks done only if time allows |
| [gain.md](gain.md) | coverage and mutant scores before and after, written at the end |
| [facts.json](docs/facts.json) | every value in this doc, with its source |
| [TRACE.md](../harness/TRACE.md) | why each test exists, with its measures |

## Terms

- **SUT:** system under test: the project this run built tests for.
- **user:** the person who directed this run. They answered recon's questions, approved the plan and read merges when they chose.
- **recon:** the run's first look at the project, before any test is written: what it is, how it runs and where a bug would cost most.
- **harness:** the new tests this run built, under harness/, run by the one command harness/run.
- **test run:** one run of one test. A test with several input sets runs once per set, so it makes more than one test run.
- **bead:** one planned task in the build, usually one test or one piece of shared test code. Its id is in parentheses.
- **capability:** a bead that builds shared test machinery, like the test runner or a data builder, rather than a test.
- **worker:** one agent building one bead in its own copy of the code.
- **brief:** a worker's short plan for its bead: what the test proves, where its expected result comes from, and the break it planted.
- **merge:** adding one finished bead to the main branch, the shared copy every later bead builds on.
- **main:** the shared branch of the code that each finished bead merges into.
- **gate:** the scripted checks every bead passes before it merges.
- **checks alone:** merged once the gate's scripted checks passed, with no wait for the user. The user can read it later.
- **read by the user before merging:** held at the gate until the user read it, then merged.
- **read queue:** beads that merged on their checks alone and wait for the user to read them.
- **planted break:** a change a worker made to the code on purpose, to watch its new test fail and prove the test can catch a bug.
- **red:** failing. A red run shows a test fails when the code is wrong.
- **layer:** a group of tests by how they reach the code: unit, component, api or e2e, cheapest first.
- **unit:** a test that calls one function directly.
- **component:** a test that drives one part of the project through its own code, with real data.
- **e2e:** end to end: the top layer, the test closest to how people use the project. For a library, a test over its public functions.
- **property test:** a test that feeds many generated inputs to a function and checks a rule that must always hold.
- **coverage:** the share of the project's code lines or branches that some test runs.
- **branch:** one way through an if, a loop or a condition.
- **maturity:** how far the project's own tests go: none, thin, mature or unknown, from their coverage.
- **risk module:** a file where recon's risk review says a bug would cost most.
- **stake:** a behavior the user said matters most, by number, as stake 1.
- **mutant:** a copy of the code with one small planted change, to see whether a test notices.
- **killed:** said of a mutant some test failed on, so the tests notice that change.
- **survivor:** a mutant every test passed on, so no test notices that change.
- **meaningful:** said of a mutant that flips a comparison, a logic operator, a sign, a return or the arithmetic. A crash can't kill one the way it kills a value swapped for None, so these say most about the tests.
- **scored:** said of a mutant that ran and isn't left out as equivalent or wording-only. Every kill rate counts out of the scored mutants.
- **probe:** one forced change to a decision in the code, made to see whether a test notices.
- **decision:** a point where the code chooses: an if, a condition inside one, or what a function returns.
- **devbox:** a tool that installs the project's tools and libraries in a separate environment.
- **wording-only:** a mutant that changes only a message's wording, hidden by default.
- **equivalent:** a mutant that can't change behavior, so no test could kill it. Hidden by default.
- **entry:** one rule the project's docs or code imply, with an id like doc-4.
- **doc-:** an id like doc-4 for a rule the project's docs, help text or messages state.
- **char-:** an id like char-3 for a behavior no doc states, recorded as the code does it today.
- **inv-:** an id like inv-1 for a rule that must always hold, reasoned from the domain or from other entries.
- **characterization:** a test that pins what the code does today, with no doc saying it's right.
- **driver:** the reason a test was written, such as a stake or a rule from the docs.
- **pick:** a question recon put to the user, with a recommended answer. The user answers it, or it's decided by default.
- **intent pick:** a question to the user about what the code should do, asked before a test pins either side.
- **expected failure:** a test marked to fail today because it records a bug. It turns red when the bug is fixed.
- **strict xfail:** an expected failure that turns red if it ever passes, so a fixed bug gets noticed.
- **xfail:** the test framework's mark for an expected failure: a test that records a bug and fails until the bug is fixed.
- **reserve:** extra beads held back, started only when a worker is free and the time left fits.
- **minute:** minutes count from the start of the build, so minute 12 is twelve minutes in.
- **trace:** the record of why each test exists and what it catches, in TRACE.md.
- **[claude]:** a claim an agent made that no file backs.
- **Done:** status word: finished.
- **Found:** status word: a measured result.
- **Planned:** status word: in the plan, not started yet.
- **Pending:** status word: started or due, not done yet.
- **Unfinished:** status word: started, then not finished by the build's stop.
- **Skipped:** status word: left out on purpose, with the reason in its note.
- **Reserve:** status word: an extra bead held back for spare time.
- **Read:** status word: the user has read it.
- **Unread:** status word: waiting for the user to read it.
- **Red:** status word: a test seen failing on a planted break, as it should.
- **build's stop:** the minute after which no new bead merges and the run wraps up. A clock sets it, or the user moves it, as to stay inside a spending cap.
- **agent:** an AI model working on its own on one job, such as recon or one bead, with the tools that job allows.
- **points:** percentage points: the change between two percents, as 55.6% to 56.6% is about 1 point.
- **hypothesis:** a Python library for property tests: it makes many inputs and checks a rule holds for each.
