#!/usr/bin/env bats
# history.sh ranks the SUT's fix commits as sources of intent: a fix with no
# test first, then the functions recon found weak, then a linked issue, then
# the newest (testFramer-6w8.10). fixtures/build-history.sh builds the repo.

bats_require_minimum_version 1.5.0

setup() {
  H="$BATS_TEST_DIRNAME/history.sh"
  FIXTURES="$(cd "$BATS_TEST_DIRNAME/../../fixtures" && pwd)"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  R="$BATS_TEST_TMPDIR/repo"
  bash "$FIXTURES/build-history.sh" "$R" > /dev/null
}

# sha <words>: the short sha of the first-parent commit whose message has them.
sha() { git -C "$R" log --first-parent --format=%h --grep="$1" -F | head -1; }

# The working repo recon sees: the SUT's head tree under sut/, and the
# coverage and mutation files under .framer/gain/.
make_root() {
  W="$BATS_TEST_TMPDIR/work"
  mkdir -p "$W/sut" "$W/.framer/gain"
  git -C "$R" archive HEAD | tar -x -C "$W/sut"
}

# line_of <file under sut/> <text>: the first line number holding the text.
line_of() { grep -n -F "$2" "$W/sut/$1" | head -1 | cut -d: -f1; }

col() { printf '%s\n' "$output" | awk -F'\t' -v c="$1" 'NR > 1 { print $c }' | paste -sd' '; }

@test "the builder refuses a used target and gives the same commits every time" {
  run bash "$FIXTURES/build-history.sh"
  [ "$status" -eq 2 ]
  run bash "$FIXTURES/build-history.sh" "$R"
  [ "$status" -eq 1 ]
  bash "$FIXTURES/build-history.sh" "$BATS_TEST_TMPDIR/again" > /dev/null
  [ "$(git -C "$R" rev-parse HEAD)" = "$(git -C "$BATS_TEST_TMPDIR/again" rev-parse HEAD)" ]
}

@test "each testable fix is a row, and the noise commits are left out" {
  run --separate-stderr bash "$H" "$R" sut
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'# rank\tsha\tdate\tkind\tfix_without_test\tweak\tlinked\tfiles\ttests\tfunctions\tsubject' ]
  [ "${#lines[@]}" -eq 8 ]
  [[ $output != *"typo"* ]]
  [[ $output != *"README"* ]]
  [[ $output != *"pinned pytest"* ]]
  [[ $output != *"Bump version"* ]]
  [[ $output != *"formatting"* ]]
  [[ $output != *"refund"* ]]
  [[ $output != *$'\tCache parsed prices'* ]]
}

@test "a fix with no test ranks first, then a linked one, then the newest" {
  run --separate-stderr bash "$H" "$R" sut
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = "1	$(sha 'GH-14')	2026-02-03	fix	1	-	14	sut/shop/cart.py	-	apply_discount	Fix crash on an unknown discount code (GH-14)" ]
  [ "${lines[2]}" = "2	$(sha 'closes #9')	2026-01-28	fix	1	-	9	sut/shop/parse.py	-	parse_price	Handle a missing price, closes #9" ]
  [ "${lines[3]}" = "3	$(sha 'tax rounding')	2026-01-14	fix	1	-	7	sut/shop/cart.py	-	tax	Fix tax rounding to half up" ]
  [ "${lines[4]}" = "4	$(sha 'empty cart')	2026-01-08	fix	1	-	3	sut/shop/cart.py	-	total	Fix total for an empty cart" ]
  [ "${lines[5]}" = "5	$(sha 'Revert')	2026-01-22	revert	1	-	-	sut/shop/parse.py	-	parse_price	Revert \"Cache parsed prices\"" ]
  [ "${lines[6]}" = "6	$(sha 'pull request #12')	2026-02-01	fix	0	-	12	sut/shop/cart.py	sut/tests/test_discount.py	apply_discount	Merge pull request #12 from dana/fix-discount-cap" ]
  [ "${lines[7]}" = "7	$(sha 'quantity parsing')	2026-01-11	fix	0	-	5	sut/shop/parse.py	sut/tests/test_parse.py	parse_qty	Fix negative quantity parsing (#5)" ]
}

@test "uncovered lines and surviving mutants in the touched functions rank a fix higher" {
  make_root
  t=$(line_of shop/cart.py 'def tax(')
  p=$(line_of shop/parse.py 'return None')
  q=$(line_of shop/parse.py 'n = int(text)')
  printf 'sut/shop/cart.py\t20\t22\t%s-%s\nsut/shop/parse.py\t14\t14\t\n' $((t + 2)) $((t + 3)) > "$W/.framer/gain/before.tsv"
  printf 'm1\tsut/shop/parse.py\t%s\tNone to 0\tbehavior\t\t\nm2\tsut/shop/parse.py\t%s\t"x" to "X"\twording-only\t\t\n' "$p" "$q" > "$W/.framer/gain/survivors-before.tsv"
  run --separate-stderr bash "$H" --root "$W" "$R" sut
  [ "$status" -eq 0 ]
  [ "$(col 2)" = "$(sha 'tax rounding') $(sha 'closes #9') $(sha 'Revert') $(sha 'GH-14') $(sha 'empty cart') $(sha 'pull request #12') $(sha 'quantity parsing')" ]
  [ "$(col 6)" = "2 1 1 0 0 0 0" ]
}

@test "without survivors-before.tsv, the survived rows of mutants-before.tsv count" {
  make_root
  p=$(line_of shop/parse.py 'return None')
  printf 'm1\tsut/shop/parse.py\t%s\tsurvived\tNone to 0\treturn\nm2\tsut/shop/cart.py\t3\tkilled\tx\tarith\n' "$p" > "$W/.framer/gain/mutants-before.tsv"
  run --separate-stderr bash "$H" --root "$W" "$R" sut
  [ "$status" -eq 0 ]
  [ "$(col 2 | cut -d' ' -f1-2)" = "$(sha 'closes #9') $(sha 'Revert')" ]
  [ "$(col 6)" = "1 1 0 0 0 0 0" ]
}

@test "past the diff cap, rows rank by whole files and show no functions" {
  make_root
  t=$(line_of shop/cart.py 'def tax(')
  printf 'sut/shop/cart.py\t20\t22\t%s-%s\n' $((t + 2)) $((t + 3)) > "$W/.framer/gain/before.tsv"
  HISTORY_DIFFS=0 run --separate-stderr bash "$H" --root "$W" "$R" sut
  [ "$status" -eq 0 ]
  [ "$(col 2 | cut -d' ' -f1-3)" = "$(sha 'GH-14') $(sha 'tax rounding') $(sha 'empty cart')" ]
  [ "$(col 10)" = "- - - - - - -" ]
}

@test "the top rows' diffs land in the diffs folder with the full message" {
  D="$BATS_TEST_TMPDIR/diffs"
  HISTORY_DIFFS=2 run --separate-stderr bash "$H" --diffs "$D" "$R" sut
  [ "$status" -eq 0 ]
  [ "$(find "$D" -name '*.diff' | wc -l)" -eq 2 ]
  f="$D/$(sha 'closes #9').diff"
  [ "$(head -1 "$f")" = "commit $(git -C "$R" rev-parse "$(sha 'closes #9')")" ]
  grep -q '^    Handle a missing price, closes #9' "$f"
  grep -q '^+    if not text.strip():' "$f"
  [ "$(col 10)" = "apply_discount parse_price - - - - -" ]
}

@test "a linked pull request adds the issues it closes from github.json" {
  make_root
  mkdir -p "$W/.framer/history"
  printf '{"items":[{"number":12,"kind":"pr","closes":[11]},{"number":9,"kind":"issue"}]}\n' > "$W/.framer/history/github.json"
  run --separate-stderr bash "$H" --root "$W" "$R" sut
  [ "$status" -eq 0 ]
  [ "$(col 7)" = "14 9 7 3 - 12,11 5" ]
}

@test "on a blobless clone only the top rows' blobs are fetched" {
  git clone -q --bare --filter=blob:none "file://$R" "$BATS_TEST_TMPDIR/clone"
  C="$BATS_TEST_TMPDIR/clone"
  objects() { git -C "$C" count-objects -v | awk '/^(count|in-pack):/ { n += $2 } END { print n }'; }
  before=$(objects)
  HISTORY_DIFFS=0 run --separate-stderr bash "$H" "$C" sut
  [ "$status" -eq 0 ]
  [ "$(objects)" -eq "$before" ]
  HISTORY_DIFFS=1 run --separate-stderr bash "$H" "$C" sut
  [ "$status" -eq 0 ]
  [ "$(col 10 | cut -d' ' -f1)" = apply_discount ]
  after=$(objects)
  [ "$after" -gt "$before" ]
  [ $((after - before)) -le 2 ]
}

@test "the summary goes to stderr, and bad calls fail with a message" {
  run --separate-stderr bash "$H" "$R" sut
  [ "$status" -eq 0 ]
  [ "$stderr" = "history: 7 fix commits of 16, 5 with no test, 6 linked, diffs for 7" ]
  run bash "$H"
  [ "$status" -eq 2 ]
  [[ $output == *usage* ]]
  run bash "$H" "$BATS_TEST_TMPDIR/nope"
  [ "$status" -eq 1 ]
  [[ $output == *"no history"* ]]
  run bash "$H" --root "$BATS_TEST_TMPDIR/nope" "$R"
  [ "$status" -eq 2 ]
}
