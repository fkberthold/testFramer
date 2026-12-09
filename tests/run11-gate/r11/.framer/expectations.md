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
| doc | 2 | written intent: in-repo docs, project site, human-written specs, help text, error messages, commit messages, the changelog, existing tests and their names, issues and PRs | framer-docs |
| inv | 3 | invariants reasoned from the domain or other entries | framer-docs |
| char | 4 | current behavior, labeled. Specs generated from code rank here. | framer-docs |

The writer of a kind numbers it, one counter per kind. `Source:` is a path and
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

### doc-1 (rank 2) [claude]
Claim: passing more than one device type, such as -a with -i, is refused with "You must define only one device type." and exit 2.
Source: sut/Whatsapp_Chat_Exporter/__main__.py:313
Ran: `wtsexporter --no-banner -a -i -o out1` passed validation and printed "[ERROR] The message database does not exist." exit 6 (.framer/logs/docs/conflict-1.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: medium, the error message states the rule, and help groups -a, -i, -e as "Device Type" (sut/README.md:176-180)
Conflict: sut/Whatsapp_Chat_Exporter/__main__.py:311 joins all four flags with `and`, so the error fires only when -a, -i, -e and --import are all set. -a -i is accepted [claude]

### doc-2 (rank 2) [claude]
Claim: --business works with Android, as `wtsexporter -a --business ...other flags`.
Source: sut/README.md:145-148
Ran: `wtsexporter --no-banner -a --business -o out2` printed "wtsexporter: error: WhatsApp Business is only available on iOS for now." exit 2 (.framer/logs/docs/conflict-2.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: low, the README example shows it, but the help text says "(iOS only)" (sut/README.md:268) and the code refuses it
Conflict: sut/Whatsapp_Chat_Exporter/__main__.py:327-328 refuses -a with --business [claude]

### doc-3 (rank 2) [claude]
Claim: a --date filter before WhatsApp's 2009 release is refused with "WhatsApp was first released in 2009..." and exit 2.
Source: sut/Whatsapp_Chat_Exporter/__main__.py:416
Ran: `wtsexporter --no-banner -a --date '> 2005-01-01 00:00' --date-format '%Y-%m-%d %H:%M'` passed validation, exit 6 (.framer/logs/docs/conflict-3.log). A 2001-06-01 date gave the error, exit 2 (.framer/logs/docs/conflict-3b.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: low, only the message implies 2009 as the cutoff
Conflict: sut/Whatsapp_Chat_Exporter/__main__.py:415 compares against 1009843200, which is 2002-01-01 UTC, so dates from 2002 to 2008 pass [claude]

### doc-4 (rank 2) [claude]
Claim: readable_to_bytes turns "1MB" and "1024KB" into 1048576, and a plain number like "512" into 512 bytes.
Source: docstring sut/Whatsapp_Chat_Exporter/utility.py:96
Ran: `python -I -c "...r('1MB'), r('1024KB'), r('512'), r('1.5 kb')"` printed "1048576 1048576 512 1536" (.framer/logs/docs/doc-rtb.log)
Layer: unit
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: medium, the docstring names the examples and the --split error repeats "1048576 or 1MB" (__main__.py:351)

### doc-5 (rank 2) [claude]
Claim: an invalid --size value exits 2 with "The value for --split must be pure bytes or use a proper unit (e.g., 1048576 or 1MB)".
Source: docstring sut/Whatsapp_Chat_Exporter/utility.py:104
Ran: `wtsexporter --no-banner -a --size 1.5XB` printed that error, exit 2 (.framer/logs/docs/char-size.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: medium, the Raises section names ValueError and __main__.py:351 states the message

### doc-6 (rank 2) [claude]
Claim: --include and --exclude take phone numbers only. A non-numeric value exits 2 with "Enter a phone number in the chat filter."
Source: sut/README.md:234-237
Ran: `wtsexporter --no-banner -a --include 852abc` printed "wtsexporter: error: Enter a phone number in the chat filter. See https://wts.knugi.dev/docs?dest=chat" exit 2 (.framer/logs/docs/char-inc.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: high, the help says "phone number" and the error at __main__.py:380 agrees

### doc-7 (rank 2) [claude]
Claim: an Android export whose contact database has no profiles warns the user to consider --enrich-from-vcards.
Source: sut/README.md:51-55
Message: sut/Whatsapp_Chat_Exporter/android_handler.py:44 logging warning "No contacts profiles found in the default database, consider using --enrich-from-vcards for adopting names from exported contacts from Google"
Layer: component
Area: sut/Whatsapp_Chat_Exporter/android_handler.py
Confidence: medium, the README gives the advice for an unpopulated contact database

### doc-8 (rank 2) [claude]
Claim: --enrich-from-vcards without --default-country-code is refused with "When --enrich-from-vcards is provided, you must also set --default-country-code".
Source: sut/README.md:246-249
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: high, the help says "Use with --enrich-from-vcards" and the error at __main__.py:343 agrees

### doc-9 (rank 2) [claude]
Claim: message text and metadata from a database or an imported JSON are HTML-escaped in the output. Imported data keeps only <a href> and <br>.
Source: commit baeb1f4 "Sanitize legacy imported HTML message data"
Layer: component
Area: sut/Whatsapp_Chat_Exporter/data_model.py
Confidence: high, commits 822d74a "Fix stored XSS via metadata" and a38cc32 made it on purpose, citing GHSA-rfw5-m5mm-hjvx

### doc-10 (rank 2) [claude]
Claim: incremental merge never deletes chat messages or media from the target directory. It only adds new ones.
Source: sut/README.md:252-257
Layer: component
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: medium, the help text states it plainly

### doc-11 (rank 2) [claude]
Claim: --headline without the '??' placeholder is refused with "--headline must contain '??' for replacement."
Source: sut/README.md:221-222
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: high, the help text and the error at __main__.py:330 agree

### inv-1 (rank 3) [claude]
Claim: incremental merge run twice with the same source leaves the target unchanged the second time.
Source: doc-10, a merge that only adds new messages is idempotent
Layer: component
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: medium, follows from doc-10

### char-1 (rank 4) [claude]
Claim: with no --time-offset, the local UTC offset is used, and a negative zone such as New York (UTC-5) becomes +19 hours.
Source: sut/Whatsapp_Chat_Exporter/utility.py:32
Ran: `TZ=America/New_York python -I -c "...print(CURRENT_TZ_OFFSET)"` printed "19.0" (.framer/logs/docs/char-1.log)
Layer: unit
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: none, searched the README help text (only "Offset in hours (-12 to 14)", sut/README.md:230-231), the docstrings and the tests

### char-2 (rank 4) [claude]
Claim: `wtsexporter -a -d msgstore.db -w wa.db -o out -j out.json --time-offset 0` on a legacy-schema Android database with one contact (Alice, 15551230001@s.whatsapp.net, status "busy") and two text messages exits 0. out.json holds one chat keyed by the JID, name "Alice", status "busy", both messages keyed by row id with from_me false then true, data verbatim, timestamp in seconds (1700000000.0) and time "22:13". out/15551230001-Alice.html shows both texts in order, with "<b>" escaped as "&lt;b&gt;".
Source: .framer/logs/plan/char-2/run.sh
Ran: `bash .framer/logs/plan/char-2/run.sh` exit 0, "[INFO] Everything is done!", JSON 916 B, HTML line 367 "Hi Alice &lt;b&gt;bold&lt;/b&gt;" (.framer/logs/plan/char-2/output.log). The legacy schema also needs empty `message`, `jid_map`, `call_log` and `media_hash_thumbnail` tables, since the vCard and calls queries read them (build.py)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/android_handler.py
Stake: area 1
Confidence: none, searched the README usage section and the help text. They say the tool gives "the history of your Whatsapp conversations in HTML and JSON" (sut/README.md:8) and name no output fields

### char-3 (rank 4) [claude]
Claim: `_get_json_files` at sut/Whatsapp_Chat_Exporter/utility.py:284, 287 keeps its current outcomes. Survivors Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_get_json_files__mutmut_12 (`1 -> 2`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_get_json_files__mutmut_2 (`source_dir -> None`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_get_json_files__mutmut_11 (`1 -> None`) change it there and no test fails. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/utility.py:284-287
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-4 (rank 4) [claude]
Claim: `contacts` at sut/Whatsapp_Chat_Exporter/android_handler.py:51, 52, 54, 56 keeps its current outcomes. No test runs it, so Whatsapp_Chat_Exporter.android_handler.x_contacts__mutmut_38 (`False -> True`), Whatsapp_Chat_Exporter.android_handler.x_contacts__mutmut_40 (`not -> ''`), Whatsapp_Chat_Exporter.android_handler.x_contacts__mutmut_56 (`not -> ''`), Whatsapp_Chat_Exporter.android_handler.x_contacts__mutmut_61 (`1 -> 2`) would change it unnoticed. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/android_handler.py:51-56
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/android_handler.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-5 (rank 4) [claude]
Claim: `_has_changes` at sut/Whatsapp_Chat_Exporter/utility.py:366 keeps its current outcomes. Survivors Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_has_changes__mutmut_5 (`True -> False`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_has_changes__mutmut_11 (`True -> False`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_has_changes__mutmut_1 (`merged_data -> None`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_has_changes__mutmut_2 (`True -> None`) change it there and no test fails. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/utility.py:366
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-6 (rank 4) [claude]
Claim: `messages` at sut/Whatsapp_Chat_Exporter/android_handler.py:81, 93, 97, 98 keeps its current outcomes. No test runs it, so Whatsapp_Chat_Exporter.android_handler.x_messages__mutmut_26 (`False -> True`), Whatsapp_Chat_Exporter.android_handler.x_messages__mutmut_48 (`True -> False`), Whatsapp_Chat_Exporter.android_handler.x_messages__mutmut_62 (`False -> True`), Whatsapp_Chat_Exporter.android_handler.x_messages__mutmut_64 (`not -> ''`) would change it unnoticed. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/android_handler.py:81-98
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/android_handler.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-7 (rank 4) [claude]
Claim: `_save_merged_data` at sut/Whatsapp_Chat_Exporter/utility.py:379, 380 keeps its current outcomes. Survivors Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_save_merged_data__mutmut_15 (`not -> ''`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_save_merged_data__mutmut_9 (`self.pretty_print_json -> None`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_save_merged_data__mutmut_13 (`indent=self.pretty_print_json -> ensure_ascii=not self.avoid_encoding_json`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_save_merged_data__mutmut_10 (`not self.avoid_encoding_json -> None`) change it there and no test fails. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/utility.py:379-380
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

