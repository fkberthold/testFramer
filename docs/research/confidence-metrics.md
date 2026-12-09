# Confidence metrics for a framer run

Research for testFramer-own.105. Nothing here is built yet. It needs a talk with Frank first.

## Shortlist

Add these, in this order. The first three resist the two ways an agent games a suite: tests with no real assertion, and tests that copy what the code does.

| # | Metric | Buys | Costs |
|---|---|---|---|
| 1 | Per-bead kills on the sampled mutants | each test's worth, measured by a tool, not claimed by its worker | about a minute per bead, I suspect |
| 2 | Claim coverage by oracle rank | how many dict, doc and inv entries a merged test holds | near zero, it parses Oracle lines |
| 3 | Oracle gap per risk module | lines run but not checked, from data the rig already has | near zero |
| 4 | Pseudo-tested functions on risk modules | covered functions whose body can go with no test failing | one mutant per function |
| 5 | Branch coverage before and after | decisions taken both ways, a step past lines | free, the coverage lane records it |
| 6 | Flake reruns of each merged test | proof a green result isn't luck | test time times 3 to 5 |
| 7 | Assertion floor | zero tests with no assertion, or only `is not None` | a static scan, seconds |
| 8 | Risk-weighted gain | gain weighted by bug-fix count per module | a column in gain.sh |
| 9 | Property case counts | how many generated cases each property ran | free with Hypothesis stats |

Don't add these. Checked coverage needs dynamic slicing, and I found no maintained Python tool. MC/DC has no common Python tool either. A full, unsampled mutation run took 4 to 22 minutes a module in the rig's own runs. An LLM grading oracle strength gives a number no file can confirm. Assertion density as a score rewards padding, so it stays a floor (item 7).

## What each metric measures

**Mutation kills (1, 3).** A mutant is a small planted fault. A test kills it when it fails. Mutation score tracks real fault detection better than coverage does (Just 2014, Papadakis 2018), and coverage alone correlates weakly once suite size is held fixed (Inozemtseva 2014). Mutation misses one thing that matters here. A test that copies the code's current output still kills mutants, since a mutant changes that output. LLM-written oracles lean toward actual over expected behavior (Konstantinou 2024). So mutation measures how sensitive a test is, never whether its expected value is right. Item 2 covers that.

Per-test kills come from the tool's kill matrix. PIT has `fullMutationMatrix` (XML only, slow, little documented). Stryker's report schema has `killedBy` and `coveredBy` per mutant, filled when `coverageAnalysis` is `perTest`. mutmut stops at the first killing test, so I couldn't confirm it reports more than one killer. The cheap route avoids the matrix. Run the sampled mutants for the modules a bead touches against that bead's tests alone, and list what died. Go has gremlins and go-mutesting. [claude] unverified for Go per-test output.

The oracle gap is line coverage minus mutation score, per module (the "Mind the Gap" paper, arXiv 2309.02395). A module at 90% lines and 60% killed has a 30 point gap: code that runs and goes unchecked. The rig has both inputs in `gain/`.

**Pseudo-tested functions (4).** Extreme mutation deletes a whole function body. A covered function whose covering tests all still pass is pseudo-tested (Niedermayr 2016). It catches assertion-free tests directly and costs one mutant per function. PIT's Descartes engine does it for Java. In Python, a mutmut sample that spreads one mutant per function (`mutants.sh spread N SEED 1`) is close, though not the same mutant.

**Claim coverage (2).** The share of `dict`, `doc` and `inv` entries that a merged test cites, split by rank, plus the conflicts settled. A test backed only by `char` counts as regression only. This is the one metric here that resists copied oracles, because the expected value comes from a source other than the code. It's gameable by citing an entry the test doesn't check. The gate already shows the entry beside the key lines, so a reader can catch that. Mature teams do the same with requirement IDs on tests: DO-178C traces requirements to tests both ways, and Doorstop, Sphinx-Needs and OpenFastTrace keep the matrix in plain files.

**Branch coverage (5).** coverage.py `--branch`, JaCoCo, Istanbul and `go test -covermode` all report it. It misses oracles the same way lines do. The rig already records it and then drops it.

**Flake reruns (6).** TestGen-LLM kept only tests that passed on repeated runs. Of its candidates, 75% built and 57% passed reliably (Alshahwan 2024). Rerun each merged test 3 times at the gate and 5 at wrap, under `pytest-repeat` or a loop.

**Assertion floor (7).** Test-smell tools flag empty tests and tests with no assertion (tsDetect for Java, PyNose for Python). An AST scan counting `assert`, `pytest.raises` and the layer's assert helpers is enough. It's easy to pad, so it gates at zero and isn't shown as a score.

**Risk-weighted gain (8).** Weight each risk module's gain by its fix count from `hotspots.tsv`. It costs nothing and puts the bug history in the headline.

**Property case counts (9).** `--hypothesis-show-statistics` prints cases run and the share rejected. A property that ran 3 valid cases proves little. Show it only where a property test exists.

## Per-test provenance record

The lightest checkable form is a line of IDs, each of which resolves to a row in a file the rig already writes. The planner fills the why, the tools fill the measures, and the gate checks every ID.

| Field | Where | Filled by | Gate check |
|---|---|---|---|
| `Driver:` | bead description | planner | each ID exists in its file |
| `Oracle:` | bead, brief | planner, worker | exists today |
| `Kind:` | bead | planner | `spec` needs a dict, doc or inv entry |
| `Proves:` | brief | worker | exists today |
| `Break:` | brief | worker, red-run.sh | exists today |
| `Kills:` | brief | a script | matches the kill log |
| `Covers:` | brief | a script | new lines and branches, from the log |
| `Reruns:` | evidence note | a script | `n/n passed` with a log |

`Driver:` takes one or more of these forms, each tied to a file:

- `stake:<n>` for a line in `stakes.md`
- `conflict:<id>` for a settled `conflict-` pick
- `hole:<path>:<range>` for a row in `gaps.tsv`
- `survivor:<mutant id>` for a row in `gaps.tsv`
- `hotspot:<path>` for a row in `hotspots.tsv`
- `dict:<id>` for a dictated flow

check-plan can reject a `Driver:` ID that no file lists, the way it rejects a bad `Target:` today. Test code keeps its rule of naming entry IDs in a name or docstring. Mapping tests to the mutants they kill is the Stryker report model, and the ACH paper uses mutants as the stated reason a test exists.

## Where it shows

**BUILD.md.** The Beads table gains a `Driver` column (`stake 1`, `survivor retry.py:42`) and a `Kills` column (`4 of 9 sampled`). A new section after Coverage gain, `## Confidence`, holds one row per metric: branches before and after, oracle gap per risk module, claims held by rank, pseudo-tested functions, flake reruns, and assertion-free tests (0). Each row links the file behind the number, so `docs-check.py` can hold it to that file.

**PRESENT.md.** "What the harness added" gains rows for Branches, Claims held, and Pseudo-tested functions. A one-line driver tally opens Talking points, as in `12 tests: 4 stakes, 3 survivors, 2 conflicts, 2 holes, 1 hotspot`. Likely questions gains "how did you pick each test", answered from the `Driver` column.

## What the rig already does, and what's missing

Five parts already count:

- red runs prove each test fails on a break
- check-brief holds the brief to the red log
- mutation before and after on the risk sample
- `gaps.tsv` turns survivors and holes into beads
- oracle ranks with `char` labeled

The red run has one weakness. The worker picks its own break, so it can pick a break it knows its test catches. Per-bead kills fix that, since the rig picks the mutants. The gate's `Verify:` rule already guards against a shared call passing in both places.

Missing pieces:

- per-test or per-bead mutant kills
- branch numbers in `gain.md` and the docs
- any flake rerun
- a Driver line naming why each bead exists
- a claim coverage count
- an assertion-free scan

The mutation score at wrap comes from one sample of about 70 mutants in the rig's runs. I think the docs should print the sample size beside the score, since 3 newly killed out of 70 reads very differently from 3 out of 700.

## Sources

Checked by search on 2026-12-03 unless marked.

- Inozemtseva and Holmes, "Coverage Is Not Strongly Correlated with Test Suite Effectiveness," ICSE 2014. [claude] from memory, not rechecked.
- Just et al., "Are Mutants a Valid Substitute for Real Faults in Software Testing?," FSE 2014. [claude] from memory, not rechecked.
- Papadakis et al., "Are Mutation Scores Correlated with Real Fault Detection?," ICSE 2018. [claude] from memory, not rechecked.
- Schuler and Zeller, "Checked Coverage: An Indicator for Oracle Quality," STVR 23(7), 2013. https://www.st.cs.uni-saarland.de/publications/files/schuler-stvr-2013.pdf
- Hossain, Dwyer, Elbaum and Nguyen-Tuong, "Measuring and Mitigating Gaps in Structural Testing," ICSE 2023. https://arxiv.org/abs/2308.00316
- "Mind the Gap: The Difference Between Coverage and Mutation Score Can Guide Testing Efforts," arXiv 2309.02395. Authors not confirmed. https://arxiv.org/abs/2309.02395
- Niedermayr, Juergens and Wagner, "Will My Tests Tell Me If I Break This Code?," CSED 2016. https://arxiv.org/abs/1611.07163
- Petrović, Ivanković, Fraser and Just, "Practical Mutation Testing at Scale" (title shortened), TSE 2021. https://arxiv.org/abs/2102.11378
- Alshahwan et al., "Automated Unit Test Improvement using Large Language Models" (title shortened), FSE 2024. https://arxiv.org/abs/2402.09171
- Foster et al., "Mutation-Guided LLM-based Test Generation" (ACH, title shortened), FSE 2025. 571 tests, 277 of which line coverage alone would have dropped. https://arxiv.org/abs/2501.12862 [claude] first author from memory.
- Konstantinou, Degiovanni and Papadakis, "Do LLMs generate test oracles that capture the actual or the expected program behaviour?," arXiv 2410.21136, 2024. https://arxiv.org/abs/2410.21136
- Mündler, Müller, He and Vechev, "SWT-Bench: Testing and Validating Real-World Bug-Fixes with Code Agents," NeurIPS 2024. Fail-to-pass is the red run's research twin. https://arxiv.org/abs/2406.12952
- Zhong, Raghunathan and Carlini, "ImpossibleBench: Measuring LLMs' Propensity of Exploiting Test Cases," arXiv 2510.20270, 2025. Stronger models special-case code and edit tests more. https://arxiv.org/abs/2510.20270
- PIT `fullMutationMatrix` and test strength: pitusers list. https://groups.google.com/g/pitusers/c/BmtLuzdBo6Q
- Stryker mutant states and `killedBy`: https://github.com/stryker-mutator/mutation-testing-elements/blob/master/docs/mutant-states-and-metrics.md
- Hypothesis statistics: the rig's own `profiles/python.md`, checked 2026-11-26.
- tsDetect (Peruma et al., 2020), PyNose (Wang et al., 2021), Doorstop, Sphinx-Needs, OpenFastTrace, Descartes. [claude] from memory, not rechecked.
- mutmut per-test kill output. [claude] unverified, search found nothing either way.
