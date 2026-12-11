# Brief format

framer-work writes one brief per bead at `$ROOT/.framer/briefs/<id>.md`
after the red run. Frank reads it while workers run, and the gate shows it
in place of a test bead's diff. So it fits one screen: 30 lines or fewer.
framer-gate's check-brief.sh holds it against the red-run log and the
branch, and flags any mismatch.

- Every field line below is required, spelled as shown.
- `Oracle:` cites entry IDs from the bead's own Oracle line. A capability writes `Oracle: none, capability`.
- `Break:` names the changed file as `path:line`, the same change `red-run.sh` logged.
- `Fails:` is the failing test's name, as the runner printed it.
- `Message:` is a fragment copied from the red log's output, unchanged.
- `Home:` lists where each new file goes in the SUT's repo, from `conventions.py where`, comma separated. `none` when every file stays in harness/.
- `Key lines:` lists 1 to 10 lines in all, as `path:N` or `path:N-M`, in files this bead changed. Usually the assertions.
- `Guesses:` lists what you assumed that no entry or pick says, or `none`.

```
# Brief: framer-api-orders
Proves: an order for 2 widgets totals $30.00, the stake Frank named first.
Oracle: dict-2: the page shows a total of $30.00
Break: sut/app/orders.py:88 set total to 0
Fails: test_total_dict_2
Message: expected 30, got 0
Pattern: harness/api/test_pattern.py
Home: tests/api/test_orders.py
Key lines:
- harness/api/test_orders.py:21 posts the order through the api client
- harness/api/test_orders.py:24-25 asserts status 201 and total 3000 cents
- harness/api/test_orders.py:31 checks the row through the db route
Guesses:
- prices are in cents, as the seed data stores them [claude]
```
