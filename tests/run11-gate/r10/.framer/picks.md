# Picks

Determinations for this run, one block per question. framer-recon writes the
blocks from recon evidence. Frank answers with one word, and framer-run fills
`Pick:` as `Pick: <word> [frank]`, keeping anything longer verbatim. An empty
`Pick:` is open. One filled by Frank is never changed.

A pick is only for intent or stakes. An intent pick asks what the code
should do. A doc and code conflict is the intent pick that has a written
claim. A stakes pick is the cut, the strategy or the stand-up. Mechanics get
a default instead: coverage, cleanup, isolation, tool-<layer> and
tool-property. The strategy is a default, risk, unless the suite is mature.
Its `Why:` line gives the maturity class and its numbers. framer-recon fills
a default's `Pick:` as `<rec> [default]` and adds a `Why:` line. Frank
overrides one by saying so, as in `strategy gaps`.

A question that survives to be a pick is a hard one, and Frank may not know
the SUT's language. So every open pick is a decision brief he can answer
cold:

    ## <key>
    Kind: <intent or stakes>
    Q: <the question in plain words>
    Terms: <each flag, idiom and language term in the question, explained>
    Doc: "<the doc's exact words>" (<path:line>)
    Code: `<the code lines, short>` (<path:line>) <what they do, in plain words>
    Intent: <high, medium or low>. <the evidence of what was meant, with citations>
    Options: <option>, <option>
    If <option>: tests assert <what>. A user sees <what>. Risk: <what>.
    Evidence: <fact> (<lane file or path>)
    Rec: <option> [claude]
    Why: <2 or 3 sentences of reasoning for the rec>
    Unanswered: <what happens if Frank doesn't answer>
    Pick:

Doc, Code and Intent are for intent picks. With no written claim, Doc says
`none found` and what was searched. Each option gets one `If` line. A
stakes pick's `If` line says what the plan builds and the risk. A fail-
block keeps its short form: Q, Options, Test, Evidence, Rec and Pick.

framer-plan adds a plan question when a cut item has no oracle
(testFramer-own.171). It's an intent brief with three more lines:
`Asked-by: framer-plan [claude]`, `Need:` for the facts it lacks, and
`Level:` for what the plan delivers now and after the answer. Its options
are current and char, and its Pick starts as `char [default]`, so the build
goes on with a characterization oracle. Frank's answer upgrades each test
on that entry to spec.

Keys: intent-<entry id>, cut, strategy, standup, fail-<test>, and any
other branch recon finds. Defaults: coverage, cleanup, isolation,
tool-<layer>, tool-property, strategy (none, thin or unknown suite).
Options and Rec come from this run's evidence. An intent pick offers ask, plus doc and code for a conflict, or current and
a word for the other reading when nothing states the intent. ask means no
test pins the behavior until Frank asks the people watching. A
fail-<test> block is a test still failing after recon's fixes. Its Test:
line holds the test id. It offers deselect and keep, plus fix when a fix
looks likely. deselect drops the test from every later suite run. Every
pick offers two options or more. Each option is one token without spaces,
so Frank can type it.

## tool-property
Kind: stakes
Q: Which tool writes property tests?
Options: hypothesis, none
Evidence: no property tool in the SUT, Python profile candidate (recon/tools.md)
Rec: hypothesis [claude]
Why: It suits pure parsing logic such as phone numbers and vCards, and costs one package.
Pick: hypothesis [default]

## cleanup
Kind: stakes
Q: How do tests clean up what they write?
Options: tmp-per-test, shared-dir
Evidence: the CLI writes only into the -o folder, and --move-media moves inputs (recon/surface.md)
Rec: tmp-per-test [claude]
Why: Tests write files and no store persists. Each test copies its inputs into its own temp folder.
Pick: tmp-per-test [default]

## isolation
Kind: stakes
Q: Do tests share one SUT, or each get their own?
Options: per-worktree, shared
Evidence: no server, each run writes under its own -o folder (recon/standup.md)
Rec: per-worktree [claude]
Why: The CLI keeps no state between runs, so each test runs alone in its own folder.
Pick: per-worktree [default]

## intent-doc-1
Kind: intent
Q: When a user passes both -a (Android) and -i (iOS), should the tool refuse? You choose a source with -a, -i, -e (exported chat) or --import (JSON).
Terms: A flag is an option typed after the command, like -a. `args.android` is True when -a was typed. In Python, `and` is true only when both sides are. `parser.error` prints usage and exits with code 2.
Doc: "You must define only one device type." (sut/Whatsapp_Chat_Exporter/__main__.py:313)
Code: `if args.android and args.ios and args.exported and args.import_json:` (sut/Whatsapp_Chat_Exporter/__main__.py:311) fires only when all four are set, so -a -i runs.
Intent: medium. The error message states the rule, and the README's "Device Type" help group lists each mode alone (sut/README.md:182-185).
Options: doc, code, ask
If doc: tests assert `-a -i` exits 2 with "You must define only one device type." A user sees a clear refusal. Risk: the tests fail today, which exposes a real bug.
If code: tests assert `-a -i` passes the check and runs as Android. A user gets an Android run with no warning. Risk: it locks in a silent wrong-platform export.
If ask: no test asserts either side. A user sees no change. Risk: the mode check goes untested until Frank asks.
Evidence: ran `wtsexporter --no-banner -a -i`: "[ERROR] The message database does not exist. You may specify the path to database file with option -d or check your provided path." exit 6 (.framer/logs/docs/c1.log). sut/__main__.py:313 against sut/__main__.py:311 (expectations doc-1)
Rec: doc [claude]
Why: The message names the rule plainly, and `and` where `or` or a count was meant looks like a slip. No sane reading wants all four flags at once.
Unanswered: it stays open, and no test asserts either side.
Pick: doc [frank]

## intent-doc-4
Kind: intent
Q: When a user gives Android -k without -b, should they see one error naming the missing -b, or also a missing-dependency error?
Terms: -k is the decryption key file or hex key. -b is the encrypted backup file. Exit code 3 means the decryption packages are missing. `return 1` hands the number 1 back to the caller, which reads it as an error code.
Doc: "Path to Android (must be used together with -k)/iOS WhatsApp backup" (sut/README.md:194). Code message: "You must specify the backup file with -b and a key with -k" (sut/Whatsapp_Chat_Exporter/__main__.py:446)
Code: `return 1` (sut/Whatsapp_Chat_Exporter/__main__.py:447), and `if error == 1:` logs "Dependencies ... are not present" then `exit(3)` (sut/Whatsapp_Chat_Exporter/__main__.py:511-514). The same code 1 means two things.
Intent: medium. The help text and the error at __main__.py:446 name only the missing -b.
Options: doc, code, ask
If doc: tests assert one error naming -b and -k, and no dependency message. A user sees only the real cause. Risk: the tests fail today, which exposes a real bug.
If code: tests assert both errors and exit 3. A user is told to install packages they already have. Risk: it locks in a misleading message.
If ask: no test asserts either side. A user sees no change. Risk: the -k without -b path goes untested until Frank asks.
Evidence: ran `wtsexporter --no-banner -a -k key`: "[ERROR] You must specify the backup file with -b and a key with -k" then "[ERROR] Dependencies of decrypt_backup and/or extract_encrypted_key are not present. For details, see README.md." exit 3 (.framer/logs/docs/u3.log)
Rec: doc [claude]
Why: Return code 1 is reused for two meanings. The second message is false here, so it reads as a bug, not intent.
Unanswered: it stays open, and no test asserts either side.
Pick: doc [frank]

## intent-doc-2
Kind: intent
Q: Should a --date filter for 2002 to 2008 be rejected, since the error says WhatsApp started in 2009?
Terms: --date takes "> DATE", "< DATE" or "A - B" and keeps only messages in that range. 1009843200 is a Unix timestamp, seconds since 1970, for 2002-01-01 UTC.
Doc: "WhatsApp was first released in 2009..." (sut/Whatsapp_Chat_Exporter/__main__.py:416)
Code: `if _timestamp < 1009843200:` (sut/Whatsapp_Chat_Exporter/__main__.py:415) rejects only dates before 2002.
Intent: low. Only the error's own words back the 2009 reading.
Options: doc, code, ask
If doc: tests assert a 2005 date exits 2 with the 2009 message. A user with a typo year gets told. Risk: the tests fail today.
If code: tests assert 2002-01-01 is the cutoff, 2005 accepted, 2000 rejected. A user sees an empty filter result for 2005. Risk: low, harmless.
If ask: no test asserts the cutoff. A user sees no change. Risk: the cutoff goes untested until Frank asks.
Evidence: ran `wtsexporter --no-banner -a --date "> 2005-01-01 00:00"`: passed the check, exit 6 on missing db (.framer/logs/docs/c2.log). ran `wtsexporter --no-banner -a --date "> 2000-01-01 00:00"`: "error: WhatsApp was first released in 2009..." exit 2 (.framer/logs/docs/c3.log)
Rec: ask [claude]
Why: The cutoff may be a deliberate safety margin, and the message only a hint. Neither reading harms data.
Unanswered: it stays open, and no test asserts the cutoff.
Pick: code [frank]

## coverage
Kind: stakes
Q: How does the run measure coverage?
Options: pytest-cov+subprocess, pytest-cov
Evidence: no coverage configured in the SUT, CLI tests start subprocesses (recon/coverage.md)
Rec: pytest-cov+subprocess [claude]
Why: It needs no SUT edit and follows the CLI into its subprocesses.
Pick: pytest-cov+subprocess [default]

## strategy
Kind: stakes
Q: Plan top-down from risk, or from the gaps the suite leaves in the risk modules?
Options: risk, gaps
Evidence: MATURITY: thin, 77 tests ran, 30.8% line (746/2419), risk modules 35.8% (533/1487), mature at 80/70 (recon/coverage.md)
Rec: risk [claude]
Why: thin, 77 tests ran, 30.8% line, risk modules 35.8%, mature at 80/70
Pick: risk [default]

## cut
Kind: stakes
Q: Which layers, and how far? The SUT is a CLI, so the top layer runs wtsexporter on input files and checks the output files and exit code.
Terms: e2e here means a real wtsexporter run on a built input database. comp means a component test that calls one module, like the Android handler, on a built database. A capability is shared setup the tests use, such as a helper that builds a small Android msgstore.db.
Options: e2e+4comp, e2e+2comp
If e2e+4comp: the plan builds a CLI run helper and an Android database builder by T+30, then the Android export e2e by T+45, then component tests on Android parsing, the device-type and decryption argument checks, incremental merge and iOS parsing by T+75. Risk: iOS is last and may not land.
If e2e+2comp: the same capabilities and e2e, then component tests on Android parsing and the argument checks only. Risk: merge and iOS stay at 9% and untested by name.
Evidence: 75 min to CHECK_STOP, SUT already up (0 min), 2 capabilities (CLI run, Android DB builder), checkpoints fixtures T+30, e2e T+45, api T+70. No repo sample DB (recon/surface.md). android_handler 9%, ios_handler 9% (recon/coverage.md). Top stakes Android parsing then merge (recon/stakes.md)
Rec: e2e+4comp [claude]
Why: The capabilities are small for a CLI and the SUT is already up, so 4 component areas fit in 75 minutes. iOS comes last and is the one to drop if the run falls behind.
Unanswered: the plan uses the rec, e2e+4comp.
Pick: e2e+4comp [frank]

## intent-gap-android-export
Kind: intent
Q: What should `wtsexporter -a` produce for a small Android chat database with one contact and three text messages?
Terms: msgstore.db is the Android message database. wa.db holds contacts. -j writes result.json, a JSON copy of every chat.
Doc: none found. Searched sut/README.md, --help text and sut/tests/test_exporter.py, which only smokes the CLI.
Code: `android_handler.messages` reads the `message`, `chat` and `jid` tables (sut/Whatsapp_Chat_Exporter/android_handler.py:142-150) into result.json and HTML pages.
Intent: low. The README says it "will give you the history of your Whatsapp conversations in HTML and JSON" (sut/README.md:8) but names no fields.
Asked-by: framer-plan [claude]
Need: which fields result.json must hold per message (sender, time, text, from-me), and whether you can share or dictate a sample export.
Level: skipped now, e2e spec once you answer
Options: current, char
If current: the e2e asserts what a recorded run produces, once a builder can make the database. Risk: it locks in today's output.
If char: the e2e stays characterization once built. Risk: it proves only that output did not change.
Evidence: a 5 minute char run on a hand-built msgstore.db did not finish. The schema joins over 20 tables (.framer/logs/plan/char-1/)
Rec: char [claude]
Why: Nothing written states the output, so the honest level is characterization until you say what you expect.
Unanswered: the happy path stays Skipped.
Pick: current [frank]

## intent-gap-ios-parse
Kind: intent
Q: What should an iOS export produce for a small ChatStorage.sqlite with one chat?
Terms: ChatStorage.sqlite is the iOS message database. ios_handler reads it.
Doc: none found. Searched sut/README.md, --help and sut/tests. No test names iOS.
Code: `ios_handler.messages` (sut/Whatsapp_Chat_Exporter/ios_handler.py) fills the same chat model as Android.
Intent: low. Only the README purpose line covers it (sut/README.md:8).
Asked-by: framer-plan [claude]
Need: which fields an iOS message must keep, and whether iOS matters enough to build a database builder this run.
Level: skipped now, component spec once you answer
Options: current, char
If current: component tests assert a recorded run's output once a builder exists. Risk: it locks in today's output.
If char: they stay characterization. Risk: it proves only that output did not change.
Evidence: ios_handler at 9% line coverage (recon/coverage.md). No iOS builder in the plan.
Rec: char [claude]
Why: The cut put iOS last, and no source states its output.
Unanswered: iOS stays Skipped.
Pick: current [frank]

## intent-char-1
Kind: intent
Q: Is what `wtsexporter -a` wrote for a small Android chat the result.json you mean?
Terms: char-1 is a recorded run. msgstore.db is the Android message database. wa.db holds contacts. result.json is the JSON copy of every chat that -j writes.
Doc: none found. Searched sut/README.md, --help and sut/tests/test_exporter.py.
Code: char-1 recorded one chat keyed by its JID, name "Alice", type "android", and messages "1" to "3" with text in `data`, `from_me`, `timestamp` in seconds and `key_id` (.framer/logs/plan/char-1/run2/out/result.json).
Intent: low. The README promises "HTML and JSON" (sut/README.md:8) and names no fields.
Asked-by: framer-plan [claude]
Need: whether char-1's fields and values are right, mainly `from_me`, `timestamp` in seconds and `sender` null for a one-to-one chat. You picked current on intent-gap-android-export, and your edit asked for characterization, so this settles which.
Level: e2e with a characterization oracle now (char-1), spec once you answer
Options: current, char
If current: framer-e2e becomes Kind spec on char-1. Risk: it locks in today's output.
If char: it stays characterization. Risk: it proves only that output did not change.
Evidence: .framer/logs/plan/char-1/run2/run.log, exit 0, 3 messages processed
Rec: char [claude]
Why: Your edit asked for characterization, and nothing written states the output.
Pick: current [frank]
