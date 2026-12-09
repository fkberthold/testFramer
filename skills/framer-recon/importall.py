"""Import each module named on the command line, under coverage, for importcov.sh.

usage: python -m coverage run ... importall.py <import root> <module>...

A module that fails to import prints `FAILED-IMPORT: <module>: <error>` and
the rest go on. Each one that imports prints `IMPORTED: <module>`.
"""
import importlib
import os
import sys


def main(argv):
    if len(argv) < 2:
        print(__doc__.split("\n\n")[1], file=sys.stderr)
        return 2
    sys.path.insert(0, os.path.abspath(argv[0]))
    bad = 0
    for mod in argv[1:]:
        try:
            importlib.import_module(mod)
            print("IMPORTED: %s" % mod)
        except BaseException as e:  # noqa: BLE001 - a module may exit or raise anything on import
            bad += 1
            print("FAILED-IMPORT: %s: %s: %s" % (mod, type(e).__name__, str(e).splitlines()[0] if str(e) else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
