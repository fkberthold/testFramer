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
