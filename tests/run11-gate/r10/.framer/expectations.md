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
Claim: giving more than one device type, such as `-a -i`, stops with the error "You must define only one device type." and exit 2.
Source: sut/Whatsapp_Chat_Exporter/__main__.py:313
Ran: `wtsexporter --no-banner -a -i` printed "[ERROR] The message database does not exist..." and exit 6 (.framer/logs/docs/c1.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: medium, the error message states the rule, and help groups -a, -i, -e as "Device Type" (sut/README.md:182-185)
Conflict: sut/Whatsapp_Chat_Exporter/__main__.py:311 joins the four flags with `and`, so only -a -i -e --import together trip it. `-a -i` passes validation and runs on as Android [claude]

### doc-2 (rank 2) [claude]
Claim: a --date filter before WhatsApp's 2009 release is rejected with "WhatsApp was first released in 2009...".
Source: sut/Whatsapp_Chat_Exporter/__main__.py:416
Ran: `wtsexporter --no-banner -a --date "> 2005-01-01 00:00"` passed validation and exit 6 on the missing db (.framer/logs/docs/c2.log). `--date "> 2000-01-01 00:00"` printed "error: WhatsApp was first released in 2009..." exit 2 (.framer/logs/docs/c3.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: low, only the error's words imply 2009 as the cutoff
Conflict: sut/Whatsapp_Chat_Exporter/__main__.py:415 compares against 1009843200, which is 2002-01-01 UTC, so dates from 2002 to 2008 pass [claude]

### doc-3 (rank 2) [claude]
Claim: --assume-first-as-me must be used together with -e. Using it without -e is an error.
Source: sut/README.md:259
Ran: `wtsexporter --no-banner -i --assume-first-as-me` passed validation and exit 6 on the missing db (.framer/logs/docs/u1.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: low, help text says "must be used together with -e" but does not say misuse errors
Conflict: sut/Whatsapp_Chat_Exporter/__main__.py:309-372 has no check for it. The flag is silently ignored without -e [claude]

### doc-4 (rank 2) [claude]
Claim: Android -k without -b stops with "You must specify the backup file with -b and a key with -k".
Source: sut/README.md:194
Message: sut/Whatsapp_Chat_Exporter/__main__.py:446 logging error "You must specify the backup file with -b and a key with -k"
Ran: `wtsexporter --no-banner -a -k key` printed that error, then "[ERROR] Dependencies of decrypt_backup and/or extract_encrypted_key are not present. For details, see README.md." and exit 3 (.framer/logs/docs/u3.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: medium, help for -b says "must be used together with -k" and the message names the rule
Conflict: sut/Whatsapp_Chat_Exporter/__main__.py:447 returns 1, which handle_decrypt_error at line 511 reads as missing dependencies, so a false second error prints and exit is 3 [claude]

### doc-5 (rank 2) [claude]
Claim: --no-html without -j or --txt stops with "You must either specify a JSON output file, text file output directory or enable HTML output." and exit 2.
Source: sut/Whatsapp_Chat_Exporter/__main__.py:317
Ran: `wtsexporter --no-banner -a --no-html` printed that error, exit 2 (.framer/logs/docs/m5.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: medium, the error states it and help lists --no-html, -j, --txt (sut/README.md:201-205)

### doc-6 (rank 2) [claude]
Claim: --headline without "??" stops with "--headline must contain '??' for replacement." and exit 2.
Source: sut/README.md:221-222
Message: sut/Whatsapp_Chat_Exporter/__main__.py:330 stderr "--headline must contain '??' for replacement."
Ran: `wtsexporter --no-banner -a --headline Hi` printed that error, exit 2 (.framer/logs/docs/m1.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: high, help text and the error agree

### doc-7 (rank 2) [claude]
Claim: --include and --exclude take phone numbers. A non-numeric value stops with "Enter a phone number in the chat filter." and exit 2.
Source: sut/README.md:234-237
Message: sut/Whatsapp_Chat_Exporter/__main__.py:380 stderr "Enter a phone number in the chat filter. See https://wts.knugi.dev/docs?dest=chat"
Ran: `wtsexporter --no-banner -a --include 852abc` printed that error, exit 2 (.framer/logs/docs/m2.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: high, help says "phone number" and the error agrees

### doc-8 (rank 2) [claude]
Claim: --include and --exclude together stop with "Chat inclusion and exclusion filters cannot be used together." and exit 2.
Source: sut/Whatsapp_Chat_Exporter/__main__.py:368
Ran: `wtsexporter --no-banner -a --include 1 --exclude 2` printed that error, exit 2 (.framer/logs/docs/m6.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: medium, the error message states it

### doc-9 (rank 2) [claude]
Claim: --enrich-from-vcards without --default-country-code stops with an error and exit 2.
Source: sut/README.md:43-46
Message: sut/Whatsapp_Chat_Exporter/__main__.py:343 stderr "When --enrich-from-vcards is provided, you must also set --default-country-code"
Ran: `wtsexporter --no-banner -a --enrich-from-vcards x.vcf` printed that error, exit 2 (.framer/logs/docs/m3.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: high, README example pairs both flags and help says "Use with --enrich-from-vcards"

### doc-10 (rank 2) [claude]
Claim: an Android export whose contact database has no profiles warns "consider using --enrich-from-vcards".
Source: sut/README.md:41-42
Message: sut/Whatsapp_Chat_Exporter/android_handler.py:43-44 logging warning "No contacts profiles found in the default database, consider using --enrich-from-vcards for adopting names from exported contacts from Google"
Layer: component
Area: sut/Whatsapp_Chat_Exporter/android_handler.py
Confidence: medium, the README gives the same advice for an unpopulated contact database

### doc-11 (rank 2) [claude]
Claim: --business with -a stops with "WhatsApp Business is only available on iOS for now." and exit 2.
Source: sut/README.md:260
Message: sut/Whatsapp_Chat_Exporter/__main__.py:328 stderr "WhatsApp Business is only available on iOS for now."
Ran: `wtsexporter --no-banner -a --business` printed that error, exit 2 (.framer/logs/docs/m4.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: medium, help says "(iOS only)". README:147 shows `wtsexporter -a --business`, see Open
Open: sut/README.md:147 documents `-a --business` as a usage, which the code rejects

### doc-12 (rank 2) [claude]
Claim: --time-offset accepts whole hours from -12 to 14. 15 is rejected with exit 2.
Source: sut/README.md:229-230
Ran: `wtsexporter --no-banner -a --time-offset 15` printed "invalid choice: '15'", exit 2 (.framer/logs/docs/m7.log)
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: high, help text and the choices range at __main__.py:203 agree

### doc-13 (rank 2) [claude]
Claim: readable_to_bytes turns "1MB" into 1048576, is case and space tolerant, and raises ValueError on an unknown unit such as "100X". The CLI shows it as the --split error.
Source: docstring sut/Whatsapp_Chat_Exporter/utility.py:96
Ran: `wtsexporter --no-banner -a --size 1XB` printed "The value for --split must be pure bytes or use a proper unit (e.g., 1048576 or 1MB)", exit 2 (.framer/logs/docs/u2.log)
Layer: unit
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: high, the docstring's Raises section and sut/tests/test_utility.py:42-76 agree

### inv-1 (rank 3) [claude]
Claim: after --incremental-merge, every chat message and media file that was in the target directory is still there, and the target holds the union of source and target messages.
Source: sut/README.md:243-249, help for --incremental-merge "No chat messages or media will be deleted from the target directory"
Layer: component
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: high, help states it and sut/tests/test_incremental_merge.py covers merging

### doc-14 (rank 2) [claude]
Claim: --incremental-merge without both --source-dir and --target-dir stops with an error and exit 2.
Source: sut/README.md:243-244
Message: sut/Whatsapp_Chat_Exporter/__main__.py:325 stderr "You must specify both --source-dir and --target-dir for incremental merge."
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: high, help text and the error agree

### char-1 (rank 4) [claude]
Claim: `wtsexporter -a` on a msgstore.db with one chat (15551234567@s.whatsapp.net) and three text messages, plus a wa.db naming that contact Alice, exits 0 and writes result.json with one chat keyed by the JID: name "Alice", type "android", and messages "1" to "3" in order, each with its text in `data`, `from_me` false, true, false, `timestamp` in seconds (the database's milliseconds / 1000), `key_id`, `media` false and `meta` false. It also writes one HTML page, 15551234567-Alice.html.
Source: .framer/logs/plan/char-1/run2/run.log
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/android_handler.py
Stake: area 1
Confidence: none. Searched sut/README.md, --help and sut/tests/test_exporter.py. None names a result.json field. `time` ("22:14") follows the local timezone, so a test pins TZ or skips it.
Ran: `wtsexporter --no-banner -a -d msgstore.db -w wa.db -o out -j out/result.json` in .framer/logs/plan/char-1/run2/, exit 0, "Processed 3 messages", "JSON file saved...(1.24 KB)", "Everything is done!". build.py makes the database from the tables and columns android_handler.py's new-schema queries name (20 tables). Output in out/result.json. The first try in .framer/logs/plan/char-1/ failed on missing columns.

### char-2 (rank 4) [claude]
Claim: `validate_args` at sut/Whatsapp_Chat_Exporter/__main__.py:312, 314 keeps its current outcomes. Survivors Whatsapp_Chat_Exporter.__main__.x_validate_args__mutmut_1 (`and -> or`), Whatsapp_Chat_Exporter.__main__.x_validate_args__mutmut_2 (`and -> or`), Whatsapp_Chat_Exporter.__main__.x_validate_args__mutmut_3 (`and -> or`), Whatsapp_Chat_Exporter.__main__.x_validate_args__mutmut_8 (`and -> or`) change it there and no test fails. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/__main__.py:312-314
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-3 (rank 4) [claude]
Claim: `_get_json_files` at sut/Whatsapp_Chat_Exporter/utility.py:284, 287 keeps its current outcomes. Survivors Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_get_json_files__mutmut_12 (`1 -> 2`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_get_json_files__mutmut_2 (`source_dir -> None`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_get_json_files__mutmut_11 (`1 -> None`) change it there and no test fails. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/utility.py:284-287
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-4 (rank 4) [claude]
Claim: `_has_changes` at sut/Whatsapp_Chat_Exporter/utility.py:366 keeps its current outcomes. Survivors Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_has_changes__mutmut_5 (`True -> False`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_has_changes__mutmut_11 (`True -> False`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_has_changes__mutmut_1 (`merged_data -> None`), Whatsapp_Chat_Exporter.utility.xǁIncrementalMergerǁ_has_changes__mutmut_2 (`True -> None`) change it there and no test fails. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/utility.py:366
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/utility.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-5 (rank 4) [claude]
Claim: sut/Whatsapp_Chat_Exporter/__main__.py:203 `"--time-offset", dest="timezone_offset", default=0, type=int, choices=range(-12, 15),` keeps its current outcome. Survivor Whatsapp_Chat_Exporter.__main__.x_setup_argument_parser__mutmut_697 changes `15 -> 16` there and no test fails. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/__main__.py:203
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-6 (rank 4) [claude]
Claim: `validate_args` at sut/Whatsapp_Chat_Exporter/__main__.py:316, 319 keeps its current outcomes. Survivors Whatsapp_Chat_Exporter.__main__.x_validate_args__mutmut_20 (`and -> or`), Whatsapp_Chat_Exporter.__main__.x_validate_args__mutmut_21 (`not -> ''`), Whatsapp_Chat_Exporter.__main__.x_validate_args__mutmut_22 (`not -> ''`), Whatsapp_Chat_Exporter.__main__.x_validate_args__mutmut_27 (`and -> or`) change it there and no test fails. [claude] unverified
Source: sut/Whatsapp_Chat_Exporter/__main__.py:316-319
Layer: e2e
Area: sut/Whatsapp_Chat_Exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

