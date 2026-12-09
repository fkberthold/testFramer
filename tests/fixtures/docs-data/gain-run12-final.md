# Coverage gain

The harness adds 337 lines, +13.9 points: 30.8% before, 44.8% after.

| Run | Lines | Percent |
|---|---|---|
| Before: the SUT's own tests | 746 of 2419 | 30.8% |
| Harness alone | 864 of 2419 | 35.7% |
| After: both | 1083 of 2419 | 44.8% |
| Gain | +337 lines | +13.9 points |

## Per risk module

| Module | Before | Harness alone | After | Gain |
|---|---|---|---|---|
| `sut/Whatsapp_Chat_Exporter/android_handler.py` | 47 of 501, 9.4% | 224, 44.7% | 224, 44.7% | +177 |
| `sut/Whatsapp_Chat_Exporter/__main__.py` | 128 of 384, 33.3% | 239, 62.2% | 240, 62.5% | +112 |
| `sut/Whatsapp_Chat_Exporter/data_model.py` | 112 of 165, 67.9% | 107, 64.8% | 134, 81.2% | +22 |
| `sut/Whatsapp_Chat_Exporter/ios_handler.py` | 25 of 278, 9.0% | 25, 9.0% | 25, 9.0% | +0 |

## Branches

Branches: 14.6% before, 26.0% after, +11.4 points.

| Run | Branches | Percent |
|---|---|---|
| Before: the SUT's own tests | 134 of 916 | 14.6% |
| Harness alone | 130 of 916 | 14.2% |
| After: both | 238 of 916 | 26.0% |
| Gain | +104 branches | +11.4 points |

## Mutation on the risk modules

Over all 6831 meaningful mutants: before 934 killed, 13.7%. After 1603 to 2536 killed, 23.5% to 37.1%. 587 equivalent or wording-only left out.
The range is what isn't known yet: 357 were due but never ran after, 576 have results from before a later merge reached them. Each could still die.
3739 sit on code no merged test runs, by coverage, so they count as survived. That's the line coverage gap, not missing data.

Where the harness runs: 1603 of 2735 killed, 58.6%, against 934 before, 34.1%. This is the harness's strength on the code it reaches, not the whole score.

| Module | Run in both | Killed before | Killed after | Newly killed |
|---|---|---|---|---|
| `sut/Whatsapp_Chat_Exporter/android_handler.py` | 840 | 0, 0.0% | 265, 31.5% | +265 |
| `sut/Whatsapp_Chat_Exporter/__main__.py` | 1002 | 262, 26.1% | 578, 57.7% | +316 |
| `sut/Whatsapp_Chat_Exporter/data_model.py` | 168 | 100, 59.5% | 126, 75.0% | +26 |
| `sut/Whatsapp_Chat_Exporter/ios_handler.py` | 3 | 0, 0.0% | 0, 0.0% | +0 |
| `sut/Whatsapp_Chat_Exporter/utility.py` (hotspot) | 577 | 430, 74.5% | 492, 85.3% | +62 |
| `sut/Whatsapp_Chat_Exporter/vcards_contacts.py` (hotspot) | 142 | 142, 100.0% | 142, 100.0% | +0 |
| `sut/Whatsapp_Chat_Exporter/android_crypt.py` (hotspot) | 3 | 0, 0.0% | 0, 0.0% | +0 |
| All | 2735 | 934, 34.1% | 1603, 58.6% | +669 |
| Meaningful only | 424 | 129, 30.4% | 223, 52.6% | +94 |

### Tests the mutation runs left out

No harness test was left out of a mutation run.
