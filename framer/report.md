STATUS: final 9/9 lanes 19:22
STAND UP:     yes, via uv pip install -e . (library, nothing to keep running)
SUT SHAPE:    library: Python bond pricing, NPV/IRR, zero curves. numpy, pandas, scipy optional
LAYERS LIVE:  e2e yes (property, hypothesis default) / api no / component yes / unit yes
EXISTING:     0 test files, 29 doctests (72 examples) in 5 modules, pytest, unit. 29 pass, 2s
COVERAGE:     trial 76.1% line, risk 87.6%: thin. mutation 1380/1937 killed, meaningful 349/548
STAKES:       [user] values match Excel or closed form. round trips hold. edges never wrong
HOLES:        present_value 128 survivors, no_scipy 152 untested. doc-9 breakup drops fv, +1 more
CUT LINE:     generators, round-trip properties, value tests, 2 mode beads by T+75 [claude]
DECIDE:       cut  e2e+unit | e2e+comp+unit   (rec e2e+comp+unit)
DECIDE:       intent-doc-9  doc | code | ask   (rec doc)
DECIDE:       intent-doc-10  doc | code | ask   (rec code)
DECIDE:       intent-char-1  current | value | ask   (rec value)
DECIDE:       intent-char-2  current | zero | ask   (rec zero)
DEFAULT:      strategy  risk   (thin, 76.1% line, risk 87.6%)
DEFAULT:      tool-e2e  hypothesis   (pure math with round trip invariants)
DEFAULT:      tool-unit  pytest   (SUT has no runner)
DEFAULT:      tool-component  pytest   (SUT has no runner)
DEFAULT:      coverage  pytest-cov   (no SUT edit, no subprocesses)
DEFAULT:      isolation  shared   (library, no state)
NOTE:         doc-11 no conflict: docs lane ran python -I, isda off. With it, 30/360 holds [claude]
