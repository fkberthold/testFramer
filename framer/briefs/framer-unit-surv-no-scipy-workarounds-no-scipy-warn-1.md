# Brief: framer-unit-surv-no-scipy-workarounds-no-scipy-warn-1
Proves: no_scipy.warn warns once per name, so six calls over three names give 3 warnings.
Oracle: char-4: warn keeps its current outcomes
Break: sut/bond_pricing/no_scipy_workarounds.py:11 changed "not in" to "in"
Fails: test_warn_once_per_name_across_names
Message: assert 0 == 3
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_no_scipy_workarounds_no_scipy_warn_1.py:9-14 resets the warned list and records every warning
- harness/unit/test_survivor_no_scipy_workarounds_no_scipy_warn_1.py:24-26 calls warn six times and asserts 3 warnings and the warned list
Guesses:
- characterization only, no doc says warn should warn once per name [claude]
- an unknown name such as brentq warns with no extra text today, so mutant 4 dies by KeyError [claude]
