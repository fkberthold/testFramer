# Recon: bond_pricing

Recon is the run's first look at the project, before any test is written. The user is the person directing this run, and recon puts its open questions to them. In each table, Confirm links the file behind a row, and a dotted word shows its meaning on hover. Every term is also in Terms at the end.

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **Done** | Shape | library: Python package bond_pricing with a public function API, no server, no console script, no templates | [shape](recon/shape.md) |
| **Done** | Stand-up | yes, via uv pip install -e . in devbox venv (1s) | [standup](recon/standup.md) |
| **Passed** | Its own test suite | 29 tests: 29 passed | [tests](recon/tests.md) |
| **Risk** | Coverage | thin: 76.1% of lines (373 of 490), 87.6% in the riskiest files (326 of 372). Mature means at least 80% of lines and 70% in the riskiest files | [coverage](recon/coverage.md) |
| **Found** | Mutation | 1380 of 1930 scored mutants killed, 71.5%, 349 of 548 meaningful mutants | [mutation](recon/mutation.md) |
| **Found** | Doc and code conflicts | 2 conflicts in 42 entries: [`present_value.py`](viewer/index.html#explore/file/present_value.py) 1, [`simple_bonds.py`](viewer/index.html#explore/file/simple_bonds.py) 1 | [expectations](expectations.md) |
| **Picked** | User's picks | 15 picks: 5 answered, 0 waiting, 10 decided by default | [picks](picks.md) |
| **Stake** | Top stake | [stake 1](viewer/index.html#explore/stake/stake-1): Every pricing, yield, duration and annuity function has a test that checks its value against Excel's function or a standard closed form. [user] | [stakes](stakes.md) |
| **Pending** | Plan | 16 planned: capability 4, test 12, 15 merged, plus 10 reserve merged | [plan.json](plan.json) |

- **Shape:** What kind of program it is, which decides the top kind of test. For it, that's a property test over the public API contract.
- **Stand-up:** Stand-up means installing the project and starting it. Check that it's running: none. It runs no server.
- **Its own test suite:** The tests the project already had. Recon named no kinds.
- **Coverage:** How much of the code its own tests run. Least covered of the files it named: [`no_scipy_workarounds.py`](viewer/index.html#explore/file/no_scipy_workarounds.py) 12%, [`key_rates.py`](viewer/index.html#explore/file/key_rates.py) 54%.
- **Mutation:** A mutant is a copy of the code with one small planted change. A test kills it by failing, which shows the tests would catch that kind of bug. mutmut 3.8.1, no SUT config, so the python profile's candidate. Copy: logs/mutation/work with .venv (uv, pip install -e . plus mutmut, pytest). ran it over 6 files. Recon made 1990 mutants. All of them ran. Of the 1990 run, 60 are left out as equivalent or wording-only, so 1930 are scored. Recon's first count, in recon/mutation.md at 19:22, was 1380/1937 killed. The 7 mutants it held beyond the final count had no test kill them, and every page leaves them out.
- **Doc and code conflicts:** An entry is one rule the docs or the code imply, and a conflict is where recon saw them disagree before any test was written. The build's strict expected failures later found the code breaking 7 more rules. Entries by source: doc 26, char 12, inv 4.
- **User's picks:** A pick is a question recon put to the user, with a recommended answer. They took the recommended answer on 5 of the 5 they answered.
- **Top stake:** A stake is a behavior the user said matters most. They wrote 4 in stakes.md, and this is the first.
- **Plan:** A bead is one planned task, usually one test. Counted from the plan and the merges when this page was made. Reserve beads, extra tasks for spare time, are counted apart.

**Why it matters:** The package's own examples run 76.1% of its lines, but no test checks a value against Excel or a closed form, so the plan starts with input generators and round-trip checks of the pricing math.

## User's answers

Recon's questions to the user, with their answers and the case recon made for each.

A pick is a question recon put to the user, each with a recommended answer. There are 15 picks. The user answered 5 and took the recommended answer on 5 of them. 0 are waiting for them. 10 were decided by default, recon's choice, which they can change by saying so.

| Status | Question | Options | Recommended and picked | Based on | Confirm |
|---|---|---|---|---|---|
| **Picked** | When a user asks annuity_instalment_breakup to split a loan payment and also gives a future value or a balloon payment, should the payment include them? | doc, code, ask | recommended doc, picked doc. Excel's PPMT and IPMT split the same PMT that takes fv, so the breakup's instalment must equal annuity_instalment with the same pv, fv and terminal_payment. Ignoring them is a silent wrong number, which [stake 3](viewer/index.html#explore/stake/stake-3) forbids. Pin it as a strict xfail real bug., the user's answer | how clear the intent is: medium, a doc and code conflict | [picks.md:115](picks.md#L115) |
| **Picked** | When a user prices a bond, when should the result include the next and previous coupon dates? | doc, code, ask | recommended code, picked code. Line 190 reads as a typo for line 108, None if settle is None. Years mode has no calendar, so it has no coupon dates. Excel's COUPNCD and COUPPCD also need a settlement date. Assert dates when settle is given and None when it isn't., the user's answer | how clear the intent is: high for the code reading | [picks.md:132](picks.md#L132) |
| **Picked** | When a user asks for the duration of a bond at a zero yield, what should they get? | current, value, ask | recommended value, picked value. As yield goes to 0, Macaulay duration tends to the cash-weighted mean time, sum of t times cf over sum of cf, and modified equals Macaulay there. bond_price already works at 0 yield. Pin today's nan as a strict xfail real bug., the user's answer | how clear the intent is: low | [picks.md:149](picks.md#L149) |
| **Picked** | When a user asks for the instalment or the number of periods with a present value of zero, what should they get? | current, zero, ask | recommended zero, picked zero. Excel's PMT and NPER with pv 0 and fv 0 give 0: a loan of 0 needs no payment and no periods. pv or 1 treats a given 0 as missing. Pin today's values as strict xfail real bugs., the user's answer | how clear the intent is: low | [picks.md:166](picks.md#L166) |
| **Picked** | Which layers do we build in the 75 minutes, and how far? | e2e+unit, e2e+comp+unit | recommended e2e+comp+unit, picked e2e+comp+unit. Stake 4 asks that every decision path be checked, and the no-scipy solver at 12% and the ISDA day count switch are the biggest untested paths. ISDA date mode is in scope, so test 30/360 against ACT/365 fixed, Excel basis 3., the user's answer | 75 min to stop, no stand-up left, library so 1... | [picks.md:184](picks.md#L184) |
| **Default** | Which tool drives the top layer, a property test over the public API? | hypothesis, pytest | hypothesis [default] | python.md Property row, SUT has no property tool, 0.17 s... | [picks.md:61](picks.md#L61) |
| **Default** | Which tool runs component tests? | pytest | pytest [default] | python.md Candidates, 4 tests 0.16 s, no new packages (recon/tools.md) | [picks.md:70](picks.md#L70) |
| **Default** | Which tool runs unit tests? | pytest | pytest [default] | python.md Candidates, 12 tests 0.29 s, SUT has no runner... | [picks.md:79](picks.md#L79) |
| **Default** | Do tests share one SUT or get one each? | shared, per-worktree | shared [default] | library, no services and no state (recon/standup.md) | [picks.md:88](picks.md#L88) |
| **Default** | How do we measure coverage? | pytest-cov | pytest-cov [default] | trial 76.1% line, no SUT edit, no subprocesses (recon/coverage.md) | [picks.md:97](picks.md#L97) |
| **Default** | Plan top-down from risk, or from the gaps the suite leaves in the risk modules? | risk, gaps | risk [default] | MATURITY: thin, 29 tests ran, 76.1% line (373/490), risk modules... | [picks.md:106](picks.md#L106) |
| **Default** | What should `warn` in sut/bond_pricing/no_scipy_workarounds.py do? | current, char | char [default] | how clear the intent is: none | [picks.md:197](picks.md#L197) |
| **Default** | What should [`make_KRS`](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/make_KRS) in sut/bond_pricing/key_rates.py do? | current, char | char [default] | how clear the intent is: none | [picks.md:214](picks.md#L214) |
| **Default** | What should [`my_irr_0`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/my_irr_0) in sut/bond_pricing/no_scipy_workarounds.py do? | current, char | char [default] | how clear the intent is: none | [picks.md:231](picks.md#L231) |
| **Default** | What should [`bracket_root`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/bracket_root) in sut/bond_pricing/no_scipy_workarounds.py do? | current, char | char [default] | how clear the intent is: none | [picks.md:248](picks.md#L248) |

- **When a user asks annuity_instalment_breakup to split a loan payment and also gives a future value or a balloon payment, should the payment include them?:** Pick intent-doc-9. The user picked doc. Excel's PPMT and IPMT split the same PMT that takes fv, so the breakup's instalment must equal annuity_instalment with the same pv, fv and terminal_payment. Ignoring them is a silent wrong number, which stake 3 forbids. Pin it as a strict xfail real bug, the recommended answer.

  fv is a target value at the end. terminal_payment is a balloon paid at the end. "breakup" splits each payment into interest and principal.

  Doc: "If pv and fv are given, discounted value of fv is added to pv" ([sut/bond_pricing/present_value.py:629](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L629)), and terminal_payment is listed as a parameter. Code: `instalment = annuity_instalment(rate=rate, n_periods=n_periods, pv=pv, immediate_start=..., ...)` ([sut/bond_pricing/present_value.py:688](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L688)) passes only pv, so fv and terminal_payment have no effect. _(Stale: the code at [sut/bond_pricing/present_value.py:688](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L688) has changed since recon quoted it. The case for this answer needs a fresh look.)_

  How clear the intent is: medium. The docstring lists both parameters with meanings. The doctests only use pv.

  If doc: tests assert Instalment equals annuity_instalment with the same pv, fv and terminal_payment (766.67 in the probe). A user sees a payment that pays off the balloon. Risk: today's code fails these tests. If code: tests assert fv and terminal_payment are ignored (Instalment 576.19 for pv=1000, fv=500, terminal_payment=100). A user sees a payment that ignores the balloon. Risk: pins a silent wrong number. If ask: no test asserts fv or terminal_payment in the breakup until the user asks. A user sees no change. Risk: the silent wrong number stays untested.

  Evidence: ran `python -I probe.py breakup`: "'Instalment': np.float64(576.1904761904759)" and "instalment pv+fv+tp 766.6666666666662" (.framer/logs/docs/breakup.log)

  Recommended: doc. The parameters exist only to be used, and the docstring says what they do. Ignoring them gives a wrong number with no error, which the edge-case stake forbids.
- **When a user prices a bond, when should the result include the next and previous coupon dates?:** Pick intent-doc-10. The user picked code. Line 190 reads as a typo for line 108, None if settle is None. Years mode has no calendar, so it has no coupon dates. Excel's COUPNCD and COUPPCD also need a settlement date. Assert dates when settle is given and None when it isn't, the recommended answer.

  settle is the settlement date. settle None means maturity is given in years with no dates.

  Doc: "next_coupon: Next coupon date (only if settle is None)" ([sut/bond_pricing/simple_bonds.py:190](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L190)). Also "next_coupon: Next coupon date (None if settle is None)" ([simple_bonds.py:108](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L108)). Code: `next_coupon = None` and `prev_coupon = None` in the settle-None branch ([sut/bond_pricing/simple_bonds.py:65-66](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L65-L66)). Dates come back only when settle is given.

  How clear the intent is: high for the code reading. Two docstrings disagree, and the doctest at [simple_bonds.py:206](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L206) shows NaN coupons in years mode.

  If doc: tests assert coupon dates appear only in years mode. A user sees no dates when giving real dates. Risk: makes no sense, since years mode has no dates. If code: tests assert dates when settle is given and None when it is not, under keys NextCoupon and PreviousCoupon. A user sees today's output. Risk: low. If ask: no test asserts the coupon-date keys until the user asks. A user sees no change. Risk: low, the dates go untested.

  Evidence: ran `python -I probe.py keys`: "'NextCoupon': None, 'PreviousCoupon': None" for years mode and "'NextCoupon': Timestamp('2013-01-01 00:00:00')" for settle 2012-04-15 (.framer/logs/docs/keys.log)

  Recommended: code. The line at 190 reads as a typo for "None if settle is None", which line 108 says. Years mode has no calendar, so it can't have coupon dates.
- **When a user asks for the duration of a bond at a zero yield, what should they get?:** Pick intent-char-1. The user picked value. As yield goes to 0, Macaulay duration tends to the cash-weighted mean time, sum of t times cf over sum of cf, and modified equals Macaulay there. bond_price already works at 0 yield. Pin today's nan as a strict xfail real bug, the recommended answer.

  duration is the weighted average time of the cash flows. yld is the yield to maturity. nan means "not a number".

  Doc: none found. Searched README, CHANGELOG, the bond_duration docstring and the issues list. Code: `dur = (1+y)/y - ...` ([sut/bond_pricing/simple_bonds.py:403](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L403)) divides by the yield, so y=0 gives nan. _(Stale: the code at [sut/bond_pricing/simple_bonds.py:403](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L403) has changed since recon quoted it. The case for this answer needs a fresh look.)_

  How clear the intent is: low. User's stake says zero rates give a clear answer or a clear error, never a wrong number.

  If current: tests assert nan plus a RuntimeWarning. A user sees nan. Risk: nan flows on into sums silently. If value: tests assert the closed-form zero-yield duration (cash-weighted average time). A user sees a number. Risk: fails today. If ask: no test asserts duration at a zero yield until the user asks. A user sees nan as today. Risk: nan stays unpinned.

  Evidence: ran `python -I probe.py dur0`: "dur yld=0 nan" and "price yld=0 125.0" (.framer/logs/docs/dur0.log)

  Recommended: value. Zero-rate duration has a plain closed form, and the price works at zero. The stake asks for a clear answer.
- **When a user asks for the instalment or the number of periods with a present value of zero, what should they get?:** Pick intent-char-2. The user picked zero. Excel's PMT and NPER with pv 0 and fv 0 give 0: a loan of 0 needs no payment and no periods. pv or 1 treats a given 0 as missing. Pin today's values as strict xfail real bugs, the recommended answer.

  pv is the present value. `pv or 1` is Python for "use 1 when pv is 0 or missing".

  Doc: none found. Searched README and the annuity docstrings. Code: `pv = pv or 1` ([sut/bond_pricing/present_value.py:436](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L436)) turns pv=0 into pv=1.

  How clear the intent is: low. The default of 1 is meant for a missing pv. Zero hitting it looks accidental.

  If current: tests assert instalment 0.57619 for pv=0, rate 10%, 2 periods. A user sees a payment for a loan of 1. Risk: silent wrong number. If zero: tests assert instalment 0 and periods 0 for pv=0. A user sees 0. Risk: fails today. If ask: no test asserts pv=0 until the user asks. A user sees today's 0.576 payment. Risk: the silent wrong number stays untested.

  Evidence: ran `python -I probe.py pv0`: "instalment pv=0 0.5761904761904759" and "periods pv=0 0.010497308216578717" (.framer/logs/docs/pv0.log)

  Recommended: zero. A zero loan needs no payment. The stake forbids a wrong number on edge inputs.
- **Which layers do we build in the 75 minutes, and how far?:** Pick cut. The user picked e2e+comp+unit. Stake 4 asks that every decision path be checked, and the no-scipy solver at 12% and the ISDA day count switch are the biggest untested paths. ISDA date mode is in scope, so test 30/360 against ACT/365 fixed, Excel basis 3, the recommended answer.

  e2e here means property tests over the public functions (round trips such as price to yield and back), run with hypothesis. component means tests of one mode switch, such as the no-scipy fallback or ISDA against ACT/365 day counts. unit means value tests of one function against Excel or a closed form.

  If e2e+unit: the plan builds generators for bond inputs, then round-trip properties (price/yield, par/zero, NPV/IRR, rate conversion), then value tests of each pricing, yield, duration and annuity function. A user gains every stake but the fallback modes. Risk: the no-scipy solver (12% covered) and the day-count switch stay untested. If e2e+comp+unit: the same, plus 2 component beads, one for the no-scipy solver path and one for ISDA 30/360 against ACT/365. Risk: about 2 fewer value tests land by T+75.

  Evidence: 75 min to stop, no stand-up left, library so 1 capability (input generators) plus 1 mode-switch fixture. User's 4 stakes lines, holes no_scipy_workarounds 12%, key_rates 54% (recon/coverage.md, recon/surface.md, .framer/stakes.md)

  Recommended: e2e+comp+unit. User's last stake asks that every decision path be checked, and the two mode switches are the largest untested paths. Two component beads cost little next to the value tests.
- **Which tool drives the top layer, a property test over the public API?:** Pick tool-e2e, decided by default. The pricing math is pure and has invariants such as price to yield round trips. tool-property is the same question. The user can change it by saying so.
- **Which tool runs component tests?:** Pick tool-component, decided by default. The SUT has no runner, and pytest fits any Python SUT. The user can change it by saying so.
- **Which tool runs unit tests?:** Pick tool-unit, decided by default. The SUT has no runner, and pytest fits any Python SUT. The user can change it by saying so.
- **Do tests share one SUT or get one each?:** Pick isolation, decided by default. Each test imports the library in its own process and nothing persists. The user can change it by saying so.
- **How do we measure coverage?:** Pick coverage, decided by default. The SUT configures no coverage, and pytest-cov measures the doctest suite with no SUT edit. The user can change it by saying so.
- **Plan top-down from risk, or from the gaps the suite leaves in the risk modules?:** Pick strategy, decided by default. Thin, 29 tests ran, 76.1% line, risk modules 87.6%, mature at 80/70. The user can switch it by saying `strategy gaps`, to plan from the code the tests miss.
- **What should `warn` in sut/bond_pricing/no_scipy_workarounds.py do?:** Pick intent-char-4. No test runs it, and no doc says. It's char by default until the user answers.

  char-4 is the outcome the worker records from a real run of `warn`.

  Doc: none found. survivors.py searched expectations.md. Code: [sut/bond_pricing/no_scipy_workarounds.py:11](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L11), 12, 14

  How clear the intent is: none.

  If current: Untested (characterization): no_scipy_workarounds.py warn, 4 mutants (framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1) becomes Kind spec on char-4. Risk: it locks in today's behavior. If char: it stays characterization. Risk: it proves only that the behavior did not change.

  Recommended: char. nothing written states what `warn` should do. Level: unit with a characterization oracle now (char-4), spec once you answer
- **What should [`make_KRS`](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/make_KRS) in sut/bond_pricing/key_rates.py do?:** Pick intent-char-5. No test runs it, and no doc says. It's char by default until the user answers.

  char-5 is the outcome the worker records from a real run of [`make_KRS`](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/make_KRS).

  Doc: none found. survivors.py searched expectations.md. Code: [sut/bond_pricing/key_rates.py:61](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/L61), 80, 81

  How clear the intent is: none.

  If current: Untested (characterization): key_rates.py make_KRS, 4 mutants (framer-unit-surv-key-rates-make-krs-1) becomes Kind spec on char-5. Risk: it locks in today's behavior. If char: it stays characterization. Risk: it proves only that the behavior did not change.

  Recommended: char. nothing written states what [`make_KRS`](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/make_KRS) should do. Level: unit with a characterization oracle now (char-5), spec once you answer
- **What should [`my_irr_0`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/my_irr_0) in sut/bond_pricing/no_scipy_workarounds.py do?:** Pick intent-char-9. No test runs it, and no doc says. It's char by default until the user answers.

  char-9 is the outcome the worker records from a real run of [`my_irr_0`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/my_irr_0).

  Doc: none found. survivors.py searched expectations.md. Code: [sut/bond_pricing/no_scipy_workarounds.py:31](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L31), 32

  How clear the intent is: none.

  If current: Untested (characterization): no_scipy_workarounds.py my_irr_0, 4 mutants (framer-unit-surv-no-scipy-workarounds-my-irr-0-4) becomes Kind spec on char-9. Risk: it locks in today's behavior. If char: it stays characterization. Risk: it proves only that the behavior did not change.

  Recommended: char. nothing written states what [`my_irr_0`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/my_irr_0) should do. Level: unit with a characterization oracle now (char-9), spec once you answer
- **What should [`bracket_root`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/bracket_root) in sut/bond_pricing/no_scipy_workarounds.py do?:** Pick intent-char-10. No test runs it, and no doc says. It's char by default until the user answers.

  char-10 is the outcome the worker records from a real run of [`bracket_root`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/bracket_root).

  Doc: none found. survivors.py searched expectations.md. Code: [sut/bond_pricing/no_scipy_workarounds.py:75](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L75), 76

  How clear the intent is: none.

  If current: Untested (characterization): no_scipy_workarounds.py bracket_root, 4 mutants (framer-unit-surv-no-scipy-workarounds-bracket-root-37) becomes Kind spec on char-10. Risk: it locks in today's behavior. If char: it stays characterization. Risk: it proves only that the behavior did not change.

  Recommended: char. nothing written states what [`bracket_root`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/bracket_root) should do. Level: unit with a characterization oracle now (char-10), spec once you answer

## Shape

What kind of program the project is, and what that means for the tests.

Shape is what kind of program the project is: library. So the top kind of test, the one closest to how people use it, is a property test over the public API contract.

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **Done** | Shape | library: Python package bond_pricing with a public function API, no server, no console script, no templates | [shape](recon/shape.md) |
| **Done** | Code map | library: Python, one package bond_pricing (public function API), no stores, optional externals scipy and isda_daycounters | [map](recon/map.md) |
| **Done** | Layers live | e2e yes / api no (0 routes) / component yes / unit yes | [surface](recon/surface.md) |
| **Done** | Tools | e2e hypothesis default / api none (library, no HTTP) / component pytest default / unit pytest default | [tools](recon/tools.md) |
| **Found** | Hotspots | `setup.py` 3 fixes, [`simple_bonds.py`](viewer/index.html#explore/file/simple_bonds.py) 3 fixes, [`zero_curve_bond_price.py`](viewer/index.html#explore/file/zero_curve_bond_price.py) 2 fixes | [hotspots](recon/hotspots.tsv) |

- **Shape:** Recon's summary of what kind of program it is, written at 19:17.
- **Code map:** Recon's summary of how its code is laid out, written at 19:18.
- **Layers live:** Recon's summary of which kinds of test can reach it, written at 19:18.
- **Tools:** Recon's summary of which test tools fit it, written at 19:18.
- **Hotspots:** A hotspot is a file that past commits fixed bugs in often, so new bugs are likely there too. Ranked by bug fixes, then by how often the file changed, 8 files in all.

## Stand-up

How recon installed the project and started it for testing.

Stand-up means installing the project and starting it. It stood up in about 1 s with the command below.

```sh
uv pip install -e . in devbox venv
```

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **Done** | Install | yes, via uv pip install -e . in devbox venv (1s) | [standup](recon/standup.md) |
| **Done** | Environment | ready 19:19 python 3.13.18 (.venv), uv 0.13.10 (.devbox), numpy 2.5.5, pandas 3.1.2, scipy 1.18.1 | [standup](recon/standup.md) |
| **Done** | Ready check | none | [standup](recon/standup.md) |
| **Done** | Stop | true | [standup](recon/standup.md) |

- **Install:** How recon installed it.
- **Environment:** Where the project's tools are installed.
- **Ready check:** The command that shows it's running, or none for a tool with nothing to serve.
- **Stop:** The command that stops what recon started. `true` is a command that does nothing, since nothing kept running.

## Existing tests and coverage

The tests the project already had, and how much of its code they run.

The suite ran 29 tests: 29 passed, 0 errors.

| Status | Layer | Fact | Confirm |
|---|---|---|---|
| **Passed** | whole suite | 29 tests: 29 passed | [tests](recon/tests.md) |

- **whole suite:** Recon named no kinds of test in it.

**Holes,** where recon found the project's own tests weakest: present_value 128 survivors, no_scipy 152 untested. doc-9 breakup drops fv, +1 more. From recon's summary, report.md.

## Maturity and mutation

How strong the project's own tests are. Mutants, copies of the code with one small planted bug, show whether the tests would catch a change.

The project's own test suite is thin, and its tests killed 1380 of 1930 mutants, copies of the code with one small planted change.

| Status | Measure | Fact | Confirm |
|---|---|---|---|
| **Risk** | Maturity class | thin: 76.1% of lines (373 of 490), 87.6% in the riskiest files (326 of 372). Mature means at least 80% of lines and 70% in the riskiest files | [coverage](recon/coverage.md) |
| **Risk** | Risk modules | [`simple_bonds.py`](viewer/index.html#explore/file/simple_bonds.py) 78 of 96 lines, [`present_value.py`](viewer/index.html#explore/file/present_value.py) 113 of 118 lines, [`zero_curve_bond_price.py`](viewer/index.html#explore/file/zero_curve_bond_price.py) 113 of 131 lines, [`utils.py`](viewer/index.html#explore/file/utils.py) 22 of 27 lines | [stakes](recon/stakes.md) |
| **Found** | Mutation | 1380 of 1930 scored mutants killed, 71.5%, 349 of 548 meaningful mutants | [mutation](recon/mutation.md) |

- **Maturity class:** Maturity rates how far the project's own tests go. With a thin suite the plan starts from the riskiest code by default. The user can say `strategy gaps` to start from the code the tests miss.
- **Risk modules:** The risk modules are the files where recon's risk review says a bug would cost most. Lines covered are from the first coverage run.
- **Mutation:** A mutant is a copy of the code with one small planted change. A test kills it by failing, which shows the tests would catch that kind of bug. mutmut 3.8.1, no SUT config, so the python profile's candidate. Copy: logs/mutation/work with .venv (uv, pip install -e . plus mutmut, pytest). ran it over 6 files. Recon made 1990 mutants. All of them ran. Of the 1990 run, 60 are left out as equivalent or wording-only, so 1930 are scored. Recon's first count, in recon/mutation.md at 19:22, was 1380/1937 killed. The 7 mutants it held beyond the final count had no test kill them, and every page leaves them out.

## Doc and code conflicts

Places where the project's docs say one thing and its code does another.

An entry is one rule the project's docs or code imply. A conflict is an entry where the docs say one thing and the code does another. There are 2 conflicts among 42 entries: `present_value.py` 1, `simple_bonds.py` 1.

| Status | Entry | The doc says | The code does | Confirm |
|---|---|---|---|---|
| **Picked** | annuity_instalment_breakup takes fv ("If pv and fv are... (doc-9) | "If pv and fv are given, discounted value of fv is added to pv" ([sut/bond_pricing/present_value.py:629](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L629)), and... | [sut/bond_pricing/present_value.py:688](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L688) calls annuity_instalment with pv only, so fv and terminal_payment are ignored. Ran: rate=0.1, n=2, pv=1000, fv=500, terminal_payment=100... | [expectations.md:104](expectations.md#L104) |
| **Found** | in date mode with the default daycount, bond_price(settle="2012-04-15"... (doc-11) | in date mode with the default daycount, bond_price(settle="2012-04-15", mat="2022-01-01", cpn=0.08, yld=0.088843, freq=1) is 94.33211716 with accrued... | [sut/bond_pricing/simple_bonds.py:532](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L532) falls back to ACT/365 when isda_daycounters fails to import. Ran in the stand-up venv: no_isda True, accrued... | [expectations.md:123](expectations.md#L123) |

- **annuity_instalment_breakup takes fv ("If pv and fv are... (doc-9):** Pick intent-doc-9, the question to the user about it: doc. Excel's PPMT and IPMT split the same PMT that takes fv, so the breakup's instalment must equal annuity_instalment with the same pv, fv and terminal_payment. Ignoring them is a silent wrong number, which stake 3 forbids. Pin it as a strict xfail real bug, their answer. The conflict in full: [sut/bond_pricing/present_value.py:688](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L688) calls annuity_instalment with pv only, so fv and terminal_payment are ignored. Ran: rate=0.1, n=2, pv=1000, fv=500, terminal_payment=100 gave Instalment 576.19, while annuity_instalment with the same inputs gave 766.67 (.framer/logs/docs/breakup.log)
- **in date mode with the default daycount, bond_price(settle="2012-04-15"... (doc-11):** No question to the user asks about it. The conflict in full: [sut/bond_pricing/simple_bonds.py:532](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L532) falls back to ACT/365 when isda_daycounters fails to import. Ran in the stand-up venv: no_isda True, accrued 2.3013698630136985, clean 94.33184266813379 (.framer/logs/docs/daycount.log, keys.log)

## Stakes and risk areas

Where a bug would hurt most: the user's stakes first, then recon's ranked risk areas.

A stake is a behavior the user said matters most. They wrote 4 [user].

| Status | Rank | Area | What goes wrong | Confirm |
|---|---|---|---|---|
| **Stake** | [stake 1](viewer/index.html#explore/stake/stake-1) | Every pricing, yield, duration and annuity function has a test that checks its value against Excel's function or a standard closed form. | not stated | [stakes](stakes.md) |
| **Stake** | [stake 2](viewer/index.html#explore/stake/stake-2) | Round trips hold: price to yield and back, par to zero and back, NPV to IRR, and rate conversions. | not stated | [stakes](stakes.md) |
| **Stake** | [stake 3](viewer/index.html#explore/stake/stake-3) | Edge cases like zero and negative rates, perpetuities, immediate-start annuities, zero-coupon bonds and settlement on a coupon date give a clear answer or a clear error, never a wrong number. | not stated | [stakes](stakes.md) |
| **Stake** | [stake 4](viewer/index.html#explore/stake/stake-4) | Every decision path in the core math is checked by a test that would fail if it went the other way. | not stated | [stakes](stakes.md) |

- **stake 1:** Line 1 of stakes.md, in the user's words [user].
- **stake 2:** Line 2 of stakes.md, in the user's words [user].
- **stake 3:** Line 3 of stakes.md, in the user's words [user].
- **stake 4:** Line 4 of stakes.md, in the user's words [user].

## What does the stakeholder mean?

What the project's docs and code say each behavior should be, so a test knows what to expect. For this run, the stakeholder is the user.

Each row is a behavior the project's docs or code imply. Its kind says where a test's expected result comes from. Spec means a doc states it. Characterization means only today's code shows it, so a test pins what the code does now. An intent pick is a question to the user about which one is meant.

There are 42 behaviors across 6 risk areas: 17 spec, 18 characterization and 7 intent picks.

| Status | Area | Intended behavior | Confidence | Kind | Confirm |
|---|---|---|---|---|---|
| **Found** | present_value.py: doc-1 | pvaf(r=0.1, n=10) is 6.14456711 and fvaf(r=0.1, n=10) is 15.9374246. fvaf at r=0 equals n (10.0) (doc-1) | high | spec | [present_value.py:17](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L17) |
| **Found** | present_value.py: doc-2 | npv(cf=[-100, 150, -50, 75], rate=0.05) is 59.32713221. With comp_freq=2 it is 59.15230661. With immediate_start=True it is... (doc-2) | medium | spec | [present_value.py:81](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L81) |
| **Found** | present_value.py: doc-3 | equiv_rate(0.1, from_freq=1, to_freq=[1, 2, 12, 365, inf]) is [0.1, 0.0976177, 0.09568969, 0.09532262, 0.09531018], and the reverse... (doc-3) | high | spec | [present_value.py:142](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L142) |
| **Found** | present_value.py: doc-4 | annuity_pv(rate=0.1, n_periods=15, instalment=500) is 3803.03975315, and for n_periods 10 it is 3072.28355285 (doc-4) | high | spec | [present_value.py:301](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L301) |
| **Found** | present_value.py: doc-5 | annuity_instalment(rate=0.1, n_periods=2, pv=210, immediate_start=True) is 110, and with immediate_start=False it is 121 (doc-5) | high | spec | [expectations.md:72](expectations.md#L72) |
| **Found** | present_value.py: doc-6 | annuity_rate for a perpetuity (n_periods infinite) with instalment=100, pv=1000 is 0.1, and with immediate_start=True it is... (doc-6) | high | spec | [expectations.md:80](expectations.md#L80) |
| **Found** | present_value.py: doc-7 | annuity_fv gives the same future value whether immediate_start is True or False (doc-7) | high | spec | [expectations.md:88](expectations.md#L88) |
| **Found** | present_value.py: doc-8 | annuity_periods(rate=[0, 0.1], instalment=500, pv=3803.04) is [7.60608, 15.00000216], and with round2int_digits=4 the 10% case returns exactly 15 (doc-8) | medium | spec | [present_value.py:449](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L449) |
| **Picked** | present_value.py: doc-9 | annuity_instalment_breakup takes fv ("If pv and fv are given, discounted value of fv is added to... (doc-9) | medium | intent pick | [present_value.py:629](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L629) |
| **Found** | simple_bonds.py: doc-11 | in date mode with the default daycount, bond_price(settle="2012-04-15", mat="2022-01-01", cpn=0.08, yld=0.088843, freq=1) is 94.33211716 with accrued... (doc-11) | medium | spec | [simple_bonds.py:306](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L306) |
| **Found** | simple_bonds.py: doc-12 | without isda_daycounters, the package warns that only the 'simple' (ACT/365) daycount is available and points to... (doc-12) | high | spec | [README.md:21](../sut/README.md#L21), [simple_bonds.py:526](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L526) |
| **Found** | simple_bonds.py: doc-13 | a bond settled on a coupon date is treated as ex-interest: accrued interest is 0, the... (doc-13) | high | spec | [CHANGELOG.md:33](../sut/CHANGELOG.md#L33) |
| **Found** | simple_bonds.py: doc-14 | bond_yield returns np.nan when the root finder fails, and bond_yield(mat=10.25, cpn=0.08, price=93.37, freq=2) is 0.09000592 (doc-14) | medium | spec | [simple_bonds.py:455](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L455) |
| **Picked** | simple_bonds.py: char-1 | bond_duration at a zero yield returns nan with a divide-by-zero RuntimeWarning, while bond_price at a zero... (char-1) | none | intent pick | [simple_bonds.py:403](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L403) |
| **Picked** | present_value.py: char-2 | annuity_instalment and annuity_periods treat pv=0 (with no fv) as pv=1, so a zero present value gives... (char-2) | none | intent pick | [present_value.py:435](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L435) |
| **Unknown** | simple_bonds.py: char-3 | an unknown daycount name raises AssertionError "Unknown daycount <name>. isda_daycounters not available" (char-3) | none | characterization | [simple_bonds.py:52](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L52) |
| **Found** | simple_bonds.py: inv-1 | price to yield round trips: bond_yield on the price bond_price gives returns the input yield, in... (inv-1) | high | spec | [expectations.md:184](expectations.md#L184) |
| **Found** | present_value.py: inv-2 | npv of the cash flows at the rate irr returns is 0, for the same cf... (inv-2) | high | spec | [expectations.md:192](expectations.md#L192) |
| **Found** | present_value.py: inv-3 | annuity functions invert each other: annuity_pv with the instalment annuity_instalment returns gives back pv, and the... (inv-3) | high | spec | [expectations.md:200](expectations.md#L200) |
| **Found** | present_value.py: inv-4 | equiv_rate round trips: converting a rate from frequency a to b and back returns the input... (inv-4) | high | spec | [expectations.md:208](expectations.md#L208) |
| **Tested** | zero_curve_bond_price.py: doc-15 | [`par_yld_to_zero`](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/par_yld_to_zero) in sut/bond_pricing/zero_curve_bond_price.py: "Bootstrap a complete par bond yield curve to zero" (doc-15) | low | characterization | [zero_curve_bond_price.py:11](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L11) |
| **Tested** | present_value.py: doc-16 | [`annuity_rate`](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/annuity_rate) in sut/bond_pricing/present_value.py: "Discount rate to get desired PV or FV of annuity Returns ------- float... (doc-16) | low | characterization | [present_value.py:540](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L540) |
| **Tested** | utils.py: doc-17 | [`newton_wrapper`](viewer/index.html#explore/code/sut/bond_pricing/utils.py/newton_wrapper) in sut/bond_pricing/utils.py: "Wrapper for `scipy.optimize.newton` to return root or `nan` Returns ------- float The root... (doc-17) | low | characterization | [utils.py:16](viewer/index.html#explore/code/sut/bond_pricing/utils.py/L16) |
| **Tested** | zero_curve_bond_price.py: doc-18 | [`make_zero_price_fun`](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/make_zero_price_fun) in sut/bond_pricing/zero_curve_bond_price.py: "Create function that returns zero price for any maturity Returns ------- function ... (doc-18) | low | characterization | [zero_curve_bond_price.py:182](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L182) |
| **Tested** | simple_bonds.py: doc-19 | [`_bond_coupon_periods_0`](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/_bond_coupon_periods_0) in sut/bond_pricing/simple_bonds.py: "Unvectorized form of bond_coupon_periods." (doc-19) | low | characterization | [simple_bonds.py:27](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L27) |
| **Tested** | simple_bonds.py: doc-20 | [`bond_coupon_periods`](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/bond_coupon_periods) in sut/bond_pricing/simple_bonds.py: "Compute no of coupon, coupon dates and fractions Returns ------- dict n ... (doc-20) | low | characterization | [simple_bonds.py:84](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L84) |
| **Tested** | zero_curve_bond_price.py: doc-21 | [`zero_curve_bond_price_breakup`](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/zero_curve_bond_price_breakup) in sut/bond_pricing/zero_curve_bond_price.py: "Clean/dirty price & accrued interest of coupon bond using zero yields Returns -------... (doc-21) | low | characterization | [zero_curve_bond_price.py:272](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L272) |
| **Tested** | zero_curve_bond_price.py: doc-22 | [`zero_curve_bond_price`](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/zero_curve_bond_price) in sut/bond_pricing/zero_curve_bond_price.py: "Compute clean price of coupon bond using zero yields Returns ------- float clean... (doc-22) | low | characterization | [zero_curve_bond_price.py:374](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L374) |
| **Unknown** | present_value.py: doc-23 | [`annuity_fv`](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/annuity_fv) in sut/bond_pricing/present_value.py: "Future value of annuity Returns ------- float or array of floats The future... (doc-23) | low | characterization | [present_value.py:347](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L347) |
| **Tested** | zero_curve_bond_price.py: doc-24 | [`zero_to_par`](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/zero_to_par) in sut/bond_pricing/zero_curve_bond_price.py: "Convert zero yield curve into par curve Returns ------- par : array of... (doc-24) | low | characterization | [zero_curve_bond_price.py:76](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L76) |
| **Unknown** | zero_curve_bond_price.py: doc-25 | [`nelson_siegel_zero_rate`](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/nelson_siegel_zero_rate) in sut/bond_pricing/zero_curve_bond_price.py: "Computes zero rate from Nelson Siegel parameters Returns ------- float : the continuously... (doc-25) | low | characterization | [zero_curve_bond_price.py:134](viewer/index.html#explore/code/sut/bond_pricing/zero_curve_bond_price.py/L134) |
| **Tested** | present_value.py: doc-26 | [`duration`](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/duration) in sut/bond_pricing/present_value.py: "Duration of arbitrary sequence of cash flows Returns ------- float or array of... (doc-26) | low | characterization | [present_value.py:187](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L187) |
| **Found** | simple_bonds.py: doc-27 | bond_price_breakup and bond_coupon_periods return coupon dates only when settle is given. With settle None (maturity in... (doc-27) | high | spec | [simple_bonds.py:108](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L108) |
| **Default** | no_scipy_workarounds.py: char-4 | `warn` at [sut/bond_pricing/no_scipy_workarounds.py:11](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L11), 12, 14 keeps its current outcomes. No test runs it, so bond_pricing.no_scipy_workarounds.xǁno_scipyǁwarn__mutmut_1 (... (char-4) | none | intent pick | [no_scipy_workarounds.py:11-14](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L11-L14) |
| **Default** | key_rates.py: char-5 | [`make_KRS`](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/make_KRS) at [sut/bond_pricing/key_rates.py:61](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/L61), 80, 81 keeps its current outcomes. No test runs it, so bond_pricing.key_rates.x_make_KRS__mutmut_1 (... (char-5) | none | intent pick | [key_rates.py:61-81](viewer/index.html#explore/code/sut/bond_pricing/key_rates.py/L61-L81) |
| **Tested** | simple_bonds.py: char-6 | [`bond_price_breakup`](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/bond_price_breakup) at [sut/bond_pricing/simple_bonds.py:153](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L153) keeps its current outcomes. Survivors bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_1 (`0 -> 1`), bond_pricing.simple_bonds.x_bond_price_breakup__mutmut_2 (`1 -> 2`)... (char-6) | none | characterization | [simple_bonds.py:153](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L153) |
| **Tested** | simple_bonds.py: char-7 | [`_make_simple_day_counter`](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/_make_simple_day_counter) at [sut/bond_pricing/simple_bonds.py:517](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L517), 527 keeps its current outcomes. Survivors bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_1 (`- -> +`), bond_pricing.simple_bonds.x__make_simple_day_counter__mutmut_15 (... (char-7) | none | characterization | [simple_bonds.py:517-527](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L517-L527) |
| **Tested** | simple_bonds.py: char-8 | [`bond_price`](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/bond_price) at [sut/bond_pricing/simple_bonds.py:270](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L270), 271 keeps its current outcomes. Survivors bond_pricing.simple_bonds.x_bond_price__mutmut_1 (`0 -> 1`), bond_pricing.simple_bonds.x_bond_price__mutmut_2 (... (char-8) | none | characterization | [simple_bonds.py:270-271](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L270-L271) |
| **Default** | no_scipy_workarounds.py: char-9 | [`my_irr_0`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/my_irr_0) at [sut/bond_pricing/no_scipy_workarounds.py:31](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L31), 32 keeps its current outcomes. No test runs it, so bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_4 (... (char-9) | none | intent pick | [no_scipy_workarounds.py:31-32](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L31-L32) |
| **Default** | no_scipy_workarounds.py: char-10 | [`bracket_root`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/bracket_root) at [sut/bond_pricing/no_scipy_workarounds.py:75](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L75), 76 keeps its current outcomes. No test runs it, so bond_pricing.no_scipy_workarounds.x_bracket_root__mutmut_37 (... (char-10) | none | intent pick | [no_scipy_workarounds.py:75-76](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L75-L76) |
| **Unknown** | simple_bonds.py: char-11 | [`bond_duration`](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/bond_duration) at [sut/bond_pricing/simple_bonds.py:326](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L326), 327 keeps its current outcomes. Survivors bond_pricing.simple_bonds.x_bond_duration__mutmut_1 (`0 -> 1`), bond_pricing.simple_bonds.x_bond_duration__mutmut_2 (... (char-11) | none | characterization | [simple_bonds.py:326-327](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L326-L327) |
| **Tested** | no_scipy_workarounds.py: char-12 | [`my_irr_0`](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/my_irr_0) at [sut/bond_pricing/no_scipy_workarounds.py:28](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L28), 38, 41 keeps its current outcomes. Survivors bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_12 (`0 -> 1`), bond_pricing.no_scipy_workarounds.x_my_irr_0__mutmut_11 (... (char-12) | none | characterization | [no_scipy_workarounds.py:28-41](viewer/index.html#explore/code/sut/bond_pricing/no_scipy_workarounds.py/L28-L41) |

- **present_value.py: doc-1:** Confidence: high, the docstring examples state the values and they match the closed form (1-(1+r)^-n)/r. Merged tests that hold the code to it: `test_fvaf_returns_documented_array`, `test_pvaf_ten_periods_at_ten_percent`, `test_fvaf_ten_periods_at_ten_percent`, `test_fvaf_at_zero_rate_is_n`, `test_pvaf_ten_periods_at_ten_percent`, `test_pvaf_at_zero_rate_is_n_without_warning`, `test_fvaf_at_zero_rate_is_n_without_warning`.
- **present_value.py: doc-2:** Confidence: medium, the docstring's examples name each value (specific: high). Merged tests that hold the code to it: `test_npv_matches_docstring_and_discounting`, `test_npv_cf_t_at_eight_percent`.
- **present_value.py: doc-3:** Confidence: high, the docstring states the values and they match the standard (1+r/m)^m identity. Merged tests that hold the code to it: `test_equiv_rate_annual_to_other_frequencies`, `test_equiv_rate_other_frequencies_to_annual`, `test_equiv_rate_defaults_are_annual`, `test_equiv_rate_both_directions`.
- **present_value.py: doc-4:** Confidence: high, the docstring states it and it matches Excel PV(10%,15,-500). Merged tests that hold the code to it: `test_annuity_pv_matches_excel_pv`, `test_annuity_pv_documented_values`, `test_annuity_pv_default_instalment_is_one_per_period`.
- **present_value.py: doc-5:** Confidence: high, issue 8 reports it, [CHANGELOG.md:9](../sut/CHANGELOG.md#L9) records the fix in 1.0.0, and the docstring at [present_value.py:430](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L430) shows [110., 121.]. Merged tests that hold the code to it: `test_annuity_instalment_immediate_and_deferred_start`.
- **present_value.py: doc-6:** Confidence: high, issue 11 states the intent, [CHANGELOG.md:2](../sut/CHANGELOG.md#L2) records the fix, and the docstring at [present_value.py:578](viewer/index.html#explore/code/sut/bond_pricing/present_value.py/L578) shows [0.1, 0.11111111]. Merged tests that hold the code to it: `test_perpetuity_rate`.
- **present_value.py: doc-7:** Confidence: high, the maintainer states "the future value of an annuity does not depend on whether the annuity starts immediately" and [CHANGELOG.md:10](../sut/CHANGELOG.md#L10) records the fix. Merged tests that hold the code to it: `test_annuity_fv_ignores_immediate_start`.
- **present_value.py: doc-8:** Confidence: medium, the docstring's examples state it (specific: high). Merged tests that hold the code to it: `test_annuity_periods`.
- **present_value.py: doc-9:** Confidence: medium, the docstring documents both parameters plainly. Pick intent-doc-9: doc. Excel's PPMT and IPMT split the same PMT that takes fv, so the breakup's instalment must equal annuity_instalment with the same pv, fv and terminal_payment. Ignoring them is a silent wrong number, which stake 3 forbids. Pin it as a strict xfail real bug, their answer. A harness test shows the code breaks it: `test_breakup_instalment_takes_fv_and_terminal_payment`, an expected failure written by Checked decisions: present_value.py annuity_instalment_breakup, 1 probe (framer-unit-chk-present-value-annuity-instalment-breakup).
- **simple_bonds.py: doc-11:** Confidence: medium, the docstring examples at [simple_bonds.py:196-230](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L196-L230) and 306-320 state it. Commit f703628 brought ISDA date mode into scope [user]. Merged tests that hold the code to it: `test_isda_default_accrues_30_360_and_keeps_doc11_values`, `test_simple_daycount_accrues_act_365_fixed`, `test_fallback_mode_has_only_simple_and_accrues_act365`, `test_isda_mode_is_back_after_the_fixture`, `test_docstring_years_mode_example`, `test_comp_freq_and_redeem_reach_the_price`.
- **simple_bonds.py: doc-12:** Message: [sut/bond_pricing/simple_bonds.py:526](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L526) stderr "Module isda_daycounters is not installed. Only 'simple' daycount (basically ACT/365) is available.". Confidence: high, the README and the module docstring at [simple_bonds.py:10-13](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L10-L13) both state the isda dependency. Merged tests that hold the code to it: `test_simple_daycount_accrues_act_365_fixed`, `test_simple_daycount_warns_isda_missing`.
- **simple_bonds.py: doc-13:** Confidence: high, CHANGELOG 0.6.3 "Fixed bug when bond priced on coupon day", issue 1 (https://github.com/jrvarma/bond_pricing/issues/1, read 2026-12-09) and the code comment at [simple_bonds.py:67-70](viewer/index.html#explore/code/sut/bond_pricing/simple_bonds.py/L67-L70) agree. Merged tests that hold the code to it: `test_coupon_date_settle_has_zero_accrued`.
- **simple_bonds.py: doc-14:** Confidence: medium, the docstring's Returns section states it (specific: high). Merged tests that hold the code to it: `test_yield_of_the_price_is_the_input_yield`, `test_bond_yield_documented_example`, `test_bond_yield_is_nan_when_solver_fails`.
- **simple_bonds.py: char-1:** Confidence: none, searched the README, the CHANGELOG, the bond_duration docstring and the issues list. Recon ran: `python -I probe.py dur0` printed "dur yld=0 nan" and "price yld=0 125.0" (.framer/logs/docs/dur0.log). Pick intent-char-1: value. As yield goes to 0, Macaulay duration tends to the cash-weighted mean time, sum of t times cf over sum of cf, and modified equals Macaulay there. bond_price already works at 0 yield. Pin today's nan as a strict xfail real bug, their answer. A harness test shows the code breaks it: `test_zero_yield_duration_is_cash_weighted_mean_time`, an expected failure written by Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates (framer-unit-bond-edges).
- **present_value.py: char-2:** Confidence: none, searched the README, the docstrings of annuity_instalment, annuity_periods and annuity_rate, and the issues list. Recon ran: `python -I probe.py pv0` printed "instalment pv=0 0.5761904761904759" and "periods pv=0 0.010497308216578717" (.framer/logs/docs/pv0.log). Pick intent-char-2: zero. Excel's PMT and NPER with pv 0 and fv 0 give 0: a loan of 0 needs no payment and no periods. pv or 1 treats a given 0 as missing. Pin today's values as strict xfail real bugs, their answer. A harness test shows the code breaks it: `test_zero_pv_needs_zero_instalment`, an expected failure written by Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values). A harness test shows the code breaks it: `test_zero_pv_needs_zero_periods`, an expected failure written by Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values).
- **simple_bonds.py: char-3:** Confidence: none, searched the README and the daycount docstrings, which name no valid values. Recon ran: `python -I probe.py baddc` printed "AssertionError: Unknown daycount bogus. isda_daycounters not available", exit 1 (.framer/logs/docs/baddc.log).
- **simple_bonds.py: inv-1:** Confidence: high, the user states the round trip as a stake and the docstrings pair 93.37373582 with 0.09000592. Merged tests that hold the code to it: `test_yield_of_the_price_is_the_input_yield`. A harness test shows the code breaks it: `test_tiny_positive_yield_round_trips`, an expected failure written by E2E: price to yield round trip, years and date mode (framer-e2e-price-yield).
- **present_value.py: inv-2:** Confidence: high, the user states the NPV to IRR round trip and IRR is defined as the root of NPV. Merged tests that hold the code to it: `test_my_irr_of_a_par_bond_zeroes_npv`, `test_bracket_root_returns_a_sign_change`, `test_npv_at_irr_is_zero`. A harness test shows the code breaks it: `test_irr_of_one_late_inflow_is_its_root_or_nan`, an expected failure written by Fix: E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips-fix).
- **present_value.py: inv-3:** Confidence: high, the docstrings pair 3803.04 with 500 across all four functions and issue 8 uses this round trip as its test. Merged tests that hold the code to it: `test_annuity_functions_invert_each_other`. A harness test shows the code breaks it: `test_annuity_periods_at_zero_rate_counts_the_terminal_payment`, an expected failure written by E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips).
- **present_value.py: inv-4:** Confidence: high, the user states rate conversion and par to zero round trips as stakes. Merged tests that hold the code to it: `test_equiv_rate_there_and_back_returns_the_rate`, `test_par_to_zero_and_back_returns_the_par_yields`, `test_defaults_give_annual_zeros_as_a_dict`.
- **zero_curve_bond_price.py: doc-15:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_defaults_give_annual_zeros_as_a_dict`.
- **present_value.py: doc-16:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. A harness test shows the code breaks it: `test_annuity_rate_meets_desired_future_value`, an expected failure written by Checked decisions: present_value.py annuity_rate, 3 probes (framer-unit-chk-present-value-annuity-rate).
- **utils.py: doc-17:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_my_irr_finds_the_doc17_root`, `test_my_irr_returns_nan_with_no_root`, `test_irr_of_one_late_inflow_is_its_root_or_nan`.
- **zero_curve_bond_price.py: doc-18:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_par_at_knots_gives_the_docstring_zero_prices`, `test_flat_curve_prices_at_annual_compounding`, `test_nelson_siegel_prices_discount_at_the_ns_rate`.
- **simple_bonds.py: doc-19:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_unvectorized_defaults_and_fractional_years`.
- **simple_bonds.py: doc-20:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_dataframe_form_holds_the_documented_dated_example`, `test_defaults_are_one_year_semiannual`, `test_unvectorized_defaults_and_fractional_years`, `test_actual_365_daycount_counts_actual_days_over_365`.
- **zero_curve_bond_price.py: doc-21:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_defaults_price_a_one_year_zero_at_face`, `test_return_dataframe_gives_the_same_prices`.
- **zero_curve_bond_price.py: doc-22:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_defaults_price_a_one_year_zero_coupon_bond`, `test_coupon_bond_on_flat_curve`.
- **present_value.py: doc-23:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified.
- **zero_curve_bond_price.py: doc-24:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_default_freq_is_annual`, `test_zero_yields_semiannual`.
- **zero_curve_bond_price.py: doc-25:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified.
- **present_value.py: doc-26:** Confidence: low, writer.py quoted the doc. A test computes its expected value from it by hand or from a formula it names, never from the code [claude]. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_duration_doc_example_is_macaulay`, `test_duration_semiannual_cash_flows_space_by_half_years`, `test_duration_uses_given_cash_flow_times`. A harness test shows the code breaks it: `test_duration_accepts_cf_t_as_a_list`, an expected failure written by Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration).
- **simple_bonds.py: doc-27:** Confidence: high, the user picked code for intent-doc-10 [user]: line 190 is a typo for line 108, and years mode has no calendar. The values come from .framer/logs/docs/keys.log. Merged tests that hold the code to it: `test_coupon_dates_only_with_settle`.
- **no_scipy_workarounds.py: char-4:** Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md. Pick intent-char-4: char, decided by default. Merged tests that hold the code to it: `test_warn_once_per_name_across_names`.
- **key_rates.py: char-5:** Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md. Pick intent-char-5: char, decided by default. Merged tests that hold the code to it: `test_make_krs_default_table`.
- **simple_bonds.py: char-6:** Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_defaults_give_one_year_zero_coupon_semiannual`, `test_default_yield_is_zero`.
- **simple_bonds.py: char-7:** Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_simple_day_count_is_actual_days_and_act365`, `test_simple_day_counter_warns_only_simple_is_available`.
- **simple_bonds.py: char-8:** Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_default_coupon_and_maturity_are_zero_and_one_year`, `test_default_yield_is_zero`, `test_default_frequency_is_semiannual`.
- **no_scipy_workarounds.py: char-9:** Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md. Pick intent-char-9: char, decided by default. Merged tests that hold the code to it: `test_midpoint_guess_inside_both_bounds_finds_root`, `test_one_bound_alone_finds_root`.
- **no_scipy_workarounds.py: char-10:** Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md. Pick intent-char-10: char, decided by default. Merged tests that hold the code to it: `test_root_below_guess_gets_one_percent_bracket`.
- **simple_bonds.py: char-11:** Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md. No run recorded [claude] unverified.
- **no_scipy_workarounds.py: char-12:** Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md. No run recorded [claude] unverified. Merged tests that hold the code to it: `test_no_bounds_starts_at_zero_and_finds_nearest_root`, `test_lower_below_minus_one_is_refused_with_a_warning_by_default`.

## Draft plan

The plan as the user approved it: the tasks, called beads, with what each proves and how far each got by the end.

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

| Status | Item | Provides or proves | Confirm |
|---|---|---|---|
| **Done** | Capability: harness entry point (framer-cap-entry) | harness/run runs every present layer and exits 0 only when all pass. | [plan.json](plan.json) |
| **Done** | Capability: unit layer runner and pattern test (framer-cap-unit-runner) | harness/run unit runs pytest over harness/unit/ against this tree's sut/, passes with no tests, and its pattern test catches an fvaf break. fvaf is a unit main's tests don't reach. | [plan.json](plan.json) |
| **Done** | Capability: e2e property runner and bond input generators (framer-cap-e2e-runner) | harness/run e2e installs pinned Hypothesis, runs property tests, and exits 0 with no tests. The generators reach yield 0, freq 12 and a coupon-date settle. | [plan.json](plan.json) |
| **Done** | Capability: component runner and day count mode fixture (framer-cap-component-runner) | the component layer runs, and simple_daycount puts simple_bonds in ACT/365 mode, then ISDA mode comes back. | [plan.json](plan.json) |
| **Done** | Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates (framer-unit-bond-edges) | a coupon-date settle gives accrued 0, bond_yield gives 0.09000592 or nan, coupon dates need a settle, and zero-yield duration is the cash-weighted mean time. | [plan.json](plan.json) |
| **Done** | Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values) | annuity pv, fv, instalment, perpetuity rate and periods match Excel, issues 8, 9, 11 and the closed forms, and pv=0 gives 0. | [plan.json](plan.json) |
| **Done** | Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values) | pvaf, fvaf, npv and equiv_rate give their documented values and closed forms, and pvaf and fvaf at r=0 give n with no RuntimeWarning. | [plan.json](plan.json) |
| **Done** | E2E: price to yield round trip, years and date mode (framer-e2e-price-yield) | bond_yield of the price bond_price gives returns the input yield, for each freq, in years mode and ISDA date mode, yield 0 and on-coupon settles included. | [plan.json](plan.json) |
| **Done** | E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips) | npv at irr is 0, the four annuity functions invert each other with immediate_start and terminal_payment, equiv_rate a to b and back returns the rate, and par to zero to par returns the par yields. | [plan.json](plan.json) |
| **Done** | Component: no-scipy root finder my_irr, bracket_root and bisection (framer-component-noscipy-solver) | the no-scipy fallback finds doc-17's root 1.0, returns nan with no root, zeroes a par bond's npv at its coupon rate, and bisection stops within tol. | [plan.json](plan.json) |
| **Done** | Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount) | the default day count is ISDA 30/360 with doc-11's values, and the ACT/365 fallback accrues 8 times 105 days over 365 and warns. | [plan.json](plan.json) |
| **Done** | Checked decisions: present_value.py annuity_instalment_breakup, 1 probe (framer-unit-chk-present-value-annuity-instalment-breakup) | annuity_instalment_breakup returns the documented period 6 dict, defaults to period 1, and its Instalment should count fv and the balloon payment. | [plan.json](plan.json) |
| **Done** | Checked decisions: present_value.py annuity_rate, 3 probes (framer-unit-chk-present-value-annuity-rate) | annuity_rate with n_periods 10, instalment 100 and fv 1593.74246 should give 0.10, as the user and Excel's RATE say. It ignores fv today, so the test strict-xfails as a real bug. | [plan.json](plan.json) |
| **Done** | Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods) | bond_coupon_periods returns a DataFrame on request, keeps its 1 year semiannual defaults, and a named actual/365 daycount gives 72/365 x 2 and 110/365 x 2. | [plan.json](plan.json) |
| **Unfinished** | Checked decisions: utils.py newton_wrapper, 2 probes (framer-unit-chk-utils-newton-wrapper) | newton_wrapper returns the root when Newton converges, nan with a warning by default when it fails, and the root through the no-scipy fallback. | [plan.json](plan.json) |
| **Done** | Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero) | a default call of par_yld_to_zero returns a dict of annual zeros that reprice each par bond to par. | [plan.json](plan.json) |
| **Done** | Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par) | zero_to_par with no freq gives annual par yields, so freq=1 is the default, and freq 2 yields convert right. | [plan.json](plan.json) |
| **Done** | Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration) | duration is the Macaulay duration for the doc example, semi-annual flows and given cf_t times. | [plan.json](plan.json) |
| **Skipped** | Skipped: remaining checked-decision groups, key_rates and char-3 (framer-unit-skipped-rest) | Twelve writer.py groups wait for the refill as workers free up: make_zero_price_fun (5 crash-only probes), equiv_rate, pvaf and fvaf probes, zero_curve_bond_price and its breakup, npv (3 probes), annu | [plan.json](plan.json) |

- **Capability: harness entry point (framer-cap-entry):** Merged at minute 6 of the build.
- **Capability: unit layer runner and pattern test (framer-cap-unit-runner):** Merged at minute 23 of the build.
- **Capability: e2e property runner and bond input generators (framer-cap-e2e-runner):** Merged at minute 16 of the build.
- **Capability: component runner and day count mode fixture (framer-cap-component-runner):** Merged at minute 20 of the build.
- **Unit: bond edge cases, coupon-date settle, zero-yield duration, coupon dates (framer-unit-bond-edges):** Merged at minute 35 of the build.
- **Unit: annuity values against Excel and the docstrings (framer-unit-annuity-values):** Merged at minute 48 of the build.
- **Unit: pvaf, fvaf, npv and equiv_rate values against closed forms (framer-unit-rate-values):** Merged at minute 36 of the build.
- **E2E: price to yield round trip, years and date mode (framer-e2e-price-yield):** Merged at minute 45 of the build.
- **E2E: NPV to IRR, annuity inverses, rate conversion and par to zero round trips (framer-e2e-cashflow-roundtrips):** Merged at minute 43 of the build.
- **Component: no-scipy root finder my_irr, bracket_root and bisection (framer-component-noscipy-solver):** Merged at minute 31 of the build.
- **Component: ISDA 30/360 against ACT/365 day counts (framer-component-isda-daycount):** Merged at minute 41 of the build.
- **Checked decisions: present_value.py annuity_instalment_breakup, 1 probe (framer-unit-chk-present-value-annuity-instalment-breakup):** Merged at minute 59 of the build.
- **Checked decisions: present_value.py annuity_rate, 3 probes (framer-unit-chk-present-value-annuity-rate):** Merged at minute 61 of the build.
- **Checked decisions: simple_bonds.py bond_coupon_periods, 2 probes (framer-unit-chk-simple-bonds-bond-coupon-periods):** Merged at minute 42 of the build.
- **Checked decisions: utils.py newton_wrapper, 2 probes (framer-unit-chk-utils-newton-wrapper):** Waits on Capability: harness entry point (framer-cap-entry), Capability: unit layer runner and pattern test (framer-cap-unit-runner). Its expected result comes from: doc-17.
- **Checked decisions: zero_curve_bond_price.py par_yld_to_zero, 1 probe (framer-unit-chk-zero-curve-bond-price-par-yld-to-zero):** Merged at minute 35 of the build.
- **Checked decisions: zero_curve_bond_price.py zero_to_par, survivors (framer-unit-chk-zero-curve-bond-price-zero-to-par):** Merged at minute 35 of the build.
- **Checked decisions: present_value.py duration, 1 probe (framer-unit-chk-present-value-duration):** Merged at minute 53 of the build.
- **Skipped: remaining checked-decision groups, key_rates and char-3 (framer-unit-skipped-rest):** Left out of the plan: Twelve writer.py groups wait for the refill as workers free up: make_zero_price_fun (5 crash-only probes), equiv_rate, pvaf and fvaf probes, zero_curve_bond_price and its breakup, npv (3 probes), annuity_pv, annuity_fv, annuity_instalment (4 unreached probes), bond_price and nelson_siegel_zero_rate. key_rates.py at 54% line coverage has no planned bead. char-3, the AssertionError for an unknown daycount, has no intent pick and the stakes don't name it. [utils.dict_to_dataframe](viewer/index.html#explore/code/sut/bond_pricing/utils.py/dict_to_dataframe) has no doc passage, so a test would copy the code. The graph cap of 20 beads is why. With another hour, the refill takes these in writer.py's order, then a key_rates shift test.

## Sources

The run's files behind this page.

| File | Holds |
|---|---|
| [report.md](report.md) | recon's one-screen summary |
| [picks.md](picks.md) | every question put to the user, with the case for each answer |
| [expectations.md](expectations.md) | every rule the project's docs or code imply, with its source and confidence |
| [stakes.md](stakes.md) | the behaviors the user said matter most, in their words |
| [plan.json](plan.json) | the plan: its tasks and which waits on which, as approved |
| [facts.json](docs/facts.json) | every value in this doc, with its source |
| [recon/shape.md](recon/shape.md) | recon's notes on what kind of program it is |
| [recon/map.md](recon/map.md) | recon's notes on how its code is laid out |
| [recon/surface.md](recon/surface.md) | recon's notes on which kinds of test can reach it |
| [recon/tools.md](recon/tools.md) | recon's notes on which test tools fit it |
| [recon/standup.md](recon/standup.md) | recon's notes on installing and starting it |
| [recon/tests.md](recon/tests.md) | recon's notes on running its own tests |
| [recon/coverage.md](recon/coverage.md) | recon's notes on how much code its own tests run |
| [recon/mutation.md](recon/mutation.md) | recon's notes on the first mutant run |
| [recon/slow.md](recon/slow.md) | recon's notes on rerunning its slowest tests |
| [recon/stakes.md](recon/stakes.md) | recon's notes on where a bug would cost most |
| [recon/docs.md](recon/docs.md) | recon's notes on the rules its docs and messages state |

## Terms

- **SUT:** system under test: the project this run built tests for.
- **user:** the person who directed this run. They answered recon's questions, approved the plan and read merges when they chose.
- **recon:** the run's first look at the project, before any test is written: what it is, how it runs and where a bug would cost most.
- **harness:** the new tests this run built, under harness/, run by the one command harness/run.
- **test run:** one run of one test. A test with several input sets runs once per set, so it makes more than one test run.
- **bead:** one planned task in the build, usually one test or one piece of shared test code. Its id is in parentheses.
- **capability:** a bead that builds shared test machinery, like the test runner or a data builder, rather than a test.
- **worker:** one agent building one bead in its own copy of the code.
- **worktree:** a separate copy of the code where one worker builds one bead.
- **merge:** adding one finished bead to the main branch, the shared copy every later bead builds on.
- **main:** the shared branch of the code that each finished bead merges into.
- **layer:** a group of tests by how they reach the code: unit, component, api or e2e, cheapest first.
- **unit:** a test that calls one function directly.
- **component:** a test that drives one part of the project through its own code, with real data.
- **api:** a test that calls the project's network interface, as another program would.
- **e2e:** end to end: the top layer, the test closest to how people use the project. For a library, a test over its public functions.
- **property test:** a test that feeds many generated inputs to a function and checks a rule that must always hold.
- **shape:** what kind of program the project is, such as a library, a command-line tool or a server.
- **stand-up:** installing the project and starting it so tests can reach it.
- **coverage:** the share of the project's code lines or branches that some test runs.
- **branch:** one way through an if, a loop or a condition.
- **maturity:** how far the project's own tests go: none, thin, mature or unknown, from their coverage.
- **thin:** a maturity rating: the project's own tests run too little of the code to rely on.
- **risk module:** a file where recon's risk review says a bug would cost most.
- **risk area:** a part of the code where a bug would cost most, as recon's risk review ranks them.
- **stake:** a behavior the user said matters most, by number, as stake 1.
- **hotspot:** a file that past commits fixed bugs in often, so new bugs are likely there too.
- **bug fixes:** past commits that fixed a bug in a file, counted from the project's history.
- **hole:** code the project's own tests run little or not at all.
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
- **triage:** a short guess at why a mutant lived.
- **stale:** said of a result older than a later merge that could change it.
- **entry:** one rule the project's docs or code imply, with an id like doc-4.
- **doc-:** an id like doc-4 for a rule the project's docs, help text or messages state.
- **char-:** an id like char-3 for a behavior no doc states, recorded as the code does it today.
- **inv-:** an id like inv-1 for a rule that must always hold, reasoned from the domain or from other entries.
- **intent-:** a pick id, as intent-doc-1, for a question to the user about what a doc or the code meant.
- **spec:** a test whose expected result comes from a doc, a message or the user's answer, not from today's code.
- **characterization:** a test that pins what the code does today, with no doc saying it's right.
- **oracle:** where a test's expected result comes from.
- **pick:** a question recon put to the user, with a recommended answer. The user answers it, or it's decided by default.
- **intent pick:** a question to the user about what the code should do, asked before a test pins either side.
- **recommended:** the answer recon suggested for a pick, with its reason.
- **cut:** how far the build goes in its time, as e2e+8unit: one e2e test and 8 unit tests. the user picks it.
- **expected failure:** a test marked to fail today because it records a bug. It turns red when the bug is fixed.
- **strict xfail:** an expected failure that turns red if it ever passes, so a fixed bug gets noticed.
- **xfail:** the test framework's mark for an expected failure: a test that records a bug and fails until the bug is fixed.
- **reserve:** extra beads held back, started only when a worker is free and the time left fits.
- **minute:** minutes count from the start of the build, so minute 12 is twelve minutes in.
- **T+:** minutes since the build started, as T+12.
- **[claude]:** a claim an agent made that no file backs.
- **[user]:** something the user said or wrote.
- **[default]:** a choice recon made with no question asked, which the user can change by saying so.
- **Done:** status word: finished.
- **Passed:** status word: every test in it passed.
- **Found:** status word: a measured result.
- **Risk:** status word: a weak spot worth attention.
- **Stake:** status word: a behavior the user said matters most.
- **Picked:** status word: a pick the user answered.
- **Default:** status word: a choice recon made with no question asked, which the user can change by saying so.
- **Pending:** status word: started or due, not done yet.
- **Unfinished:** status word: started, then not finished by the build's stop.
- **Skipped:** status word: left out on purpose, with the reason in its note.
- **Unknown:** status word: no source states it, or nothing measured it yet.
- **Tested:** status word: a merged test holds the code to it.
- **points:** percentage points: the change between two percents, as 55.6% to 56.6% is about 1 point.
- **venv:** a Python virtual environment: a folder that holds one project's installed packages apart from the system's.
- **hypothesis:** a Python library for property tests: it makes many inputs and checks a rule holds for each.
