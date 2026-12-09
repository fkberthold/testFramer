# Coverage gain

The harness adds 115 lines, +4.8 points: 30.8% before, 35.6% after.

| Run | Lines | Percent |
|---|---|---|
| Before: the SUT's own tests | 746 of 2419 | 30.8% |
| Harness alone | 350 of 2419 | 14.5% |
| After: both | 861 of 2419 | 35.6% |
| Gain | +115 lines | +4.8 points |

## Per risk module

| Module | Before | Harness alone | After | Gain |
|---|---|---|---|---|
| `sut/Whatsapp_Chat_Exporter/android_handler.py` | 47 of 501, 9.4% | 134, 26.7% | 134, 26.7% | +87 |
| `sut/Whatsapp_Chat_Exporter/__main__.py` | 128 of 384, 33.3% | 0, 0.0% | 128, 33.3% | +0 |
| `sut/Whatsapp_Chat_Exporter/data_model.py` | 112 of 165, 67.9% | 101, 61.2% | 128, 77.6% | +16 |
| `sut/Whatsapp_Chat_Exporter/ios_handler.py` | 25 of 278, 9.0% | 0, 0.0% | 25, 9.0% | +0 |

## Branches

Branches: 14.6% before, 18.1% after, +3.5 points.

| Run | Branches | Percent |
|---|---|---|
| Before: the SUT's own tests | 134 of 916 | 14.6% |
| Harness alone | 42 of 916 | 4.6% |
| After: both | 166 of 916 | 18.1% |
| Gain | +32 branches | +3.5 points |

## Mutation on the risk modules

Mutation before: 934 of 6817 killed, 13.7%. After: pending. Wrap's mutation run (mutinc.sh wrap) hasn't finished, so this gives no after score yet. It rewrites gain.md when it ends. Meaningful only: 129 of 1069, 12.1%. 601 equivalent or wording-only left out.
