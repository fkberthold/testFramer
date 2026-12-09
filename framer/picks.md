# Picks

Determinations for this run, one block per question. framer-recon writes the
blocks from recon evidence. The user answers with one word, and framer-run fills
`Pick:` as `Pick: <word> [user]`, keeping anything longer verbatim. An empty
`Pick:` is open. One filled by the user is never changed.

A pick is only for intent or stakes. An intent pick asks what the code
should do. A doc and code conflict is the intent pick that has a written
claim. A stakes pick is the cut, the strategy or the stand-up. Mechanics get
a default instead: coverage, cleanup, isolation, tool-<layer> and
tool-property. The strategy is a default, risk, unless the suite is mature.
Its `Why:` line gives the maturity class and its numbers. framer-recon fills
a default's `Pick:` as `<rec> [default]` and adds a `Why:` line. The user
overrides one by saying so, as in `strategy gaps`.

A question that survives to be a pick is a hard one, and the user may not know
the SUT's language. So every open pick is a decision brief he can answer
cold:

    ## <key>
    Kind: <intent or stakes>
    Q: <the question in plain words>
    Terms: <each flag, idiom and language term in the question, explained>
    Doc: "<the doc's exact words>" (<path:line>)
    Code: `<the code lines, short>` (<path:line>) <what they do, in plain words>
    Intent: <high, medium or low>. <the evidence of what was meant, with citations>
    Options: <option>, <option>
    If <option>: tests assert <what>. A user sees <what>. Risk: <what>.
    Evidence: <fact> (<lane file or path>)
    Rec: <option> [claude]
    Why: <2 or 3 sentences of reasoning for the rec>
    Unanswered: <what happens if the user doesn't answer>
    Pick:

Doc, Code and Intent are for intent picks. With no written claim, Doc says
`none found` and what was searched. Each option gets one `If` line. A
stakes pick's `If` line says what the plan builds and the risk. A fail-
block keeps its short form: Q, Options, Test, Evidence, Rec and Pick.

framer-plan adds a plan question when a cut item has no oracle
(testFramer-own.171). It's an intent brief with three more lines:
`Asked-by: framer-plan [claude]`, `Need:` for the facts it lacks, and
`Level:` for what the plan delivers now and after the answer. Its options
are current and char, and its Pick starts as `char [default]`, so the build
goes on with a characterization oracle. User's answer upgrades each test
on that entry to spec.

Keys: intent-<entry id>, cut, strategy, standup, fail-<test>, and any
other branch recon finds. Defaults: coverage, cleanup, isolation,
tool-<layer>, tool-property, strategy (none, thin or unknown suite).
Options and Rec come from this run's evidence. An intent pick offers ask, plus doc and code for a conflict, or current and
a word for the other reading when nothing states the intent. ask means no
test pins the behavior until the user asks the people watching. A
fail-<test> block is a test still failing after recon's fixes. Its Test:
line holds the test id. It offers deselect and keep, plus fix when a fix
looks likely. deselect drops the test from every later suite run. Every
pick offers two options or more. Each option is one token without spaces,
so the user can type it.

## tool-e2e
Kind: stakes
Q: Which tool drives the top layer, a property test over the public API?
Options: hypothesis, pytest
Evidence: python.md Property row, SUT has no property tool, 0.17 s trial (recon/tools.md)
Rec: hypothesis [claude]
Why: The pricing math is pure and has invariants such as price to yield round trips. tool-property is the same question.
Pick: hypothesis [default]

## tool-component
Kind: stakes
Q: Which tool runs component tests?
Options: pytest
Evidence: python.md Candidates, 4 tests 0.16 s, no new packages (recon/tools.md)
Rec: pytest [claude]
Why: The SUT has no runner, and pytest fits any Python SUT.
Pick: pytest [default]

## tool-unit
Kind: stakes
Q: Which tool runs unit tests?
Options: pytest
Evidence: python.md Candidates, 12 tests 0.29 s, SUT has no runner (recon/tools.md)
Rec: pytest [claude]
Why: The SUT has no runner, and pytest fits any Python SUT.
Pick: pytest [default]

## isolation
Kind: stakes
Q: Do tests share one SUT or get one each?
Options: shared, per-worktree
Evidence: library, no services and no state (recon/standup.md)
Rec: shared [claude]
Why: Each test imports the library in its own process and nothing persists.
Pick: shared [default]

## coverage
Kind: stakes
Q: How do we measure coverage?
Options: pytest-cov
Evidence: trial 76.1% line, no SUT edit, no subprocesses (recon/coverage.md)
Rec: pytest-cov [claude]
Why: The SUT configures no coverage, and pytest-cov measures the doctest suite with no SUT edit.
Pick: pytest-cov [default]

## strategy
Kind: stakes
Q: Plan top-down from risk, or from the gaps the suite leaves in the risk modules?
Options: risk, gaps
Evidence: MATURITY: thin, 29 tests ran, 76.1% line (373/490), risk modules 87.6% (326/372), mature at 80/70 (recon/coverage.md)
Rec: risk [claude]
Why: thin, 29 tests ran, 76.1% line, risk modules 87.6%, mature at 80/70
Pick: risk [default]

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
If ask: no test asserts fv or terminal_payment in the breakup until the user asks. A user sees no change. Risk: the silent wrong number stays untested.
Evidence: ran `python -I probe.py breakup`: "'Instalment': np.float64(576.1904761904759)" and "instalment pv+fv+tp 766.6666666666662" (.framer/logs/docs/breakup.log)
Rec: doc [claude]
Why: The parameters exist only to be used, and the docstring says what they do. Ignoring them gives a wrong number with no error, which the edge-case stake forbids.
Unanswered: no test pins fv or terminal_payment in the breakup. pv-only tests still run.
Pick: doc. Excel's PPMT and IPMT split the same PMT that takes fv, so the breakup's instalment must equal annuity_instalment with the same pv, fv and terminal_payment. Ignoring them is a silent wrong number, which stake 3 forbids. Pin it as a strict xfail real bug. [user]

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
If ask: no test asserts the coupon-date keys until the user asks. A user sees no change. Risk: low, the dates go untested.
Evidence: ran `python -I probe.py keys`: "'NextCoupon': None, 'PreviousCoupon': None" for years mode and "'NextCoupon': Timestamp('2013-01-01 00:00:00')" for settle 2012-04-15 (.framer/logs/docs/keys.log)
Rec: code [claude]
Why: The line at 190 reads as a typo for "None if settle is None", which line 108 says. Years mode has no calendar, so it can't have coupon dates.
Unanswered: tests follow line 108 and the doctest, as code.
Pick: code. Line 190 reads as a typo for line 108, None if settle is None. Years mode has no calendar, so it has no coupon dates. Excel's COUPNCD and COUPPCD also need a settlement date. Assert dates when settle is given and None when it isn't. [user]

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
If ask: no test asserts duration at a zero yield until the user asks. A user sees nan as today. Risk: nan stays unpinned.
Evidence: ran `python -I probe.py dur0`: "dur yld=0 nan" and "price yld=0 125.0" (.framer/logs/docs/dur0.log)
Rec: value [claude]
Why: Zero-rate duration has a plain closed form, and the price works at zero. The stake asks for a clear answer.
Unanswered: a characterization test pins nan, labeled char.
Pick: value. As yield goes to 0, Macaulay duration tends to the cash-weighted mean time, sum of t times cf over sum of cf, and modified equals Macaulay there. bond_price already works at 0 yield. Pin today's nan as a strict xfail real bug. [user]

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
If ask: no test asserts pv=0 until the user asks. A user sees today's 0.576 payment. Risk: the silent wrong number stays untested.
Evidence: ran `python -I probe.py pv0`: "instalment pv=0 0.5761904761904759" and "periods pv=0 0.010497308216578717" (.framer/logs/docs/pv0.log)
Rec: zero [claude]
Why: A zero loan needs no payment. The stake forbids a wrong number on edge inputs.
Unanswered: a char test pins today's value, labeled char.
Pick: zero. Excel's PMT and NPER with pv 0 and fv 0 give 0: a loan of 0 needs no payment and no periods. pv or 1 treats a given 0 as missing. Pin today's values as strict xfail real bugs. [user]


## cut
Kind: stakes
Q: Which layers do we build in the 75 minutes, and how far?
Terms: e2e here means property tests over the public functions (round trips such as price to yield and back), run with hypothesis. component means tests of one mode switch, such as the no-scipy fallback or ISDA against ACT/365 day counts. unit means value tests of one function against Excel or a closed form.
Options: e2e+unit, e2e+comp+unit
If e2e+unit: the plan builds generators for bond inputs, then round-trip properties (price/yield, par/zero, NPV/IRR, rate conversion), then value tests of each pricing, yield, duration and annuity function. A user gains every stake but the fallback modes. Risk: the no-scipy solver (12% covered) and the day-count switch stay untested.
If e2e+comp+unit: the same, plus 2 component beads, one for the no-scipy solver path and one for ISDA 30/360 against ACT/365. Risk: about 2 fewer value tests land by T+75.
Evidence: 75 min to stop, no stand-up left, library so 1 capability (input generators) plus 1 mode-switch fixture. User's 4 stakes lines, holes no_scipy_workarounds 12%, key_rates 54% (recon/coverage.md, recon/surface.md, .framer/stakes.md)
Rec: e2e+comp+unit [claude]
Why: the user's last stake asks that every decision path be checked, and the two mode switches are the largest untested paths. Two component beads cost little next to the value tests.
Unanswered: the plan builds e2e+comp+unit.
Pick: e2e+comp+unit. Stake 4 asks that every decision path be checked, and the no-scipy solver at 12% and the ISDA day count switch are the biggest untested paths. ISDA date mode is in scope, so test 30/360 against ACT/365 fixed, Excel basis 3. [user]

## intent-char-4
Kind: intent
Q: What should `warn` in sut/bond_pricing/no_scipy_workarounds.py do? No test runs it, and no doc says.
Terms: char-4 is the outcome the worker records from a real run of `warn`.
Doc: none found. survivors.py searched expectations.md.
Code: sut/bond_pricing/no_scipy_workarounds.py:11, 12, 14
Intent: none.
Asked-by: framer-run refill [claude]
Need: what `warn` should give for its usual inputs, and what it should refuse.
Level: unit with a characterization oracle now (char-4), spec once you answer
Options: current, char
If current: framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1 becomes Kind spec on char-4. Risk: it locks in today's behavior.
If char: it stays characterization. Risk: it proves only that the behavior did not change.
Rec: char [claude]
Why: nothing written states what `warn` should do.
Pick: char [default]

## intent-char-5
Kind: intent
Q: What should `make_KRS` in sut/bond_pricing/key_rates.py do? No test runs it, and no doc says.
Terms: char-5 is the outcome the worker records from a real run of `make_KRS`.
Doc: none found. survivors.py searched expectations.md.
Code: sut/bond_pricing/key_rates.py:61, 80, 81
Intent: none.
Asked-by: framer-run refill [claude]
Need: what `make_KRS` should give for its usual inputs, and what it should refuse.
Level: unit with a characterization oracle now (char-5), spec once you answer
Options: current, char
If current: framer-unit-surv-key-rates-make-krs-1 becomes Kind spec on char-5. Risk: it locks in today's behavior.
If char: it stays characterization. Risk: it proves only that the behavior did not change.
Rec: char [claude]
Why: nothing written states what `make_KRS` should do.
Pick: char [default]

## intent-char-9
Kind: intent
Q: What should `my_irr_0` in sut/bond_pricing/no_scipy_workarounds.py do? No test runs it, and no doc says.
Terms: char-9 is the outcome the worker records from a real run of `my_irr_0`.
Doc: none found. survivors.py searched expectations.md.
Code: sut/bond_pricing/no_scipy_workarounds.py:31, 32
Intent: none.
Asked-by: framer-run refill [claude]
Need: what `my_irr_0` should give for its usual inputs, and what it should refuse.
Level: unit with a characterization oracle now (char-9), spec once you answer
Options: current, char
If current: framer-unit-surv-no-scipy-workarounds-my-irr-0-4 becomes Kind spec on char-9. Risk: it locks in today's behavior.
If char: it stays characterization. Risk: it proves only that the behavior did not change.
Rec: char [claude]
Why: nothing written states what `my_irr_0` should do.
Pick: char [default]

## intent-char-10
Kind: intent
Q: What should `bracket_root` in sut/bond_pricing/no_scipy_workarounds.py do? No test runs it, and no doc says.
Terms: char-10 is the outcome the worker records from a real run of `bracket_root`.
Doc: none found. survivors.py searched expectations.md.
Code: sut/bond_pricing/no_scipy_workarounds.py:75, 76
Intent: none.
Asked-by: framer-run refill [claude]
Need: what `bracket_root` should give for its usual inputs, and what it should refuse.
Level: unit with a characterization oracle now (char-10), spec once you answer
Options: current, char
If current: framer-unit-surv-no-scipy-workarounds-bracket-root-37 becomes Kind spec on char-10. Risk: it locks in today's behavior.
If char: it stays characterization. Risk: it proves only that the behavior did not change.
Rec: char [claude]
Why: nothing written states what `bracket_root` should do.
Pick: char [default]
