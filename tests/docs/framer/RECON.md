# Recon: kiosk

| Status | Item | Fact | Confirm |
|---|---|---|---|
| **Passed** | Its own test suite | 18 passed, 2 failed: port clash 2 | [coverage](recon/coverage.md) |
| **Done** | Maturity | thin: 70.0% of lines | [coverage](recon/coverage.md#L3) |

- **Its own test suite:** The port clash came from a second run on port 8000.
- **Maturity:** Risk modules sit at 50.0%, under the 70% line.

**Why it matters:** the plan aims at the order rules.

## User's answers

None asked yet.

## Shape

A web service.

## Stand-up

It stood up in 1 s.

## Existing tests and coverage

18 passed.

## Maturity and mutation

The suite is thin, and mutation killed 6 of 16.

| Status | Measure | Fact | Confirm |
|---|---|---|---|
| **Found** | Mutation | 6 of 16 killed, 10 survived: no test 10 | [mutation](recon/mutation.md) |

- **Mutation:** Every survivor sits in `order`, at [orders.py:2](../sut/orders.py#L2).

## Doc and code conflicts

None found.

## Stakes and risk areas

Orders move money.

## What does the stakeholder mean?

One behavior in one risk area: 1 spec, 0 characterization, 0 intent picks.

| Status | Area | Intended behavior | Confidence | Kind | Confirm |
|---|---|---|---|---|---|
| **Found** | Orders | An order over 5 is refused (doc-1) | high | spec | [orders.py:2](../sut/orders.py#L2) |

- **Orders:** The error message names the limit, and the docs say the same.

## From history

None found.

## Draft plan

The One-command runner (cap-entry) comes first, then the Buy test (e2e).

## Sources

| File | Holds |
|---|---|
| [report.md](recon/coverage.md) | the summary |

## Terms

- **bead:** One work item in the plan.
