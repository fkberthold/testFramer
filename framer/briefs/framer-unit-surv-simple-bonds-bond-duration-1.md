# Brief: framer-unit-surv-simple-bonds-bond-duration-1
Proves: bond_duration defaults (cpn 0, mat 1, yld 0, face 100) give the Macaulay duration a textbook calc gives.
Oracle: char-11, plus definition Macaulay duration, independent calc
Break: sut/bond_pricing/simple_bonds.py:327 set face default 100 to 101
Fails: test_default_face_sets_redemption_ratio
Message: assert 0.9759747173829307 == 0.9761904761904762
Pattern: harness/unit/test_pattern.py
Key lines:
- harness/unit/test_survivor_simple_bonds_bond_duration_1.py:7-10 Macaulay duration helper, PV weighted mean time
- harness/unit/test_survivor_simple_bonds_bond_duration_1.py:22 zero coupon at 10 pct, default mat, duration 1.0
- harness/unit/test_survivor_simple_bonds_bond_duration_1.py:34-35 par 10 pct coupon, redeem 100, default face, cash flows 5 and 105
- harness/unit/test_survivor_simple_bonds_bond_duration_1.py:38 strict xfail, zero yield gives nan at simple_bonds.py:403
- harness/unit/test_survivor_simple_bonds_bond_duration_1.py:48 all defaults, duration 1.0
Guesses:
- each of the 4 mutants failed the unit layer by hand, only mutant 5 is in the red log [claude]
- zero yield nan is the same bug test_bond_edges.py already marks [claude]
