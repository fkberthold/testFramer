STATUS: done
UPDATED: 19:19
LINE: STAND UP: yes, via uv pip install -e . in devbox venv (1s)
DEFAULT: isolation: shared (library, no services or state to isolate) recon/standup.md
ENV: ready 19:19 python 3.13.18 (.venv), uv 0.13.10 (.devbox), numpy 2.5.5, pandas 3.1.2, scipy 1.18.1
READY: none
STOP: true
---
Finding: none unusual. Dependencies are numpy, pandas, scipy (setup.py install_requires). No lockfile, no dev group.
Finding: isda_daycounters is optional and not on PyPI. It is vendored at <run>/.framer/vendor/isda_daycounters and put on PYTHONPATH by existing lines in .framer/test.env (kept). With them, import of bond_pricing and isda_daycounters raises no warning.
Note: editable install left untracked sut/bond_pricing.egg-info/ (not a tracked file edit).
Steps: devbox add python@3.13 uv@latest plus profile env entries (commit d7d8784).
devbox run -- '. $VENV_DIR/bin/activate && cd sut && uv pip install -e .' exit 0, log .framer/logs/standup-install.log.
Tool paths: python .venv/bin/python, uv .devbox/nix/profile/default/bin/uv.
Proof: with test.env sourced, python imports bond_pricing and isda_daycounters with warnings as errors, exit 0.
No server, no ports, no containers. Tests not run (tests lane owns them).
