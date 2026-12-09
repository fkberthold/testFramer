"""A pytest plugin that seeds Hypothesis, so a property test runs the same examples each time.

trace.sh loads it in every covers and kills run through PYTEST_PLUGINS, with
this folder on PYTHONPATH. Unseeded, a property test's examples change from
run to run, and so do the mutants it kills (testFramer-own.174). A run with
no Hypothesis installed loads it and nothing changes.
"""


def pytest_configure(config):
    try:
        from hypothesis import settings
    except ImportError:
        return
    # derandomize seeds each test from its own source, and with no database
    # an example saved by an earlier run can't change what this one tries.
    settings.register_profile("trace-seeded", derandomize=True, database=None)
    settings.load_profile("trace-seeded")
