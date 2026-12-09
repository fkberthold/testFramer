# Brief: framer-cap-component-runner
Proves: the component layer runs, and simple_daycount puts simple_bonds in ACT/365 mode, then ISDA mode comes back.
Oracle: none, capability
Break: harness/component/conftest.py:24 replaced the setattr swap with pass
Fails: test_fallback_mode_has_only_simple_and_accrues_act365
Message: AssertionError: assert {'actual/360'
Pattern: harness/component/test_pattern.py
Key lines:
- harness/component/conftest.py:24 swaps the three names with monkeypatch
- harness/component/test_pattern.py:29-30 asserts keys {'simple'}, no_isda True
- harness/component/test_pattern.py:44-45 asserts 'thirty/360', no_isda False after the fixture
Guesses:
- the Verify key 'thirty360' is spelled 'thirty/360' in the module, per the bead note [claude]
- the restore check relies on pytest running the pattern file's tests in file order [claude]
