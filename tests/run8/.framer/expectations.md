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
Claim: readable_to_bytes turns a size with a unit into bytes in powers of 1024, case and space insensitive, so "1MB" is 1048576, "2.5 KB" is 2560 and "512" is 512.
Source: docstring sut/chat_exporter/utility.py:96
Layer: unit
Area: sut/chat_exporter/utility.py
Confidence: high, the docstring names the forms and sut/tests/test_utility.py:43-66 asserts the values

### doc-2 (rank 2) [claude]
Claim: an invalid size raises ValueError, and on the CLI `--split` with a bad value stops with "The value for --split must be pure bytes or use a proper unit (e.g., 1048576 or 1MB)".
Source: docstring sut/chat_exporter/utility.py:104-105
Message: sut/chat_exporter/__main__.py:349 stderr "The value for --split must be pure bytes or use a proper unit (e.g., 1048576 or 1MB)"
Layer: unit
Area: sut/chat_exporter/utility.py
Confidence: medium, the docstring Raises section states it and sut/tests/test_utility.py:68-76 checks it for "100X" and "ABC KB"
Conflict: sut/chat_exporter/utility.py:121-127 a decimal with no unit such as "1.5" passes the regex and raises KeyError '', so parser.error never fires (ran, .framer/logs/docs/utility-run.log) [claude]

### doc-3 (rank 2) [claude]
Claim: safe_name returns a string with only alphanumerics, underscores or hyphens.
Source: docstring sut/chat_exporter/utility.py:866
Layer: unit
Area: sut/chat_exporter/utility.py
Confidence: medium, the docstring Returns section states it (specific: medium, raised one step by the name)
Conflict: sut/chat_exporter/utility.py:874 keeps "." too, so safe_name("a.b c/d!") returns 'a.b-cd' (ran, .framer/logs/docs/utility-run.log) [claude]

### doc-5 (rank 2) [claude]
Claim: --enrich-from-vcards without --default-country-code stops with "When --enrich-from-vcards is provided, you must also set --default-country-code".
Source: sut/README.md:55
Message: sut/chat_exporter/__main__.py:343 stderr "When --enrich-from-vcards is provided, you must also set --default-country-code"
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: high, the README example passes both flags and the help at sut/README.md:246-247 says "Use with --enrich-from-vcards"

### doc-6 (rank 2) [claude]
Claim: an Robot export whose contact database has no contacts warns the user to consider --enrich-from-vcards, and with --enrich-from-vcards set it logs an info line instead.
Source: sut/README.md:51-55
Message: sut/chat_exporter/robot_handler.py:43-44 logging warning "No contacts profiles found in the default database, consider using --enrich-from-vcards for adopting names from exported contacts from Search"
Layer: component
Area: sut/chat_exporter/robot_handler.py
Confidence: medium, the README gives the same advice for an unpopulated contact database

### doc-7 (rank 2) [claude]
Claim: --headline without the '??' placeholder stops with "--headline must contain '??' for replacement.", and '??' is replaced by the chat name.
Source: sut/README.md:221-222
Message: sut/chat_exporter/__main__.py:330 stderr "--headline must contain '??' for replacement."
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: high, the README help and the error message agree

### doc-8 (rank 2) [claude]
Claim: by default the exporter does not render chats with no valid message, and --dont-filter-empty renders them.
Source: sut/README.md:238-240
Layer: e2e
Area: sut/chat_exporter/utility.py
Confidence: medium, the README help states it
Open: get_cond_for_empty at sut/chat_exporter/utility.py:530 filters on chat.hidden=0, not on a message count. Whether "no valid message" means hidden chats is unclear [claude] unverified

### doc-9 (rank 2) [claude]
Claim: get_file_name raises ValueError "Unexpected contact format" for a contact with no "@" (other than the three special IDs), and replaces "/" and "\" in the chat name with "-".
Source: docstring sut/chat_exporter/utility.py:487-499
Layer: unit
Area: sut/chat_exporter/utility.py
Confidence: medium, the docstring Raises section states it (specific: medium, raised by sut/tests coverage of the module)

### doc-10 (rank 2) [claude]
Claim: --no-html with neither -j nor --txt stops with "You must either specify a JSON output file, text file output directory or enable HTML output."
Source: sut/README.md:197-200
Message: sut/chat_exporter/__main__.py:317 stderr "You must either specify a JSON output file, text file output directory or enable HTML output."
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: medium, the README help lists the three outputs and the message states the rule

### char-1 (rank 4) [claude]
Claim: a named group chat (an ID with "-") gets a file name of the group name alone, with no ID, while a named private chat gets "<number>-<name>".
Source: sut/chat_exporter/utility.py:503-506
Ran: get_file_name('123-456@g.us', name='Mum/Dad') printed "('Mum-Dad', 'Mum/Dad')" and get_file_name('85212345678@s.messenger.net', ...) printed "('85212345678-Mum-Dad', 'Mum/Dad')" (.framer/logs/docs/char-1.log)
Layer: unit
Area: sut/chat_exporter/utility.py
Confidence: none, searched the README, the docstring and sut/tests/test_utility.py

### inv-1 (rank 3) [claude]
Claim: two different group chats with the same name must not write to the same output file, so one chat never overwrites another.
Source: domain fact plus char-1
Layer: e2e
Area: sut/chat_exporter/utility.py
Confidence: low, reasoned from char-1, no source states it

### doc-4 (rank 2) [claude]
Claim: giving more than one device type, such as -a with -i, stops with "You must define only one device type."
Source: sut/chat_exporter/__main__.py:312-313
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: medium, the error message states the rule
Conflict: sut/chat_exporter/__main__.py:312 joins the four flags with `and`, so the error fires only when all four are set. validate_args with robot=True hand=True returned with no error (ran, .framer/logs/docs/device-run.log) [claude]

### char-2 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:54 `'will give you the history of your Messenger conversations in HTML '` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_9 changes `'will give you the history of your Whats... -> 'XXwill give you the history of your Wha...` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:54
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-3 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:55 `'and JSON. Robot Backup Crypt12, Crypt14 and Crypt15 supported.',` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_12 changes `'and JSON. Robot Backup Crypt12, Crypt... -> 'XXand JSON. Robot Backup Crypt12, Cry...` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:55
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-4 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:57 `'https://cht.example.dev/docs?dest=osl for all open source licenses.'` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_15 changes `'https://cht.example.dev/docs?dest=osl for... -> 'XXhttps://cht.example.dev/docs?dest=osl f...` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:57
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-5 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:62 `"--debug", dest="debug", default=False, action='store_true',` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_18 changes `"debug" -> None` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:62
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-6 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:66 `device_group = parser.add_argument_group('Device Type')` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_38 changes `'Device Type' -> None` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:66
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-7 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:68 `'-a', '--robot', dest='robot', default=False, action='store_true',` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_44 changes `'robot' -> None` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:68
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-8 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:72 `'-i', '--hand', dest='hand', default=False, action='store_true',` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_68 changes `'hand' -> None` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:72
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-9 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:76 `"-e", "--exported", dest="exported", default=None,` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_92 changes `"exported" -> None` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:76
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-10 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:81 `input_group = parser.add_argument_group('Input Files')` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_109 changes `'Input Files' -> None` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:81
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-11 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:83 `"-w", "--wa", dest="wa", default=None,` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_115 changes `"wa" -> None` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:83
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-12 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:87 `"-m", "--media", dest="media", default=None,` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_133 changes `"media" -> None` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:87
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md

### char-13 (rank 4) [claude]
Claim: sut/chat_exporter/__main__.py:91 `"-b", "--backup", dest="backup", default=None,` keeps its current outcome. Survivor chat_exporter.__main__.x_setup_argument_parser__mutmut_151 changes `"backup" -> None` there and no test fails. [claude] unverified
Source: sut/chat_exporter/__main__.py:91
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc or entry states it. mutants.sh triage searched the SUT's docs, and survivors.py searched expectations.md


### char-component-media-move-1 (rank 4) [claude]
Claim: with -c, chatexporter moves the folder given by -m under the output dir, out/<media>, and the source folder no longer exists.
Source: sut/chat_exporter/__main__.py:596-617
Ran: FRAMER_BEAD=framer-component-media-move harness/run passed test_move_media_puts_media_in_output (.framer/logs/framer-component-media-move-green.3.log)
Layer: component
Area: sut/chat_exporter/__main__.py
Confidence: none, no doc states it. Frank asked to pin today's behavior [frank]
