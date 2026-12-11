# Conventions: a node --test project with a shared helper and a stand-in linter.
STATUS: done
UPDATED: 10:00
Framework: node:test 22
Roots: test/
Test glob: *.test.js
Naming: <module>.test.js files, test() names in plain words
Helpers: shared shapes in test/helpers.js, imported by relative path
Assertions: node:assert/strict, assert.equal
Markers: none
Lint: node scripts/lint.mjs {files} (ran exit 0 on test/shapes.test.js)
Format: none
Entry point: npm test (package.json scripts.test, run 1 exit 0)
Narrow: node --test {files} (run 2 exit 0 on test/shapes.test.js)
CI: none
Map:
harness/unit/ -> test/
harness/support/ -> test/support/
Skip: none
---
The fixture builder copies this file to .framer/conventions.md.
