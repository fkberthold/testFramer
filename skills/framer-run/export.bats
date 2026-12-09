#!/usr/bin/env bats
# export.py writes a static, read-only copy of a finished run for plain
# hosting, with a manifest, and check proves every link resolves inside it
# and nothing private went out (testFramer-1mq.3).

setup() {
  X="$BATS_TEST_DIRNAME/export.py"
  V="$BATS_TEST_DIRNAME/../../templates/framer/viewer"
  R="$BATS_TEST_TMPDIR/run"
  O="$BATS_TEST_TMPDIR/out"
  mkdir -p "$R/.framer/recon" "$R/.framer/logs/plan" "$R/.framer/viewer/explore/groups" \
    "$R/sut/app" "$R/sut/.github" "$R/harness/e2e"
  printf 'RUN_START=1796613095\n# replay: shifted\nRUN_START=1796751207\n' > "$R/.framer/run.env"
  printf 'SUT_URL=https://github.com/example/app.git\nSUT_COMMIT=66e0161d5388b20b12503598808cc51fa0280a59\n' > "$R/.framer/sut.env"
  echo "tok-1mq3-secret" > "$R/.framer/logs/viewer.token"
  printf 'c1\t2026-12-07T03:00\t-\tgo\n' > "$R/.framer/inbox.tsv"
  printf 'ran %s/sut/app/core.py\nfrom /home/framer/.nix-profile/bin/python\n' "$R" > "$R/.framer/logs/plan/run.log"
  echo "never linked" > "$R/.framer/logs/other.log"
  printf 'def add(a, b):\n    return a + b\n\n\ndef sub(a, b):\n    return a - b\n' > "$R/sut/app/core.py"
  echo "ci" > "$R/sut/.github/ci.yml"
  echo "def test_add(): pass" > "$R/harness/e2e/test_add.py"
  cat > "$R/.framer/recon/stakes.md" <<'EOF'
# Stakes

See [the core](../../sut/app/core.py#L5) and [back](../RECON.md#shape).
EOF
  cat > "$R/.framer/RECON.md" <<EOF
# Recon

## Shape

| Item | Fact |
| --- | --- |
| core | [core.py](../sut/app/core.py#L1-L2), [map](viewer/index.html#explore/file/core.py) |

Read [stakes](recon/stakes.md), [the run log](logs/plan/run.log) and [upstream](https://github.com/example/app).
Missing: [gone](recon/gone.md), [a dir](../sut/app), [ci](../sut/.github/ci.yml), [token](logs/viewer.token).
Outside: [abs]($R/sut/app/core.py) and [etc](/etc/passwd).
Code: \`[not a link](nowhere.md)\` stays.

\`\`\`
[also not](nowhere.md)
\`\`\`
EOF
  printf '# Build\n\nSee [RECON](RECON.md#shape) and [the test](../harness/e2e/test_add.py).\n' > "$R/.framer/BUILD.md"
  printf '# Expectations\n\n### char-1 (rank 1) [claude]\nClaim: add adds.\n' > "$R/.framer/expectations.md"
  cat > "$R/.framer/viewer/explore/tree.json" <<'EOF'
{"schema":"explore-tree/1","run":"r","project":{"name":"r","groups":[{"id":"app","chunk":"groups/g0-aa.json","files":[{"path":"sut/app/core.py","key":"core.py"}]}]},"tests":[{"id":"test_add"}]}
EOF
  printf '{"files":[{"path":"sut/app/core.py","source":"# built in /home/framer/replays/r/sut/app\\n"}]}\n' > "$R/.framer/viewer/explore/groups/g0-aa.json"
  echo '{"files":[]}' > "$R/.framer/viewer/explore/groups/g0-old.json"
}

ex() { python3 "$X" export "$R" "$O" "$V"; }

@test "export: docs, linked files, Explore and the viewer come out, all listed, and the check passes" {
  run ex
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"link check: "*" links, 0 checks failed"* ]]
  for f in index.html .nojekyll framer/RECON.md framer/BUILD.md framer/expectations.md framer/recon/stakes.md \
    sut/app/core.py harness/e2e/test_add.py framer/logs/plan/run.log framer/viewer/index.html \
    framer/viewer/viewer.js framer/viewer/vendor/mermaid.min.js framer/viewer/explore/tree.json \
    framer/viewer/explore/groups/g0-aa.json; do
    [ -f "$O/$f" ] || { echo "missing $f"; false; }
    grep -q "^$f	" "$O/export-manifest.tsv" || { echo "unlisted $f"; false; }
  done
  # The chunk tree.json doesn't name stays out.
  [ ! -e "$O/framer/viewer/explore/groups/g0-old.json" ]
  # Links keep their place relative to the copy, so a sub-path works.
  grep -qF '[core.py](../sut/app/core.py#L1-L2)' "$O/framer/RECON.md"
  grep -qF '[map](viewer/index.html#explore/file/core.py)' "$O/framer/RECON.md"
  grep -qF '[the core](../../sut/app/core.py#L5)' "$O/framer/recon/stakes.md"
  grep -qF '[upstream](https://github.com/example/app)' "$O/framer/RECON.md"
  # The absolute link into the run becomes relative.
  grep -qF '[abs](../sut/app/core.py)' "$O/framer/RECON.md"
  # Code spans and fences aren't links.
  grep -qF '`[not a link](nowhere.md)`' "$O/framer/RECON.md"
  grep -qF '[also not](nowhere.md)' "$O/framer/RECON.md"
}

@test "export: the page is in snapshot mode with the run's first date and the SUT commit, its CSP and fresh asset versions" {
  ex >/dev/null
  page=$O/framer/viewer/index.html
  grep -qF '<html lang="en" data-snapshot="2026-12-07" data-sut-commit="66e0161d5388" data-sut="https://github.com/example/app">' "$page"
  grep -q "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'self';" "$page"
  grep -q 'id="snapshot"' "$page"
  ! grep -q '?v=0"' "$page"
  grep -q '"viewer.js?v=snap-[0-9]*"' "$page"
}

@test "export: each link it can't keep turns into its text with a line in export-dropped.tsv" {
  ex >/dev/null
  d=$O/export-dropped.tsv
  grep -q $'framer/RECON.md\t[0-9]*\trecon/gone.md\tmissing in the run' "$d"
  grep -q $'framer/RECON.md\t[0-9]*\t../sut/app\ta directory' "$d"
  grep -q $'framer/RECON.md\t[0-9]*\t../sut/.github/ci.yml\ta dot path' "$d"
  grep -q $'framer/RECON.md\t[0-9]*\tlogs/viewer.token\ta private file' "$d"
  grep -q $'framer/RECON.md\t[0-9]*\t/etc/passwd\tan absolute path outside the run' "$d"
  grep -q $'framer/viewer/index.html\t0\t.framer/PRESENT.md\tthe run didn\'t write it' "$d"
  grep -qF 'Missing: gone, a dir, ci, token.' "$O/framer/RECON.md"
  [ ! -e "$O/sut/.github/ci.yml" ]
}

@test "export: no token, inbox or unlinked log goes out, and a linked log has its paths scrubbed" {
  run ex
  [ "$status" -eq 0 ]
  [ ! -e "$O/framer/logs/viewer.token" ] && [ ! -e "$O/framer/inbox.tsv" ] && [ ! -e "$O/framer/logs/other.log" ]
  ! grep -rqF tok-1mq3-secret "$O"
  ! grep -rq '/home/' "$O"
  grep -qF 'ran <run>/sut/app/core.py' "$O/framer/logs/plan/run.log"
  grep -qF 'from <path>' "$O/framer/logs/plan/run.log"
  grep -qF '# built in <run>/sut/app' "$O/framer/viewer/explore/groups/g0-aa.json"
  python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "$O/framer/viewer/explore/groups/g0-aa.json"
  grep -q $'^framer/logs/plan/run.log\t[0-9]*\t[0-9a-f]*\tlinked from framer/RECON.md\t2$' "$O/export-manifest.tsv"
}

@test "export: a VM path after json: is scrubbed, and check fails on one left behind (testFramer-own.247)" {
  # Run demo-qs-1's recon/coverage.md:4, word for word. The export scrubbed
  # the first path and kept the one after json:, and its check passed.
  local line='RUN: COVERAGE_FILE=/home/framer/repos/qs-demo/.framer/logs/coverage/.coverage pytest tests/ --cov=quantstats --cov-branch --cov-report=json:/home/framer/repos/qs-demo/.framer/logs/coverage/coverage.json --cov-report=term'
  printf '# Coverage\n\n%s\nfile:///tmp/x/y.json and host:/tmp/z, not https://example.com/home/x or http://tmp/x\n' "$line" > "$R/.framer/recon/coverage.md"
  printf '\nSee [coverage](recon/coverage.md).\n' >> "$R/.framer/RECON.md"
  run ex
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"ok privacy: "*" files scanned, 0 hits"* ]]
  run grep -rE '/home/framer|///tmp|:/tmp/z' "$O/framer/recon/coverage.md" "$O/framer/RECON.md"
  [ "$status" -eq 1 ]
  grep -qF -- '--cov-report=json:<run>/.framer/logs/coverage/coverage.json' "$O/framer/recon/coverage.md"
  grep -qF 'COVERAGE_FILE=<run>/.framer/logs/coverage/.coverage pytest' "$O/framer/recon/coverage.md"
  grep -qF 'file://<path> and host:<path>, not https://example.com/home/x or http://tmp/x' "$O/framer/recon/coverage.md"
  # The same line planted after export fails the check, path by path.
  printf '%s\n' "$line" > "$O/framer/planted.md"
  printf 'framer/planted.md\t%s\t%s\tplanted\t0\n' "$(wc -c < "$O/framer/planted.md")" "$(sha256sum "$O/framer/planted.md" | cut -d' ' -f1)" >> "$O/export-manifest.tsv"
  run python3 "$X" check "$O"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL privacy: framer/planted.md holds the absolute path /home/framer/repos/qs-demo/.framer/logs/coverage/.coverage"* ]]
  [[ $output == *"FAIL privacy: framer/planted.md holds the absolute path /home/framer/repos/qs-demo/.framer/logs/coverage/coverage.json"* ]]
  [[ $output == *"FAIL privacy: "*" files scanned, 2 hits"* ]]
}

# testFramer-1mq.14 [frank 2026-12-09]: every page says "the user" for the
# person who directed the run, and the export holds no file that names that person.
@test "export: the person shows as the user in every copied file, and check fails on the name" {
  printf '# Stakes\n\nSTAKES: [frank] money first. Frank wrote it, see [the core](../../sut/app/core.py#L5).\n' > "$R/.framer/recon/stakes.md"
  printf 'Sent to Frank'"'"'s live read.\n' > "$R/.framer/logs/plan/gate.log"
  printf '\nSee [the gate](logs/plan/gate.log).\n' >> "$R/.framer/RECON.md"
  run ex
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"ok privacy: "*" files scanned, 0 hits"* ]]
  grep -qF 'STAKES: [user] money first. The user wrote it' "$O/framer/recon/stakes.md"
  grep -qF "Sent to the user's live read." "$O/framer/logs/plan/gate.log"
  run grep -rli frank "$O"
  [ "$status" -eq 1 ]
  printf 'Frank read it.\n' > "$O/framer/planted.md"
  printf 'framer/planted.md\t%s\t%s\tplanted\t0\n' "$(wc -c < "$O/framer/planted.md")" "$(sha256sum "$O/framer/planted.md" | cut -d' ' -f1)" >> "$O/export-manifest.tsv"
  run python3 "$X" check "$O"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL privacy: framer/planted.md names the person who directed the run: Frank read it."* ]]
}

@test "export: a file that looks like it holds a credential is dropped" {
  echo "key ghp_abcdefghijklmnopqrstuvwxyz0123456789" > "$R/harness/e2e/conf.txt"
  printf '\nSee [conf](../harness/e2e/conf.txt).\n' >> "$R/.framer/BUILD.md"
  run ex
  [ "$status" -eq 0 ]
  [ ! -e "$O/harness/e2e/conf.txt" ]
  grep -q $'conf.txt\tholds what looks like a credential' "$O/export-dropped.tsv"
}

@test "check: fails on a broken link, an unlisted or changed file, a host path, an unlinked log and a bad Explore address" {
  ex >/dev/null
  run python3 "$X" check "$O"
  [ "$status" -eq 0 ]
  printf '\n[x](nothing.md) [m](viewer/index.html#explore/file/nope.py) [l](../sut/app/core.py#L99)\n' >> "$O/framer/BUILD.md"
  echo "/home/framer/secret/path" > "$O/framer/extra.txt"
  mkdir -p "$O/framer/logs" && echo "log" > "$O/framer/logs/x.log"
  run python3 "$X" check "$O"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL link framer/BUILD.md:"*"-> nothing.md, no file framer/nothing.md"* ]]
  [[ $output == *"FAIL link framer/BUILD.md:"*"explore/file/nope.py, Explore file not in tree.json"* ]]
  [[ $output == *"FAIL link framer/BUILD.md:"*"core.py#L99, line 99 of 7"* ]]
  [[ $output == *"FAIL manifest: framer/BUILD.md doesn't match its line"* ]]
  [[ $output == *"FAIL manifest: framer/extra.txt is in the export but not the manifest"* ]]
  [[ $output == *"FAIL privacy: framer/extra.txt holds the absolute path /home/framer/secret/path"* ]]
  [[ $output == *"FAIL privacy: framer/logs/x.log is a log no doc links"* ]]
}

@test "export: refuses an output that isn't new or empty, or sits in the run" {
  mkdir -p "$O" && echo x > "$O/keep"
  run ex
  [ "$status" -ne 0 ]
  [[ $output == *"exists and isn't empty"* ]]
  run python3 "$X" export "$R" "$R/site" "$V"
  [ "$status" -ne 0 ]
  [[ $output == *"outside the run"* ]]
  [ ! -e "$R/site" ]
}

@test "export: a viewer without snapshot mode is refused" {
  old="$BATS_TEST_TMPDIR/oldviewer"
  mkdir -p "$old"
  echo '<html lang="en"><body></body></html>' > "$old/index.html"
  run python3 "$X" export "$R" "$O" "$old"
  [ "$status" -ne 0 ]
  [[ $output == *"predates static export"* ]]
}

@test "framer.sh export DIR runs from the run root and the usage lists it" {
  git -C "$R" init -q
  mkdir -p "$R/.claude/skills"
  cp -r "$BATS_TEST_DIRNAME" "$R/.claude/skills/framer-run"
  # Inside a working repo the viewer is the run's own .framer/viewer.
  cp -r "$V"/. "$R/.framer/viewer/"
  run bash -c 'cd "$1/sut" && bash "$1/.claude/skills/framer-run/framer.sh" export "$2"' _ "$R" "$O"
  echo "$output"
  [ "$status" -eq 0 ]
  [ -f "$O/framer/viewer/index.html" ]
  run bash "$BATS_TEST_DIRNAME/framer.sh"
  [[ $output == *"export DIR"* ]]
}

@test "viewer: in snapshot mode nothing polls, posts or shows a live control" {
  # Each live script stands down on <html data-snapshot>.
  for f in commands.js banner.js; do
    grep -q 'document.documentElement.hasAttribute("data-snapshot")) return;' "$V/$f"
  done
  grep -q 'if (document.documentElement.hasAttribute("data-snapshot")) { openBtn.remove(); return; }' "$V/ask.js"
  grep -q 'if (!(root && root.hasAttribute("data-snapshot"))) setInterval(refresh, POLL_MS);' "$V/entries.js"
  grep -q 'if (!document.documentElement.hasAttribute("data-snapshot")) {' "$V/explore.js"
  # viewer.js draws the snapshot line and routes before its poll starts.
  sed -n '/if (SNAPSHOT) {/,/^  }/p' "$V/viewer.js" | grep -q 'return;'
  [ "$(grep -n 'if (SNAPSHOT) {' "$V/viewer.js" | cut -d: -f1)" -lt "$(grep -n 'setInterval(function () {' "$V/viewer.js" | tail -1 | cut -d: -f1)" ]
  grep -q '<p id="snapshot" class="snapshot" hidden></p>' "$V/index.html"
  grep -q "This snapshot has no " "$V/viewer.js"
}

@test "export: index.html is the report page, with the harness repo it's given, and its links pass the check" {
  run python3 "$X" export "$R" "$BATS_TEST_TMPDIR/o0" "$V"
  grep -qF '<h1>Test harness report: not measured</h1>' "$BATS_TEST_TMPDIR/o0/index.html"
  load "$BATS_TEST_DIRNAME/../../tests/helpers"
  isolate_home
  python3 "$BATS_TEST_DIRNAME/facts.py" "$R" > /dev/null
  run python3 "$X" export "$R" "$O" "$V" --repo https://github.com/example/app-harness
  echo "$output"
  [ "$status" -eq 0 ]
  grep -qF '<h1>Test harness report: app</h1>' "$O/index.html"
  grep -qF 'href="https://github.com/example/app-harness"' "$O/index.html"
  grep -qF 'href="framer/viewer/index.html#PRESENT"' "$O/index.html"
  grep -q '^index.html	.*the report page' "$O/export-manifest.tsv"
  [[ $output == *"the report page has "*" prose problems"* ]]
  run python3 "$X" export "$R" "$BATS_TEST_TMPDIR/o2" "$V" --repo "javascript:alert(1)"
  [ "$status" -ne 0 ]
}

@test "check: an Explore test address by id, slashes and all, resolves as explore.js reads it (testFramer-1mq.4)" {
  sed -i 's|"tests":\[{"id":"test_add"}\]|"tests":[{"id":"harness/e2e/test_add.py::test_add","key":"test_add","name":"test_add"}]|' \
    "$R/.framer/viewer/explore/tree.json"
  printf '\n[t](viewer/index.html#explore/test/harness/e2e/test_add.py::test_add) [f](viewer/index.html#explore/file/core.py/after/L2)\n' >> "$R/.framer/BUILD.md"
  run ex
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"test/harness/e2e/test_add.py::test_add, Explore test found"* ]]
  [[ $output == *"file/core.py/after/L2, Explore file found"* ]]
}

@test "check: a code view address resolves to a function or lines in tree.json's code map, else fails (testFramer-1mq.13)" {
  sed -i 's|"tests":\[{"id":"test_add"}\]|"tests":[{"id":"test_add"}],"code":{"sut/app/core.py":{"kind":"sut","lines":6,"functions":[["add",1,2],["sub",5,6]]}}|' \
    "$R/.framer/viewer/explore/tree.json"
  printf '\n[s](viewer/index.html#explore/code/sut/app/core.py/sub) [l](viewer/index.html#explore/code/sut/app/core.py/L3-L4) [w](viewer/index.html#explore/code/sut/app/core.py)\n' >> "$R/.framer/BUILD.md"
  run ex
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"code/sut/app/core.py/sub, Explore code found"* ]]
  [[ $output == *"code/sut/app/core.py/L3-L4, Explore code found"* ]]
  [[ $output == *"code/sut/app/core.py, Explore code found"* ]]
  printf '\n[n](viewer/index.html#explore/code/sut/app/core.py/mul) [p](viewer/index.html#explore/code/sut/app/core.py/L7)\n' >> "$O/framer/BUILD.md"
  run python3 "$X" check "$O"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL link framer/BUILD.md:"*"core.py/mul, Explore code no function mul in sut/app/core.py"* ]]
  [[ $output == *"FAIL link framer/BUILD.md:"*"core.py/L7, Explore code sut/app/core.py has 6 lines, not 7"* ]]
}

# Run demo-qs-2's plan.json went out holding needs-frank from bead text, and
# the privacy check failed. The run keeps its data as stored. The export's copy
# says user (testFramer-1mq.14).
@test "export: a data file's needs-frank tag goes out as needs-user, and the run's copy keeps it" {
  printf '{"nodes": [{"id": "b1", "description": "The gate stops the bead with needs-frank.", "by": "frank", "tag": "[frank]"}]}\n' > "$R/.framer/plan.json"
  printf '\nSee [the plan](plan.json).\n' >> "$R/.framer/RECON.md"
  run ex
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"ok privacy: "*" files scanned, 0 hits"* ]]
  grep -qF 'stops the bead with needs-user.' "$O/framer/plan.json"
  grep -qF '"by": "user"' "$O/framer/plan.json"
  grep -qF '"tag": "[user]"' "$O/framer/plan.json"
  python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$O/framer/plan.json"
  grep -qF 'needs-frank' "$R/.framer/plan.json"
  run grep -rli frank "$O"
  [ "$status" -eq 1 ]
}

# testFramer-9hl: a guided tour walks a reader from the report page into the viewer and back.
tour_run() {
  mkdir -p "$R/.framer/docs"
  printf '# Present\n\n## Start it\n\nRun `harness/run`.\n' > "$R/.framer/PRESENT.md"
  cat > "$R/.framer/docs/facts.json" <<'JSON'
{"gain.lines.before_pct": {"value": 76.1, "source": "gain.md", "unit": "%"},
 "run.sut_name": {"value": "app", "source": "sut.env"},
 "tour.bug": {"value": "test_add", "source": "../harness/trace.tsv"},
 "tour.bug.expects": {"value": "add(1, 2) is 3, built in /home/framer/x", "source": "../harness/trace.tsv"},
 "tour.bug.code_at": {"value": null, "source": "../harness/trace.tsv", "why": "no code line"}}
JSON
}

@test "export: the tour's files go out listed, both pages load them, and stops with no facts are left out" {
  tour_run
  run ex
  echo "$output"
  [ "$status" -eq 0 ]
  for f in tour/steps.js tour/tour.js; do grep -q "^$f	" "$O/export-manifest.tsv"; done
  grep -qF '<script src="tour/steps.js"></script>' "$O/index.html"
  grep -qF '<script src="tour/tour.js"></script>' "$O/index.html"
  # The side nav's marker for the section in view goes out on every export.
  grep -qF '<script src="tour/nav.js"></script>' "$O/index.html"
  grep -q "^tour/nav.js	" "$O/export-manifest.tsv"
  cmp "$BATS_TEST_DIRNAME/nav.js" "$O/tour/nav.js"
  [[ $output == *"ok page script tour/nav.js"* ]]
  grep -qE '<script src="\.\./\.\./tour/steps\.js\?v=snap-[0-9]+"></script>' "$O/framer/viewer/index.html"
  grep -qE '<script src="\.\./\.\./tour/tour\.js\?v=snap-[0-9]+"></script>' "$O/framer/viewer/index.html"
  grep -qF "script-src 'self'" "$O/index.html"
  cmp "$BATS_TEST_DIRNAME/tour.js" "$O/tour/tour.js"
  # A stop with its fact measured keeps it, filled. One whose when fact is null drops with a note.
  grep -qF 'ran 76.1% of its lines' "$O/tour/steps.js"
  grep -qF '"route": "explore/test/test_add"' "$O/tour/steps.js"
  grep -qF '"anchor": "viewer:PRESENT/start-it"' "$O/tour/steps.js"
  [[ $output == *"note tour: stop code left out, tour.bug.code_at isn't measured"* ]]
  [[ $output == *"note tour: stop gain left out, gain.lines.after_pct isn't measured"* ]]
  # A path inside a fact goes out scrubbed.
  grep -qF 'built in <path>' "$O/tour/steps.js"
  [[ $output == *"ok tour: stop 1, lines, found"* ]]
  [[ $output == *"ok tour: framer/viewer/index.html loads tour/steps.js and tour/tour.js"* ]]
  [[ $output == *"ok tour: "*" stops, 0 undefined terms"* ]]
  [[ $output != *"FAIL"* ]]
}

@test "export: with no facts, only stops with no when fact and an anchor in this export go out" {
  run ex
  echo "$output"
  [ "$status" -eq 0 ]
  [[ $output == *"note tour: stop lines left out, gain.lines.before_pct isn't measured"* ]]
  # The fixture has no PRESENT.md, so the stop in its Start it section can't stay.
  [[ $output == *"note tour: stop run left out, framer/PRESENT.md has no section start-it"* ]]
  [[ $output == *"export: the guided tour has 1 stops."* ]]
  grep -qF '"id": "sources"' "$O/tour/steps.js"
}

@test "export check: a stop with no anchor, an unfilled fact, a bad route or undefined jargon fails" {
  tour_run
  ex >/dev/null
  python3 "$BATS_TEST_DIRNAME/../../tests/fixtures/tour/add-steps.py" "$O/tour/steps.js"
  run python3 "$X" check "$O"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL tour: stop "*", noanchor, the report page has no data-block nowhere"* ]]
  [[ $output == *"FAIL tour: stop "*", nofact, its text cites a fact facts.json lacks"* ]]
  [[ $output == *"FAIL tour: stop "*", badroute, route explore/test/nope: Explore test not in tree.json"* ]]
  [[ $output == *"FAIL tour: stop "*", nosection, framer/PRESENT.md has no section gone"* ]]
  [[ $output == *"FAIL tour jargon: 'survivor' is rig jargon"* ]]
}

@test "export check: a page that doesn't load the tour, or whose CSP blocks it, fails" {
  tour_run
  ex >/dev/null
  sed -i "s#<script src=\"tour/tour.js\"></script>##; s#script-src 'self'; ##" "$O/index.html"
  run python3 "$X" check "$O"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL tour: index.html loads tour/steps.js and tour/tour.js"* ]]
  [[ $output == *"FAIL tour: index.html allows same-origin script in its Content-Security-Policy"* ]]
}

@test "tour.js: headless Chrome walks every stop at 1920, 1280 and 390 px, by button and keys, with focus and no errors" {
  chrome=${CHROME:-$(command -v google-chrome-stable || command -v chromium || true)}
  [[ -n $chrome ]] && command -v uv >/dev/null || skip "needs uv and Chrome"
  tour_run
  ex >/dev/null
  run env CHROME="$chrome" HOME="${REAL_HOME:-$HOME}" timeout 300 uv run --no-project --with playwright==1.63.0 \
    python "$BATS_TEST_DIRNAME/../../tests/viewer/check_tour.py" "$O"
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"failures": []'* ]]
}

# testFramer-1mq.5: run bp-pc2's report page went out with four "Not written"
# leads, the docs budget's cut. Only report.py check noticed, and the export
# check passed, so a draft with holes could be published.
@test "check: fails on a page that still says a prose slot wasn't written, naming the file and line" {
  ex >/dev/null
  run python3 "$X" check "$O"
  [ "$status" -eq 0 ]
  [[ $output == *"ok unwritten: "*" pages scanned, 0 unwritten slots"* ]]
  relist() {
    printf '%s\t%s\t%s\tplanted\t0\n' "$1" "$(wc -c < "$O/$1")" "$(sha256sum "$O/$1" | cut -d' ' -f1)" >> "$O/export-manifest.tsv"
  }
  printf '# Present\n\nIntro.\n\nNot written: the docs agent ran out of its time budget [claude].\n' > "$O/framer/planted.md"
  relist framer/planted.md
  printf '<p>Fine.</p>\n<p class="pending">_Not written yet. The docs agent writes this at the end of the run._</p>\n' > "$O/planted.html"
  printf '<p>Not written in this replay. A replay reruns the run&#x27;s scripted steps.</p>\n' >> "$O/planted.html"
  relist planted.html
  run python3 "$X" check "$O"
  echo "$output"
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL unwritten: framer/planted.md:5 still says Not written: the docs agent ran out of its time budget [claude]."* ]]
  [[ $output == *"FAIL unwritten: planted.html:2 still says Not written yet. The docs agent writes this at the end of the run."* ]]
  [[ $output == *"FAIL unwritten: planted.html:3 still says Not written in this replay."* ]]
  [[ $output == *"FAIL unwritten: "*" pages scanned, 3 unwritten slots"* ]]
}
