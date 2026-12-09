"""One name per quantity, and the person's name as the pages show it.

testFramer-1mq.14. Two cold reads of the quantstats export found one count
under three bases (mutants out of 1607, 1620 and 3074) and tests counted as
22, 31, 24 and 17, with nothing saying why. Each page section now says one
canonical count and shows the others as its breakdown, in the words here,
and check() fails when a canonical count renders as two numbers.

The quantities, each with one fact key:

    gain.mutants.generated  mutants made     every mutant recon wrote
    gain.mutants.ran        mutants run      the ones its first run got to before its time ran out
    gain.mutants.unrun      not run          made but never run, so in no score
    gain.mutants.excluded   left out         run, but equivalent or wording-only
    gain.mutants.scored     mutants scored   run less left out: every kill rate's base
    gain.mutants.no_test    on lines no test runs   scored, and no test ran their line
    trace.tests             tests            test functions the harness holds
    harness.runs            test runs        pytest items: a test runs once per input set
    plan.planned            beads planned    the plan at go, reserve and left out not counted
    beads.total             beads in all     planned, reserve, left out and added
    beads.added             beads added      survivor beads the run added after the plan
    beads.to_build          beads to build   planned, reserve and added: merged + unfinished + in progress
    beads.unfinished        beads unfinished to build, not merged by the stop
    beads.merged            beads merged     planned and reserve beads that merged
    checked.probes          forced changes   one per decision outcome (checked.after.total)
    writer.kills.deliberate distinct probes a merged test catches on purpose, not test and probe rows
    gain.mutants.survived   still survive    behavior mutants a test ran and none failed on, after
    bugs.reported.count     reported bugs    one per bug, beads naming one SUT line merged
    bugs.count              bugs             distinct causes the strict expected failures pin
    bugs.pins               tests that pin a bug   strict expected failures, one test each

user_words (testFramer-1mq.14, [frank 2026-12-09]) turns the person's name
into "the user" on every rendered page. The data keeps its [frank] tag, and
the pages show [user]. data_words does the same for the run's data files
as the export copies them, so a tag such as needs-frank goes out as
needs-user while the run keeps what it stored.
"""
import re

# --- the person ---

NAME = "Frank"
# Where a word starts a sentence, a cell, a heading or a hover.
_START = r"(^|(?<=[.!?]\s)|(?<=\|\s)|(?<=\*\*)|(?<=^-\s)|(?<=^#\s)|(?<=^##\s)|(?<=^###\s)|(?<==\")|(?<=>))"
_TAG = re.compile(r"\[" + NAME.lower() + r"\b")
_POSS_START = re.compile(_START + NAME + r"'s\b", re.M)
_POSS = re.compile(r"\b" + NAME + r"'s\b")
_NAME_START = re.compile(_START + NAME + r"\b", re.M)
_NAME = re.compile(r"\b" + NAME + r"\b")
_LOWER = re.compile(r"(?<![\w.\-\"'/])" + NAME.lower() + r"(?![\w\-\"'])")
# The export holds no file that names the person (testFramer-1mq.14).
PERSON = re.compile(r"(?i)\b" + NAME + r"\b")


def user_words(text):
    """text with the person's name as "the user", and the [frank] tag as [user]."""
    if not text or NAME not in text and NAME.lower() not in text:
        return text
    text = _TAG.sub("[user", text)
    text = _POSS_START.sub(lambda m: m.group(1) + "User's", text)
    text = _POSS.sub("the user's", text)
    text = _NAME_START.sub(lambda m: m.group(1) + "The user", text)
    text = _NAME.sub("the user", text)
    return _LOWER.sub("the user", text)


# user_words leaves the name alone where it reads like an id: joined by a
# hyphen, as needs-frank, or as a quoted value. _JOINED takes the first
# before user_words can make it "needs-the user". _LEFT takes the rest,
# except a word inside a path (after /).
_JOINED = re.compile(r"(?i)(?:(?<=-)" + NAME + r"(?!\w)|(?<![\w/])" + NAME + r"(?=-\w))")
_LEFT = re.compile(r"(?i)(?<![\w/])" + NAME + r"(?!\w)")


def _user(m):
    return "User" if m.group(0)[0].isupper() else "user"


def data_words(text):
    """user_words for a data file the export copies: also needs-frank as needs-user.

    The run's own files keep the tag as stored (testFramer-1mq.14). Only the
    exported copy changes, so the privacy check finds the name nowhere in it.
    Run demo-qs-2's plan.json went out holding needs-frank."""
    if not text or NAME.lower() not in text.lower():
        return text
    return _LEFT.sub(_user, user_words(_JOINED.sub(_user, text)))


# --- mutants ---

def mutant_scope(v):
    """The sentence that says what every mutant count on a page counts, or "" with no count.

    v(key) gives a fact's value or None. One sentence, the same on every page,
    so 3074, 1620, 1607 and 13 always come with their names."""
    g, ran, sc = v("gain.mutants.generated"), v("gain.mutants.ran"), v("gain.mutants.scored")
    if g is None or ran is None or sc is None:
        return ""
    unrun, ex, nt = v("gain.mutants.unrun") or 0, v("gain.mutants.excluded") or 0, v("gain.mutants.no_test")
    out = f"Recon made {g} mutant{'s' if g != 1 else ''}. "
    out += (f"{ran} ran before its time ran out and {unrun} didn't run, so no score counts those. " if unrun
            else ("All of them ran. " if g != 1 else "It ran. "))
    out += (f"Of the {ran} run, {ex} {'is' if ex == 1 else 'are'} left out as equivalent or wording-only, "
            f"so {sc} are scored." if ex else f"All {sc} run are scored.")
    if nt:
        out += f" {nt} of the scored sit on lines no test runs, so they count as not killed."
    return out


# --- the check ---

N = r"(?P<n>\d[\d,]*)"
# (fact key, what it counts, phrasings that name it). A phrasing matches
# only that quantity, so its number must be the fact's value on every page.
CANON = [
    ("gain.mutants.generated", "mutants made", [r"\bmade " + N + r" mutants?\b", r"\b" + N + r" mutants made\b"]),
    ("gain.mutants.ran", "mutants run", [r"\b" + N + r" ran before its time ran out\b", r"\bOf the " + N + r" run\b",
                                         r"\bscored of " + N + r" run\b"]),
    ("gain.mutants.unrun", "mutants not run", [r"\b" + N + r" didn't run\b"]),
    ("gain.mutants.excluded", "mutants left out", [r"\b" + N + r" (?:is|are) left out as equivalent or wording-only\b",
                                                   r"\b" + N + r" left out as equivalent or wording-only\b"]),
    ("gain.mutants.scored", "mutants scored", [r"\bso " + N + r" are scored\b", r"\b" + N + r" scored mutants\b",
                                               r"\bof " + N + r" scored\b", r"\bof " + N + r" mutants\b", r"\bAll " + N + r" run are scored\b",
                                               r"\bMutants killed[^|\n]*\|\s*\d+ of " + N + r"\b"]),
    ("gain.mutants.no_test", "mutants on lines no test runs", [r"\b" + N + r" of the scored sit on lines no test runs\b"]),
    ("trace.tests", "tests", [r"\b" + N + r" new tests\b", r"\b" + N + r" tests in \d+ layers?\b", r"\b" + N + r" tests, \d+ test runs in all\b", r"\bwrote " + N + r" (?:new )?tests\b",
                              r"\bEach of the " + N + r" (?:harness |new )?tests\b", r"\bfrom " + N + r" tests\b",
                              r"\bthe " + N + r" (?:harness |new )?tests are\b", r"\bruns " + N + r" tests\b"]),
    ("harness.runs", "test runs", [r"\b" + N + r" test runs in all\b", r"\bruns? " + N + r" test runs\b"]),
    ("plan.planned", "beads planned", [r"\b" + N + r" (?:tasks \(beads\)|beads|tasks) planned\b",
                                       r"\b" + N + r" planned beads\b", r"\bplanned \| " + N + r" planned\b"]),
    ("beads.total", "beads in all", [r"\b" + N + r" beads in all\b"]),
    ("beads.to_build", "beads to build", [r"\b" + N + r" beads to build\b", r"\bof the " + N + r" (?:beads|tasks) to build\b"]),
    ("beads.unfinished", "beads unfinished", [r"\b" + N + r" beads (?:unfinished|left unfinished|are unfinished)\b",
                                              r"\bwith " + N + r" beads unfinished\b", r"\b" + N + r" not finished by\b"]),
    ("beads.merged", "beads merged", [r"\b" + N + r" (?:tasks|beads) merged\b", r"\b" + N + r" beads have merged\b"]),
    ("checked.probes", "forced changes", [r"\b" + N + r" forced changes\b"]),
    ("beads.added", "beads added", [r"\b" + N + r" (?:survivor )?beads? added\b", r"\b" + N + r" added during the build\b"]),
    ("bugs.count", "bugs", [r"\b" + N + r" (?:real )?bugs\b", r"\bBugs found " + N + r"\b"]),
    ("bugs.pins", "tests that pin a bug", [r"\b" + N + r" harness tests? records? a bug\b",
                                           r"\bpinned by " + N + r" (?:harness )?tests?\b"]),
    # Cold-read panel 2 on demo-qs-2: a row count read as probes, survivors
    # under four bases, a function row in functions, and reports per bead.
    ("writer.kills.deliberate", "distinct probes a merged test catches on purpose",
     [r"\bcaught with its own check: " + N + r"\b", r"\bassert caught after its merge: " + N + r"\b"]),
    ("gain.mutants.survived", "mutants that still survive",
     [r"\b" + N + r" still survive\b", r"\bwith " + N + r" survived a test that ran them\b",
      r"\bSurvivors after the harness: " + N + r" behavior\b"]),
    ("checked.fnprobe.before.deliberate", "function outcomes checked on purpose before",
     [r"\bFunctions \(constant return\) \| " + N + r" of\b",
      r"\bFunction results, each forced to a constant\s*\|?\s*" + N + r" of\b"]),
    ("bugs.reported.count", "bugs a worker reported", [r"\bReported by a worker, not confirmed: " + N + r"\b"]),
]
_CANON = [(k, what, [re.compile(p) for p in pats]) for k, what, pats in CANON]


def page_counts(text):
    """[(fact key, what, number, the words, line)] for each canonical count in plain text."""
    out = []
    for key, what, pats in _CANON:
        for p in pats:
            for m in p.finditer(text):
                out.append((key, what, int(m.group("n").replace(",", "")), m.group(0),
                            text.count("\n", 0, m.start()) + 1))
    return out


def plain(text):
    """Markdown or HTML as the words a reader sees: tags, link targets and emphasis gone."""
    text = re.sub(r"<style.*?</style>", " ", text, flags=re.S)
    text = re.sub(r"<[^>]+>", " ", text)
    text = re.sub(r"\]\([^)\s]*\)", "]", text)
    text = text.replace("**", "").replace("`", "")
    import html
    return re.sub(r"[ \t]+", " ", html.unescape(text))


def check(pages, facts):
    """Problems where a canonical count disagrees with its fact, or with itself across pages.

    pages is {name: text}, markdown or HTML. facts is facts.json's dict.
    A count with no fact still has to agree across every page. Each problem
    is (page, line, message), line 1-based in the page's text."""
    seen, out = {}, []
    for name, text in pages.items():
        for key, what, n, words, line in page_counts(plain(text)):
            seen.setdefault(key, []).append((name, n, " ".join(words.split()), line))
    out += [("facts", 0, msg) for msg in check_facts(facts)]
    for name, text in pages.items():
        out += [(name, line, msg) for line, msg in check_points(plain(text), facts)]
    for key, hits in seen.items():
        f = facts.get(key) or {}
        want = f.get("value")
        what = next(w for k, w, _ in CANON if k == key)
        if isinstance(want, (int, float)) and not isinstance(want, bool):
            for name, n, words, line in hits:
                if n != want:
                    out.append((name, line, f"'{words}' says {n} {what}, and {key} is {want}"))
        elif len({n for _, n, _, _ in hits}) > 1:
            name, _, _, line = hits[0]
            out.append((name, line, f"{key} ({what}) reads " + ", ".join(f"{n} in {p}" for p, n, _, _ in hits)))
    return out


def _v(facts, k):
    v = (facts.get(k) or {}).get("value")
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) else None


def check_facts(facts):
    """Problems where counts that should add up don't, checked on the facts every page renders from.

    Run demo-qs-2's pages said 14 of 76 planned, 65 unfinished and 82 in all,
    which meet only as 76 + 3 added = 79 = 14 + 65. Its branch gain read
    +1.0 points from rounded percents where 13 of 1400 is 0.9. Its module
    mutant table summed to the scored base under a "run" label."""
    out = []
    v = lambda k: _v(facts, k)  # noqa: E731
    tb, m, u = v("beads.to_build"), v("beads.merged"), v("beads.unfinished")
    if None not in (tb, m, u):
        ip, ns = v("beads.in_progress") or 0, v("beads.not_started") or 0
        if m + u + ip + ns != tb:
            out.append(f"beads: {m} merged + {u} unfinished + {ip} in progress + {ns} not started is "
                       f"{m + u + ip + ns}, and beads.to_build is {tb}")
    pl, ad = v("plan.planned"), v("beads.added")
    if None not in (tb, pl, ad) and pl + (v("plan.reserve") or 0) + ad != tb:
        out.append(f"beads: {pl} planned + {v('plan.reserve') or 0} reserve + {ad} added is "
                   f"{pl + (v('plan.reserve') or 0) + ad}, and beads.to_build is {tb}")
    for what in ("lines", "branches"):
        b, a, t, p = (v(f"gain.{what}.{k}") for k in ("before", "after", "total", "points"))
        if None not in (b, a, t, p) and t and round(100.0 * (a - b) / t, 1) != round(p, 1):
            out.append(f"gain.{what}.points is {p}, and {a - b} of {t} {what} is {round(100.0 * (a - b) / t, 1)} points")
    # A module table may list only the risk modules, so its bases sum to at most
    # the scored mutants. Over it, some row counts mutants run, not scored.
    # The survivors list and the mutation run count one set of survivors
    # when the list holds every survivor recon scored.
    sc, b0, nt = v("gain.mutants.scored"), v("gain.mutants.before"), v("gain.mutants.no_test")
    rows, acc = v("survivors.count"), v("survivors.accepted")
    if None not in (sc, b0, nt, rows, acc) and rows - acc == sc - b0 - nt:
        k, tk, new = v("survivors.killed"), v("survivors.test_killed"), v("gain.mutants.all.new")
        if None not in (k, tk, new) and k + tk != new:
            out.append(f"survivors: {tk} killed by their own tests + {k} by others is {k + tk}, and "
                       f"gain.mutants.all.new is {new}")
        sv, gs = v("survivors.survive"), v("gain.mutants.survived")
        if None not in (sv, gs) and sv != gs:
            out.append(f"survivors: {sv} still survive in survivors.tsv, and gain.mutants.survived is {gs}")
    # A line gain's parts add up to it.
    parts = [v("gain.risk_modules.gain"), v("gain.other_files.gain")]
    if None not in parts + [v("gain.lines.delta")] and sum(parts) != v("gain.lines.delta"):
        out.append(f"gain: {parts[0]} in risk modules + {parts[1]} elsewhere is {sum(parts)}, and gain.lines.delta "
                   f"is {v('gain.lines.delta')}")
    # A function row counts outcomes, so the kind rows sum to the all row.
    kinds = [v(f"checked.{k}.before.deliberate") for k in ("fnprobe", "arm", "cond")]
    if None not in kinds + [v("checked.before.deliberate")] and sum(kinds) != v("checked.before.deliberate"):
        out.append(f"checked: function, arm and condition rows sum to {sum(kinds)}, and checked.before.deliberate is "
                   f"{v('checked.before.deliberate')}")
    runs = [v(k) for k in facts if re.fullmatch(r"gain\.mutants\.module\.[^.]+\.run", k)]
    if sc is not None and runs and None not in runs and sum(runs) > sc:
        out.append(f"the per-file mutant bases sum to {sum(runs)}, and gain.mutants.scored is {sc}")
    return out


# "+13 branches, +1.0 points": a points change beside its count, held to the facts.
POINTS = re.compile(r"([+-]?\d+) (lines|branches), ([+-]?\d+(?:\.\d+)?) points\b")


def check_points(text, facts):
    """(line, problem) where a page's points change isn't its fact's."""
    out = []
    for m in POINTS.finditer(text):
        want = _v(facts, f"gain.{m.group(2)}.points")
        if want is not None and float(m.group(3)) != round(want, 1):
            out.append((text.count("\n", 0, m.start()) + 1,
                        f"'{m.group(0)}' says {m.group(3)} points, and gain.{m.group(2)}.points is {want}"))
    return out


def check_explore(tree, facts):
    """Problems where Explore's mutant and test counts disagree with the facts the docs use."""
    out = []

    def v(k):
        return (facts.get(k) or {}).get("value")
    totals = ((tree.get("project") or {}).get("totals") or {}).get("mutants") or {}
    for side, killed in (("before", "gain.mutants.before"), ("after", "gain.mutants.after.lo")):
        m = totals.get(side)
        if not m or v("gain.mutants.scored") is None:
            continue
        scored = m.get("total", 0) - m.get("left_out", 0)
        if scored != v("gain.mutants.scored"):
            out.append(f"Explore: {scored} mutants scored {side}, and gain.mutants.scored is {v('gain.mutants.scored')}")
        if v("gain.mutants.ran") is not None and m.get("total") != v("gain.mutants.ran"):
            out.append(f"Explore: {m.get('total')} mutants run {side}, and gain.mutants.ran is {v('gain.mutants.ran')}")
        if v(killed) is not None and m.get("killed") != v(killed):
            out.append(f"Explore: {m.get('killed')} mutants killed {side}, and {killed} is {v(killed)}")
    for g in (tree.get("project") or {}).get("groups") or []:
        for fl in g.get("files") or []:
            m = ((fl.get("totals") or {}).get("mutants") or {}).get("after")
            stem = (fl.get("path") or "").rsplit("/", 1)[-1].rsplit(".", 1)[0]
            want = v(f"gain.mutants.module.{stem}.run")
            if m and want is not None and m.get("total", 0) - m.get("left_out", 0) != want:
                out.append(f"Explore: {fl.get('path')} has {m.get('total', 0) - m.get('left_out', 0)} mutants scored, "
                           f"and gain.mutants.module.{stem}.run is {want}")
    tests = tree.get("tests")
    if isinstance(tests, list) and tests and v("trace.tests") is not None and len(tests) != v("trace.tests"):
        out.append(f"Explore: {len(tests)} tests, and trace.tests is {v('trace.tests')}")
    return out
