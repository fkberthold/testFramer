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

## cleanup
Kind: stakes
Q: How do tests clean up the files the CLI writes?
Options: tmp_path-per-test, shared-output-dir
Evidence: the tool writes only into its output folder, and moves media with --move-media (recon/surface.md)
Rec: tmp_path-per-test [claude]
Why: each test gets its own pytest tmp_path, so no test reads another's output.
Pick: tmp_path-per-test [default]

## tool-property
Kind: stakes
Q: Which tool runs property tests over the pure logic?
Options: hypothesis, parametrize
Evidence: no property tool in the SUT. utility, vcards, bplist and number processing are pure logic (recon/tools.md)
Rec: hypothesis [claude]
Why: python.md profile's Property candidate. It adds one test-only package.
Pick: hypothesis [default]

## isolation
Kind: stakes
Q: Do tests share one SUT instance, or does each worktree get its own?
Options: shared, per-worktree
Evidence: no services, ports or state. Each CLI run is its own process (recon/standup.md)
Rec: shared [claude]
Why: there is no running SUT whose state one test could leak to another.
Pick: shared [default]


## intent-doc-1
Kind: intent
Q: When a user passes two device types at once, such as Android and iPhone, should the tool refuse?
Terms: -a means Android, -i means iPhone, -e means an exported chat text file, --import means re-render a JSON export. parser.error prints the message and exits with code 2. `and` is true only if every part is true.
Doc: "You must define only one device type." (sut/Whatsapp_Chat_Exporter/__main__.py:313)
Code: `if args.android and args.ios and args.exported and args.import_json:` (sut/Whatsapp_Chat_Exporter/__main__.py:311) refuses only when all four are set at once.
Intent: medium. The message states the rule, and the help groups -a, -i, -e as one "Device Type" choice (sut/README.md:176-180).
Options: doc, code, ask
If doc: tests assert `-a -i` exits 2 with "You must define only one device type.". A user sees a clear error. Risk: the test fails today and marks a real bug.
If code: tests assert `-a -i` passes validation and goes on to look for the database, exit 6 with "The message database does not exist." A user sees a confusing later error. Risk: locks in a bug.
If ask: no test asserts either side. A user sees no change. Risk: the device check stays untested until Frank asks.
Evidence: ran `wtsexporter --no-banner -a -i -o out1`: "[ERROR] The message database does not exist. You may specify the path to database file with option -d or check your provided path." exit 6 (.framer/logs/docs/conflict-1.log)
Rec: doc [claude]
Why: The message says "only one", which can only mean any two. A check that needs all four is almost surely `and` written where `or` of pairs was meant.
Unanswered: the test asserts the doc side and is marked as expected to fail.

Pick: doc [frank]

## intent-doc-2
Kind: intent
Q: Can a user export WhatsApp Business data from an Android phone with --business?
Terms: --business tells the tool to use WhatsApp Business file names. -a means Android. parser.error prints the message and exits 2.
Doc: "If you are working with WhatsApp Business, add the `--business` flag to the command" and "wtsexporter -a --business ...other flags" (sut/README.md:145-147). The help says "Use Whatsapp Business default files (iOS only)" (sut/README.md:268).
Code: `if args.android and args.business: parser.error("WhatsApp Business is only available on iOS for now.")` (sut/Whatsapp_Chat_Exporter/__main__.py:327-328) refuses Android with --business.
Intent: low. The README example and the help text disagree with each other. The code and the help text agree.
Options: doc, code, ask
If doc: tests assert `-a --business` is accepted. A user follows the README and it works. Risk: the feature does not exist on Android, so the test fails for a missing feature.
If code: tests assert `-a --business` exits 2 with "WhatsApp Business is only available on iOS for now.". A user following the README sees that error. Risk: the README stays wrong.
If ask: no test asserts either side. A user sees no change. Risk: the business flag check stays untested until Frank asks.
Evidence: ran `wtsexporter --no-banner -a --business -o out2`: "wtsexporter: error: WhatsApp Business is only available on iOS for now." exit 2 (.framer/logs/docs/conflict-2.log)
Rec: code [claude]
Why: The help text, the error message and the code all say iOS only, and "for now" marks it as a known limit. The README example looks like a doc slip worth reporting.
Unanswered: the test asserts the code side and the README line goes in the report as a doc bug.

Pick: code [frank]

## intent-doc-3
Kind: intent
Q: What is the earliest date a user can filter on with --date?
Terms: --date filters messages, as "> date" (after) or "< date" (before) or "start - end". 1009843200 is a Unix time, seconds since 1970, and equals 2002-01-01 UTC.
Doc: "WhatsApp was first released in 2009..." (sut/Whatsapp_Chat_Exporter/__main__.py:416)
Code: `if _timestamp < 1009843200: parser.error(...)` (sut/Whatsapp_Chat_Exporter/__main__.py:415, also :392) refuses dates before 2002, not 2009.
Intent: low. Only the message implies 2009 as the cutoff. No doc names a cutoff.
Options: doc, code, ask
If doc: tests assert a date in 2005 exits 2 with the 2009 message. A user filtering on 2005 sees an error. Risk: fails today, and the gap may be a deliberate safety margin.
If code: tests assert a 2005 date passes validation and a 2001 date exits 2 with "WhatsApp was first released in 2009...". A user sees no error for 2002 to 2008. Risk: locks in a message that does not match its rule.
If ask: no test asserts either side. A user sees no change. Risk: the date cutoff stays untested until Frank asks.
Evidence: ran `wtsexporter --no-banner -a --date '> 2005-01-01 00:00' --date-format '%Y-%m-%d %H:%M'`: passed validation, exit 6 (.framer/logs/docs/conflict-3.log). ran the same with 2001-06-01: "wtsexporter: error: WhatsApp was first released in 2009..." exit 2 (.framer/logs/docs/conflict-3b.log)
Rec: code [claude]
Why: Filtering 2002 to 2008 harms nothing since no messages exist then. The cutoff looks like a loose sanity check, so pin the 2001 rejection and the 2005 pass, and report the wording.
Unanswered: the test asserts the code side and the wording goes in the report.

Pick: code [frank]

## intent-char-1
Kind: intent
Q: When a user in a timezone behind UTC, such as New York, runs an export with no --time-offset, which times should the output show?
Terms: --time-offset shifts displayed times by whole hours (-12 to 14). CURRENT_TZ_OFFSET is the tool's guess of the machine's offset. `.seconds` on a negative time span gives the positive remainder of a day, so -5 hours becomes 19 hours.
Doc: none found. Searched the README help text, which says only "Offset in hours (-12 to 14) for time displayed in the output" (sut/README.md:230-231), the docstrings and the commit subjects.
Code: `CURRENT_TZ_OFFSET = datetime.now().astimezone().utcoffset().seconds / 3600` (sut/Whatsapp_Chat_Exporter/utility.py:32) computes the local offset, wrong for zones behind UTC.
Intent: low. No source states the default. The range -12 to 14 implies negative offsets are expected.
Options: current, local, ask
If current: tests assert the offset under TZ=America/New_York is 19.0. A user in New York sees times shifted by +19 hours. Risk: locks in a likely bug.
If local: tests assert the offset under TZ=America/New_York is -5. A user sees local times. Risk: fails today.
If ask: no test asserts the default offset. A user sees no change. Risk: the +19 offset stays untested until Frank asks.
Evidence: ran `TZ=America/New_York python -I -c "from Whatsapp_Chat_Exporter.utility import CURRENT_TZ_OFFSET as o; print(o)"`: "19.0" (.framer/logs/docs/char-1.log)
Rec: local [claude]
Why: An offset of +19 is outside the tool's own allowed range of -12 to 14. That is strong sign it is not meant.
Unanswered: a labeled characterization test pins 19.0 and the report names it a suspected bug.
Pick: local [frank]

## coverage
Kind: stakes
Q: How does the run measure coverage?
Options: pytest-cov+subprocess
Evidence: no coverage configured in the SUT. A rig-side config with coverage 7.18.0 `patch = subprocess` follows the CLI the tests start (recon/coverage.md)
Rec: pytest-cov+subprocess [claude]
Why: no SUT edit, and it measures the wtsexporter subprocesses that the e2e tests start.
Pick: pytest-cov+subprocess [default]

## strategy
Kind: stakes
Q: Plan top-down from risk, or from the gaps the suite leaves in the risk modules?
Options: risk, gaps
Evidence: MATURITY: thin, 76 tests ran, 30.8% line (746/2419), risk modules 34.6% (439/1270), mature at 80/70 (recon/coverage.md)
Rec: risk [claude]
Why: thin, 76 tests ran, 30.8% line, risk modules 34.6%, mature at 80/70
Pick: risk [default]

## cut
Kind: stakes
Q: Which layers, and how far? The tool is a CLI, so the top layer is an invocation: arguments in, then the files, output and exit code that come out.
Terms: e2e here means running wtsexporter on a small Android database built by the test. component means calling one module, such as android_handler, on that same database in process. A capability is shared test setup, like the database builder.
Options: e2e+android, e2e+android+ios
If e2e+android: lands the CLI invoke helper and an Android msgstore.db builder, then the e2e Android export (every message, sender, time, media link in JSON and HTML), then about 6 component and unit tests on android_handler, data_model and utility, plus the intent picks. iOS stays untested. Risk: ios_handler stays at 7%.
If e2e+android+ios: the same, plus an iOS ChatStorage.sqlite builder and 2 iOS tests, in place of about 3 Android component tests. Risk: thinner proof on the top stakes area.
Evidence: 75 min to CHECK_STOP, SUT already up. 2 capabilities (cli invoke, android db builder), a third for iOS. android_handler 7%, ios_handler 7%, android_crypt 15%, data_model 63% (recon/coverage.md). Stakes rank Android extraction first (recon/stakes.md). No sample databases ship with the SUT (recon/surface.md). Plan holds 20 beads or fewer.
Rec: e2e+android [claude]
Why: Android extraction is the top stakes area and is at 7% coverage. Two capabilities fit by CHECK_FIXTURES at T+30, which leaves time for the e2e test by T+45 and component tests after. iOS needs its own schema builder, which costs a third capability.
Unanswered: the plan uses e2e+android.
Pick: e2e+android [frank]

## intent-char-2
Kind: intent
Q: What should an Android export produce for a plain one-to-one text chat?
Terms: JSON is the -j output file. HTML is one page per chat in the -o folder. from_me true means the phone's owner sent it. A JID is WhatsApp's id for a person, the phone number plus "@s.whatsapp.net".
Doc: none found. Searched the README usage section and help text. They say only "the history of your Whatsapp conversations in HTML and JSON" (sut/README.md:8).
Code: `_process_single_message` (sut/Whatsapp_Chat_Exporter/android_handler.py:324) builds each message from the database row.
Intent: low. Nothing states the output fields.
Options: current, char
If current: tests assert char-2's recorded output is right, as spec: one chat per JID with the contact name, every message in order, sender side, text, time and escaped HTML. Risk: a field the tool gets wrong today is locked in.
If char: the same test stays labeled characterization. Risk: a reader can't tell intended output from accident.
Evidence: ran `.framer/logs/plan/char-2/run.sh`, exit 0, both messages in JSON and HTML (.framer/logs/plan/char-2/output.log)
Asked-by: framer-plan [claude]
Need: whether every message, the sender side, the contact name and the local time in char-2 are what a user should see, and which other fields (receipts, replies, media) the export must keep
Level: e2e with a characterization oracle now (char-2), spec once you answer
Rec: char [claude]
Why: Only Frank or the people watching can say the recorded output is the intent. The build goes on either way.
Unanswered: the e2e test stays characterization.
Pick: current [frank]

## intent-char-4
Kind: intent
Q: What should `contacts` in sut/Whatsapp_Chat_Exporter/android_handler.py do? No test runs it, and no doc says.
Terms: char-4 is the outcome the worker records from a real run of `contacts`.
Doc: none found. survivors.py searched expectations.md.
Code: sut/Whatsapp_Chat_Exporter/android_handler.py:51, 52, 54, 56
Intent: none.
Asked-by: framer-run refill [claude]
Need: what `contacts` should give for its usual inputs, and what it should refuse.
Level: e2e with a characterization oracle now (char-4), spec once you answer
Options: current, char
If current: framer-e2e-surv-android-handler-contacts-38 becomes Kind spec on char-4. Risk: it locks in today's behavior.
If char: it stays characterization. Risk: it proves only that the behavior did not change.
Rec: char [claude]
Why: nothing written states what `contacts` should do.
Pick: char [default]

## intent-char-6
Kind: intent
Q: What should `messages` in sut/Whatsapp_Chat_Exporter/android_handler.py do? No test runs it, and no doc says.
Terms: char-6 is the outcome the worker records from a real run of `messages`.
Doc: none found. survivors.py searched expectations.md.
Code: sut/Whatsapp_Chat_Exporter/android_handler.py:81, 93, 97, 98
Intent: none.
Asked-by: framer-run refill [claude]
Need: what `messages` should give for its usual inputs, and what it should refuse.
Level: e2e with a characterization oracle now (char-6), spec once you answer
Options: current, char
If current: framer-e2e-surv-android-handler-messages-26 becomes Kind spec on char-6. Risk: it locks in today's behavior.
If char: it stays characterization. Risk: it proves only that the behavior did not change.
Rec: char [claude]
Why: nothing written states what `messages` should do.
Pick: char [default]
