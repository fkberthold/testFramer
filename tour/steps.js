// The guided tour's stops, from layouts/TOUR.json and facts.json (export.py).
window.FRAMER_TOUR = {
 "defines": [
  "coverage",
  "mutant",
  "checked on purpose",
  "oracle",
  "expected failure",
  "gate",
  "planted break",
  "stake",
  "agent",
  "PRESENT"
 ],
 "pages": {
  "report": "index.html",
  "viewer": "framer/viewer/index.html"
 },
 "start": "Take the tour",
 "steps": [
  {
   "anchor": "report:key_numbers",
   "id": "lines",
   "page": "report",
   "route": "top",
   "text": "Line coverage is the share of code lines that some test ran. Before this run, the project's own tests ran 76.1% of its lines. A line can run while no test checks its result, so a high number can hide weak tests.",
   "title": "Start with line coverage"
  },
  {
   "anchor": "report:bases",
   "id": "stricter",
   "page": "report",
   "route": "top",
   "text": "Three measures ask more of a test. Branch coverage counts both ways through each if. A mutant is a copy of the code with one small planted change, and a test kills it by failing. A decision is checked on purpose when forcing it the other way fails a test's own assert. Before this run: branches 42.9%, mutants killed 71.5%, and of the decisions a test ran, 48.9% checked on purpose.",
   "title": "Stricter measures, before"
  },
  {
   "anchor": "report:drivers",
   "id": "oracles",
   "page": "report",
   "route": "why-each-test-exists",
   "text": "An oracle is where a test's expected result comes from, and each new test names its own. Of 86 new tests, 55 cite a rule the project's docs state. 11 cite a rule that must always hold, such as a round trip. 17 pin what the code does today. 5 follow an answer from the user, the person who directed the run.",
   "title": "Where each expected value comes from"
  },
  {
   "anchor": "report:gain",
   "id": "gain",
   "page": "report",
   "route": "measured-gain",
   "text": "Before is the project's own tests. After adds the new ones. Lines went from 76.1% to 93.3%, and branches from 42.9% to 78.6%. Compare how far each one moved.",
   "title": "Before and after, side by side"
  },
  {
   "anchor": "report:gain",
   "id": "mutants",
   "page": "report",
   "route": "measured-gain",
   "text": "Mutants killed went from 71.5% to at least 85.2%, of 1930 mutants counted. Where lines barely move and kills rise, the new tests check code the old ones only ran.",
   "title": "Planted bugs caught"
  },
  {
   "anchor": "report:checked_bars",
   "id": "checked",
   "page": "report",
   "route": "checked-decisions",
   "text": "A script forced each decision the other way and watched the tests. Checked on purpose means a test's own assert failed. Caught by a crash means only an error stopped it, which says less. On purpose: 48.9% before, 63.9% after. By crash after: 49 of 155.",
   "title": "Checked on purpose, or caught by a crash"
  },
  {
   "anchor": "report:bugs",
   "id": "bugs",
   "page": "report",
   "route": "bugs-found",
   "text": "A bug here is code that breaks a stated rule: from its docs, or from what the user said it must do. The run found 8, pinned by 9 tests. Each pin is an expected failure: it fails today without failing the suite, and fails the suite once someone fixes the bug.",
   "title": "Bugs found"
  },
  {
   "anchor": "viewer:test-why",
   "id": "test",
   "page": "viewer",
   "route": "explore/test/harness/unit/checked_present-value-annuity-instalment-breakup/test_breakup.py::test_breakup_instalment_takes_fv_and_terminal_payment",
   "text": "This is the viewer's page for one of those tests. It says why the test exists, what it proves and where its expected value comes from. This one expects: rate 10%, 2 periods, pv 1000, fv 500, terminal_payment 100 gives the level payment on pv plus discounted fv less discounted balloon, 766.67",
   "title": "One bug test, traced"
  },
  {
   "anchor": "viewer:code-line",
   "id": "code",
   "page": "viewer",
   "route": "explore/code/sut/bond_pricing/present_value.py/L688",
   "text": "The test leads here: the marked line in bond_pricing where the code and the rule disagree, as the run's notes record it.",
   "title": "Where the code is wrong"
  },
  {
   "anchor": "report:gates",
   "id": "gate",
   "page": "report",
   "route": "why-each-test-exists",
   "text": "The gate is the scripted checks each change passes before it merges. Each new test must fail on a planted break, a change made to the code on purpose. A test that can't fail never merges. 22 merges went in once their scripted checks passed. The user read 13 before they merged.",
   "title": "The gate: fail first, then merge"
  },
  {
   "anchor": "report:stages",
   "id": "people",
   "page": "report",
   "route": "how-it-was-built",
   "text": "The user, who directed the run, wrote 4 stakes: the behaviors that matter most. They answered 5 of 15 questions about what the code should do, and 10 were decided by default. AI agents, programs that write code, and scripts did the rest: planning, writing tests, every measure and these pages.",
   "title": "What a person decided"
  },
  {
   "anchor": "report:stages",
   "id": "clock",
   "page": "report",
   "route": "how-it-was-built",
   "text": "The build ran on a 90 minute clock. Its last merge landed at minute 74, with 35 merges in all.",
   "title": "Wall time"
  },
  {
   "anchor": "viewer:PRESENT/start-it",
   "id": "run",
   "page": "viewer",
   "route": "PRESENT/start-it",
   "text": "PRESENT is the hand-off doc for the new tests. This section gives the one command that runs them all.",
   "title": "Run the tests yourself"
  },
  {
   "anchor": "report:sources",
   "id": "sources",
   "page": "report",
   "route": "read-further",
   "text": "Each number on these pages is a fact a script read from a file the run wrote, and its link opens that file. That's the end of the tour.",
   "title": "Every number has a source"
  }
 ]
};
