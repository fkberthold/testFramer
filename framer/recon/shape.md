STATUS: done
UPDATED: 19:17
LINE: SUT SHAPE: library: Python package bond_pricing with a public function API, no server, no console script, no templates
---
Manifests: sut/pyproject.toml, sut/setup.py (deps numpy, pandas, scipy unless no_scipy is set), sut/docs/requirements.txt.
Server grep: no hits. CLI grep: no hits. Template files: 0.
README: "This package provides bond pricing functions as well as basic NPV/IRR functions."
Top of the pyramid: a property test over the public API contract.
Hotspots: sut/setup.py, simple_bonds.py, zero_curve_bond_price.py, present_value.py, key_rates.py (recon/hotspots.tsv).

## Build output
Untracked, hidden in .git/info/exclude: sut/bond_pricing.egg-info/, sut/bond_pricing/__pycache__/ (standup install, tests lane run). No tracked change.
