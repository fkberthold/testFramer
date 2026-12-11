#!/usr/bin/env bash
# Rank the SUT's fix commits as sources of intent, for the history lane.
# usage: history.sh [--root ROOT] [--diffs DIR] <git dir> [<prefix>]
#
# Prints TSV, best first: rank, sha, date, kind, fix_without_test, weak,
# linked, files, tests, functions, subject. history.py beside this file has
# the details. A fix that changed no test ranks first, then the functions
# recon found weak, then a linked issue or pull request, then the newest.
#
#   --root ROOT  the working repo. Its .framer/gain/before.tsv,
#                survivors-before.tsv or mutants-before.tsv rank weak
#                functions higher, read at sut/ under ROOT. Its
#                .framer/history/github.json adds the issues a linked pull
#                request closes.
#   --diffs DIR  write each top row's message and diff to DIR/<sha>.diff
#
# HISTORY_DIFFS (default 40) caps the rows that get a diff and functions.
# On a blobless clone their blobs come in one fetch, and no other blob is
# fetched. HISTORY_MAX caps the rows (default 300), HISTORY_DIFF_LINES the
# lines a diff file keeps (default 400). The summary line goes to stderr.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
exec python3 "$here/history.py" "$@"
