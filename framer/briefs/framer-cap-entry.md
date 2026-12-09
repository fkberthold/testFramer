# Brief: framer-cap-entry
Proves: harness/run runs every present layer and exits 0 only when all pass.
Oracle: none, capability
Break: harness/unit/run:2 added a layer that exits 1
Fails: unit
Message: harness: FAIL, 1 of 1 layers failed: unit.
Key lines:
- harness/run:69 --list prints the present layers and exits 0
- harness/run:273 records a layer that failed
- harness/run:289 prints the failure summary and exits 1
Guesses:
- none, the files are the template copied unchanged
