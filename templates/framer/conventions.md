# Conventions: how the SUT's own tests are written, so new tests fit its repo.
# The tests lane rewrites this file whole during recon. Workers read it before
# they write a test, and the gate's conv-check runs each bead's tests by it.
# One `Key: value` line per key, in this order. A note in parentheses may end
# a value. Commands run from sut/, and {files} stands for the new files there.
# Map lines send a harness/ directory to the SUT's own directory, from sut/.
# A filled home-<layer> or home-support pick in picks.md overrides its line.
# `conventions.py check` names a missing or malformed line.
#
# STATUS: pending | running | done | failed <reason>
# UPDATED: <HH:MM>
# Framework: <test framework and version>
# Roots: <their test directories, space separated>
# Test glob: <test file name patterns, space separated>
# Naming: <how files and tests are named>
# Helpers: <where shared setup lives and how it's written>
# Assertions: <how tests assert>
# Markers: <markers, tags or categories and where they're declared, or none>
# Lint: <lint command with {files}, or none>
# Format: <format check command with {files}, or none>
# Entry point: <the command that ran their suite> (<source>, run <n> exit <code>)
# Narrow: <the entry point limited to {files}, or unknown>
# CI: <the CI test command> (<workflow>:<line>), or none
# Map:
# harness/<layer>/ -> <their directory>/
# harness/support/ -> <their helper directory>/
# Skip: <harness paths that stay behind when the tests move, or none>
STATUS: pending
