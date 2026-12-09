# Brief: framer-cap-unit-runner
Proves: harness/run unit runs pytest over harness/unit/ against this tree's sut/, passes with no tests, and its pattern test catches an fvaf break. fvaf is a unit main's tests don't reach.
Oracle: none, capability
Break: sut/bond_pricing/present_value.py:74 changed (1+r)**n - 1 to (1+r)**(n-1) - 1
Fails: test_fvaf_ten_periods_at_ten_percent
Message: assert 13.57947691 == 15.9374246
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/run:15-16 devbox resets PYTHONPATH, so the runner passes it on, with this tree's sut/ first
- harness/unit/run:20 pytest exit 5 (no tests) counts as a pass
- harness/unit/test_pattern.py:25-26 asserts the doc-1 fvaf value and the closed form computed in the test
- harness/unit/test_pattern.py:37 asserts doc-1's fvaf(r=0, n=10) is 10.0
Guesses:
- pytest 9.2.0 comes from uv run --with, as recon's doctest run did, since the SUT's venv has no pytest [claude]
- harness/unit/requirements.txt is not on Files, so the mutation run gets no pytest pin from this bead [claude]
