"""A pytest plugin that tells a child Python where the cover run's coverage lives.

trace.sh loads it in every covers run through PYTEST_PLUGINS. When the test
process runs under coverage, it sets FRAMER_COVERAGE_PATH to the folder
coverage imports from. A child that inherits os.environ, such as the SUT's
CLI in another venv, then finds coverage there through the startup hook
trace.sh writes into that venv (testFramer-own.172). In run 9 the CLI ran
from the SUT's venv, which had no coverage, so 7 CLI tests recorded nothing.
"""
import os
import sys


def pytest_configure(config):
    cov = sys.modules.get("coverage")
    path = getattr(cov, "__file__", None)
    if path:
        os.environ["FRAMER_COVERAGE_PATH"] = os.path.dirname(os.path.dirname(os.path.abspath(path)))
