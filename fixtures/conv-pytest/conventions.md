# Conventions: a pytest project with a conftest fixture and a stand-in linter.
STATUS: done
UPDATED: 10:00
Framework: pytest 9.0.2
Roots: tests/
Test glob: test_*.py
Naming: test_<module>.py files, test_<behavior> functions
Helpers: fixtures in tests/conftest.py, such as box
Assertions: plain assert
Markers: slow (pyproject.toml [tool.pytest.ini_options])
Lint: python3 scripts/lint.py {files} (ran exit 0 on tests/test_area.py)
Format: python3 scripts/lint.py --format {files} (ran exit 0 on tests/test_area.py)
Entry point: python3 -m pytest -q (run 1 exit 0)
Narrow: python3 -m pytest -q {files} (run 2 exit 0 on tests/test_area.py)
CI: none
Map:
harness/unit/ -> tests/
harness/support/ -> tests/
Skip: none
---
The fixture builder copies this file to .framer/conventions.md.
