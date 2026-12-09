# Build: kiosk harness

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **Passed** | Buy test (e2e) | 1 test, exit 0 | [gain.md](gain.md) |
| **Done** | Coverage gain | 70.0% before, 90.0% after, 60.0% alone | [gain.md](gain.md) |

- **Buy test (e2e):** It buys one item and checks the balance by SQL.
- **Coverage gain:** The new lines are the quantity cap in [orders.py:2-3](../sut/orders.py#L2-L3).

**Why it matters:** the order rules now have a test.

## Bead graph

Two beads.

## Harness layers

One layer.

## Beads

Two merged.

## Read queue

No test merged on its own yet.

## Seen failing

One break went red: wrong balance 1.

## Tests, key lines

None yet.

## Shared setups

One.

## Coverage gain

The harness adds 2 lines: 70.0% before, 90.0% after.

### Per risk module

No risk modules.

### Mutation on the risk modules

No mutation baseline.

## Why each test exists

Measured at wrap.

## Gaps and skips

None.

## Reserve

No reserve beads.

## Merge timeline

Two merges.

## Sources

| File | Holds |
|---|---|
| [gain.md](gain.md) | what the harness added |

## Terms

- **e2e:** The end-to-end layer.
