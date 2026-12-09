# Coverage gain

The harness adds 84 lines, +17.1 points: 76.1% before, 93.3% after.

| Run | Lines | Percent |
|---|---|---|
| Before: the SUT's own tests | 373 of 490 | 76.1% |
| Harness alone | 416 of 490 | 84.9% |
| After: both | 457 of 490 | 93.3% |
| Gain | +84 lines | +17.1 points |

## Per risk module

| Module | Before | Harness alone | After | Gain |
|---|---|---|---|---|
| `sut/bond_pricing/simple_bonds.py` | 78 of 96, 81.2% | 90, 93.8% | 92, 95.8% | +14 |
| `sut/bond_pricing/present_value.py` | 113 of 118, 95.8% | 114, 96.6% | 115, 97.5% | +2 |
| `sut/bond_pricing/zero_curve_bond_price.py` | 113 of 131, 86.3% | 89, 67.9% | 114, 87.0% | +1 |
| `sut/bond_pricing/utils.py` | 22 of 27, 81.5% | 24, 88.9% | 24, 88.9% | +2 |

## Branches

Branches: 42.9% before, 78.6% after, +35.7 points.

| Run | Branches | Percent |
|---|---|---|
| Before: the SUT's own tests | 54 of 126 | 42.9% |
| Harness alone | 85 of 126 | 67.5% |
| After: both | 99 of 126 | 78.6% |
| Gain | +45 branches | +35.7 points |

## Mutation on the risk modules

Recon made 1990 mutants. All of them ran. Of the 1990 run, 60 are left out as equivalent or wording-only, so 1930 are scored.

Over all 1930 scored mutants: before 1380 killed, 71.5%. After 1644 killed, 85.2%.

| Module | Run in both | Killed before | Killed after | Newly killed |
|---|---|---|---|---|
| `sut/bond_pricing/simple_bonds.py` | 453 | 335, 74.0% | 380, 83.9% | +45 |
| `sut/bond_pricing/present_value.py` | 646 | 518, 80.2% | 571, 88.4% | +53 |
| `sut/bond_pricing/zero_curve_bond_price.py` | 491 | 412, 83.9% | 422, 85.9% | +10 |
| `sut/bond_pricing/utils.py` | 57 | 40, 70.2% | 46, 80.7% | +6 |
| `sut/bond_pricing/key_rates.py` (hotspot) | 138 | 75, 54.3% | 105, 76.1% | +30 |
| `sut/bond_pricing/no_scipy_workarounds.py` (hotspot) | 145 | 0, 0.0% | 120, 82.8% | +120 |
| All | 1930 | 1380, 71.5% | 1644, 85.2% | +264 |
| Meaningful only | 548 | 349, 63.7% | 460, 83.9% | +111 |

Survivors after the harness: 286 behavior, 0 documented message, 59 wording-only, 0 likely equivalent, in `gain/survivors-after.tsv`.

### Tests the mutation runs left out

The mutation runs left out 1 harness test after it broke a run's clean baseline, so the after score ran without it and reads low.

| Test | Left out by | Reason |
|---|---|---|
| `harness/e2e/test_cashflow_roundtrips.py::test_npv_at_irr_is_zero` | the job at merge 21 | ass... |

## Checked decisions

Before, the SUT's own tests check on purpose 68 of the 139 decision outcomes they reach, 48.9%. With the harness, 99 of 155, 63.9%. A decision outcome is checked when forcing it the other way fails a test that reached it, and checked on purpose (deliberate) when that failure is an assert or a raises check. 66 more before and 49 more after were caught only by a crash or a timeout (incidental). (checked.py)

| Kind | Before: deliberate of reached | After: deliberate of reached | Incidental before | Incidental after | Unchecked before | Unchecked after | Not reached after | Not measured |
|---|---|---|---|---|---|---|---|---|
| Functions (constant return) | 46 of 86, 53.5% (+40 incidental) | 62 of 92, 67.4% (+30 incidental) | 40 | 30 | 0 | 0 | 2 | 0 |
| Branch arms | 19 of 46, 41.3% (+22 incidental) | 34 of 52, 65.4% (+14 incidental) | 22 | 14 | 5 | 4 | 15 | 0 |
| Conditions in and or or | 3 of 7, 42.9% (+4 incidental) | 3 of 11, 27.3% (+5 incidental) | 4 | 5 | 0 | 3 | 9 | 0 |
| All probes | 68 of 139, 48.9% (+66 incidental) | 99 of 155, 63.9% (+49 incidental) | 66 | 49 | 5 | 7 | 26 | 0 |

### Checked decisions per risk module

| Module | Before: deliberate of reached | After: deliberate of reached | Incidental after | Unchecked after | Not reached after |
|---|---|---|---|---|---|
| `sut/bond_pricing/simple_bonds.py` | 14 of 24, 58.3% (+10 incidental) | 23 of 32, 71.9% (+9 incidental) | 9 | 0 | 3 |
| `sut/bond_pricing/present_value.py` | 30 of 56, 53.6% (+24 incidental) | 37 of 61, 60.7% (+19 incidental) | 19 | 5 | 9 |
| `sut/bond_pricing/zero_curve_bond_price.py` | 15 of 44, 34.1% (+27 incidental) | 30 of 45, 66.7% (+15 incidental) | 15 | 0 | 11 |
| `sut/bond_pricing/utils.py` | 9 of 15, 60.0% (+5 incidental) | 9 of 17, 52.9% (+6 incidental) | 6 | 2 | 3 |

Catches after, by how the first deciding test failed: doctest 68, crash 49, assert 31. 0 probes ran out of the 30s budget and aren't measured. Probes in `.framer/checked/results.tsv`.
