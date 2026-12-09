# Brief: framer-unit-surv-simple-bonds-make-simple-day-counter-1
Proves: the ACT/365 fallback counts actual days and warns with the exact line "Only 'simple' daycount (basically ACT/365) is available."
Oracle: char-7: _make_simple_day_counter keeps its current outcomes at simple_bonds.py:517, 527
Break: sut/bond_pricing/simple_bonds.py:527 prefixed the warning line with XX (mutant 15)
Fails: test_simple_day_counter_warns_only_simple_is_available
Message: assert "Only 'simple' daycount (basically ACT/365) is available." in ['Module isda_daycounters is not installed.', "XXOnly 'simple' daycount (basically ACT/365) is available.", 'To use other daycounts, install isda_daycounters from', 'https://github.com/miradulo/isda_daycounters']
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py:25-26 expected 60 days from toordinal, not the SUT
- harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py:27-31 asserts keys, default, no_isda, day_count and year_fraction 60/365
- harness/unit/test_survivor_simple_bonds_make_simple_day_counter_1.py:43-45 splits the warning into lines and asserts one line equals the sentence exactly
Guesses:
- the warning text is a characterization of today's code, no doc gives it [claude]
