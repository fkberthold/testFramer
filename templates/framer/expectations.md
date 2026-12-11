# Expectations

The oracle for every test. Append only. Add each entry at the end with one
`cat >> .framer/expectations.md <<'EOF'` command, and never rewrite the file,
since several writers append at once. A correction is a new entry with
`Supersedes: <id>`.

    ### doc-12 (rank 2) [claude]
    Claim: GET /items returns at most `limit` items, 100 by default.
    Source: sut/docs/api.md:42
    Layer: api
    Area: sut/app/items.py
    Stake: stake 1, area 2
    Confidence: medium, the docs state it and no test checks it
    Conflict: sut/app/items.py:31 defaults to 50 [claude]

| Kind | Rank | Source | Appended by |
|---|---|---|---|
| dict | 1 | Frank's walkthrough, or interviewers through Frank | framer-dictate |
| doc | 2 | written intent: in-repo docs, project site, human-written specs, help text, error messages, commit messages, the changelog, existing tests and their names, issues and PRs | framer-docs, and framer-recon-history for commits, issues and PRs |
| inv | 3 | invariants reasoned from the domain or other entries | framer-docs |
| char | 4 | current behavior, labeled. Specs generated from code rank here. | framer-docs |

The writer of a kind numbers it, one counter per kind. framer-recon-history
numbers its `doc` entries from `doc-1001`, so they never meet the docs
lane's. Its entries add `Issue:` (the issue or PR behind a fix),
`Regression:` (whether the fix came with a test) and `Known-bug:` (an open
bug report, for a test expected to fail until the fix lands). `Source:` is a path and
line from the root, `commit <short sha> "<subject>"`, or a URL with its read
date. `Area:` is the code path the claim is about, so RECON.md can group
entries by risk area. `Stake:` follows `Area:` when a stake covers the claim:
`stake <n>` for line n of `.framer/stakes.md`, `area <n>` for the nth ranked
area in `recon/stakes.md`, comma separated. Leave it out when neither names
one. The viewer's stake view links entries through it. `Confidence:` rates how sure the source makes the
intent: high, medium, low or none, then why. A `char` entry the docs lane
writes for a behavior nothing states says `none` and what was searched.
`Layer:` is e2e, api, component or unit. `Conflict:` is a doc and code disagreement, a finding for
Frank. `Open:` is an ambiguity read back and not settled, and an entry with
`Open:` can't back a test. Frank's accepted `dict` entries carry `[agreed]`.
The gate appends `inv` and `char` entries that workers propose. Test code names
its entry IDs. A test backed only by `char` says `Kind: characterization`,
unless Frank's answer to its intent pick states the intent.
