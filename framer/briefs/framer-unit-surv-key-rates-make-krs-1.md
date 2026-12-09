# Brief: framer-unit-surv-key-rates-make-krs-1
Proves: make_KRS() indexes maturities 0.5 to 30 by 0.5 and holds one tent column per key rate, plus all and none.
Oracle: char-5: make_KRS keeps its current outcomes, checked against a hand-built linear tent
Break: sut/bond_pricing/key_rates.py:80 krs_points[-1] to krs_points[+1]
Fails: test_make_krs_default_table
Message: ValueError: Length of values (60) does not match length of index (10)
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_key_rates_make_krs_1.py:16-18 tent weight between neighbor key rates, written in the test
- harness/unit/test_survivor_key_rates_make_krs_1.py:33-34 index is 0.5..30 by 0.5 and columns are 2, 5, 10, 30, all, none
- harness/unit/test_survivor_key_rates_make_krs_1.py:35-38 each column equals the tent, all is ones, none is zeros
Guesses:
- characterization only, the docstring gives no values [claude]
- linear interpolation flat past the end points matches what a key rate shift means [claude]
