#!/usr/bin/env bats
# mutants.sh: the tool-neutral half of the mutation run. It samples mutant
# ids, scores a results TSV per file, joins the SUT suite's results with the
# harness's, and turns a mutmut diff into a file line (testFramer-own.91).
# Results rows are: id, file, line, status, mutation.

setup() {
  MU="$BATS_TEST_DIRNAME/mutants.sh"
  T="$BATS_TEST_TMPDIR"
}

@test "sample keeps n ids, in input order, the same every time" {
  seq -f 'm.f__mutmut_%g' 1 200 > "$T/ids"
  run bash "$MU" sample 60 91 < "$T/ids"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 60 ]
  first=$output
  run bash "$MU" sample 60 91 < "$T/ids"
  [ "$output" = "$first" ]
  # Input order: each id's number is larger than the one before.
  prev=0
  for l in "${lines[@]}"; do n=${l##*_}; [ "$n" -gt "$prev" ]; prev=$n; done
}

@test "sample with a different seed draws a different set" {
  seq -f 'm.f__mutmut_%g' 1 200 > "$T/ids"
  a=$(bash "$MU" sample 60 91 < "$T/ids")
  b=$(bash "$MU" sample 60 7 < "$T/ids")
  [ "$a" != "$b" ]
}

@test "sample of more than there are keeps them all" {
  printf 'a\nb\nc\n' | bash "$MU" sample 60 91 > "$T/out"
  [ "$(cat "$T/out")" = $'a\nb\nc' ]
}

@test "score counts per file, timeouts as kills, no-tests as not killed" {
  cat > "$T/r.tsv" <<'EOF'
# id	file	line	status	mutation
m1	sut/a.py	3	killed	x
m2	sut/a.py	4	timeout	x
m3	sut/a.py	5	survived	x
m4	sut/a.py	9	no-tests	x
m5	sut/b.py	1	killed	x
EOF
  run bash "$MU" score "$T/r.tsv"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'file\tsampled\tkilled\tsurvived\tno-tests\tscore' ]
  [ "${lines[1]}" = $'sut/a.py\t4\t2\t1\t1\t50.0%' ]
  [ "${lines[2]}" = $'sut/b.py\t1\t1\t0\t0\t100.0%' ]
  [ "${lines[3]}" = $'all\t5\t3\t1\t1\t60.0%' ]
}

@test "union marks a mutant killed when either side killed it" {
  printf 'm1\tsut/a.py\t3\tsurvived\tx\nm2\tsut/a.py\t4\tkilled\ty\nm3\tsut/a.py\t5\tno-tests\tz\n' > "$T/before.tsv"
  printf 'm1\tsut/a.py\t3\tkilled\tx\nm3\tsut/a.py\t5\tsurvived\tz\n' > "$T/harness.tsv"
  run bash "$MU" union "$T/before.tsv" "$T/harness.tsv"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'m1\tsut/a.py\t3\tkilled\tx' ]
  [ "${lines[1]}" = $'m2\tsut/a.py\t4\tkilled\ty' ]
  [ "${lines[2]}" = $'m3\tsut/a.py\t5\tsurvived\tz' ]
}

@test "hunkline: the def line plus the hunk offset gives the file line" {
  cat > "$T/show" <<'EOF'
# kiosk.money.x_format_cents__mutmut_3: survived
--- kiosk/money.py
+++ kiosk/money.py
@@ -1,6 +1,6 @@
 def format_cents(cents: int, currency: str = "USD") -> str:
     """Format cents for display."""
-    sign = "-" if cents < 0 else ""
+    sign = None
     whole, part = divmod(abs(cents), 100)
EOF
  run bash "$MU" hunkline 10 < "$T/show"
  [ "$status" -eq 0 ]
  [ "$output" = 12 ]
}

@test "hunkline: a hunk that starts past the def line" {
  printf -- '--- a\n+++ a\n@@ -4,3 +4,3 @@\n     x = 1\n-    return x\n+    return None\n' > "$T/show"
  run bash "$MU" hunkline 20 < "$T/show"
  [ "$output" = 24 ]
}

@test "an unknown command is a usage error" {
  run bash "$MU" frobnicate
  [ "$status" -eq 2 ]
}

# spread and targets choose where the mutants go (testFramer-own.93).

@test "spread takes at most K a function, first picks before second picks" {
  for f in big small1 small2 small3; do
    n=2; [ $f = big ] && n=40
    for i in $(seq 1 $n); do echo "m.x_$f""__mutmut_$i"; done
  done > "$T/ids"
  run bash "$MU" spread 6 91 2 < "$T/ids"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 6 ]
  [ "$(printf '%s\n' "${lines[@]}" | grep -c '_big__')" -eq 2 ]
  for f in small1 small2 small3; do printf '%s\n' "${lines[@]}" | grep -q "_${f}__"; done
  # the same set every time, in input order
  [ "$output" = "$(bash "$MU" spread 6 91 2 < "$T/ids")" ]
  [ "$output" = "$(grep -Fx -f <(printf '%s\n' "${lines[@]}") "$T/ids")" ]
}

@test "spread with N under the function count takes one from each of N functions" {
  for f in a b c d e; do for i in 1 2 3; do echo "m.$f""__mutmut_$i"; done; done > "$T/ids"
  run bash "$MU" spread 3 91 < "$T/ids"
  [ "${#lines[@]}" -eq 3 ]
  [ "$(printf '%s\n' "${lines[@]}" | sed 's/__mutmut_.*//' | sort -u | wc -l)" -eq 3 ]
}

@test "spread groups ids from tools without mutmut names by the id before its number" {
  printf 'Foo.java:12:1\nFoo.java:12:2\nFoo.java:40:1\n' > "$T/ids"
  run bash "$MU" spread 10 91 1 < "$T/ids"
  [ "${#lines[@]}" -eq 2 ]
}

targets_root() {
  R="$T/root"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$R/sut/app/pay" "$R/.framer/recon"
  for f in app/orders.py app/util.py app/pay/card.py app/pay/bank.py app/pay/fees.py app/pay/schema.sql app/pay/__init__.py; do echo x > "$R/sut/$f"; done
  git init -q "$R" && git -C "$R" add -A
  printf 'STATUS: done\nRISK: sut/app/orders.py, sut/app/pay/, sut/app/util.py\n---\n' > "$R/.framer/recon/stakes.md"
}

@test "targets orders risk files by hotspot rank and keeps a directory's top files" {
  targets_root
  printf '# rank\tpath\tfixes\tuntested\tchurn\trecent\tlast\n1\tsut/app/pay/schema.sql\t5\t1\t9\t1\t2026-01-01\n2\tsut/app/util.py\t3\t1\t9\t1\t2026-01-01\n3\tsut/app/pay/bank.py\t2\t1\t9\t1\t2026-01-01\n4\tsut/app/pay/fees.py\t1\t1\t5\t1\t2026-01-01\n5\tsut/app/pay/card.py\t1\t1\t4\t1\t2026-01-01\n' > "$R/.framer/recon/hotspots.tsv"
  run bash "$MU" targets "$R/.framer" py
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/app/util.py\nsut/app/pay/bank.py\nsut/app/pay/fees.py\nsut/app/orders.py' ]
}

@test "targets without hotspots keeps risk order and every file of a directory" {
  targets_root
  MUTATION_DIR_FILES=9 run bash "$MU" targets "$R/.framer" py
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/app/orders.py\nsut/app/pay/__init__.py\nsut/app/pay/bank.py\nsut/app/pay/card.py\nsut/app/pay/fees.py\nsut/app/util.py' ]
}

@test "targets with no RISK line fails with a message" {
  targets_root
  printf 'STATUS: done\n---\n' > "$R/.framer/recon/stakes.md"
  run bash "$MU" targets "$R/.framer" py
  [ "$status" -eq 1 ]
  [[ $output == *"no RISK: line"* ]]
}

@test "targets skips what the tool can't mutate" {
  targets_root
  printf 'STATUS: done\nRISK: sut/app/pay/schema.sql, sut/app/nothing/, sut/app/util.py\n---\n' > "$R/.framer/recon/stakes.md"
  run bash "$MU" targets "$R/.framer" py
  [ "$status" -eq 0 ]
  [ "$output" = "sut/app/util.py" ]
}

# testFramer-own.123: lines from the source, operator kinds, a queue sized
# by a live time budget, and survivor triage.

# A SUT file, mutmut's mutants/ copy of it and a README. The comment above
# count() is what put run 7's android_handler.py:110 mutant at 112.
mod_fixture() {
  R="$T/root"
  mkdir -p "$R/sut/pkg" "$R/work/mutants/pkg"
  cat > "$R/sut/pkg/mod.py" <<'EOF'
"""Mod."""
import logging


# Helper functions

def count(items, limit):
    """Count items under limit."""
    n = 0
    for i in items:
        if i < limit:
            n += 1
    return n


class Box:
    def __init__(self, size):
        self.size = size

    def fits(self, other):
        if other.size <= self.size and other.size > 0:
            logging.warning("Box %s is too small for the item", self.size)
            return True
        return False


def warn_empty(contacts, vcards):
    if vcards is not None:
        logging.info("Enriching contacts from vCards")
    else:
        logging.warning("No contacts found. Pass a vCard file with --enrich-from-vcards")
    return False


def load(path):
    with open(path, encoding="utf-8") as f:
        return f.read()
EOF
  cat > "$R/sut/README.md" <<'EOF'
# pkg

Contacts:
No contacts found? Pass a vCard file with --enrich-from-vcards to fill in names.
EOF
  cat > "$R/work/mutants/pkg/mod.py" <<'EOF'
"""Mod."""
import logging
from mutmut.mutation.trampoline import wrap_in_trampoline as _mutmut_mutated, MutantDict


# Helper functions

def x_count__mutmut_orig(items, limit):
    """Count items under limit."""
    n = 0
    for i in items:
        if i < limit:
            n += 1
    return n


def x_count__mutmut_1(items, limit):
    """Count items under limit."""
    n = None
    for i in items:
        if i < limit:
            n += 1
    return n


def x_count__mutmut_2(items, limit):
    """Count items under limit."""
    n = 0
    for i in items:
        if i <= limit:
            n += 1
    return n


def x_count__mutmut_3(items, limit):
    """Count items under limit."""
    n = 1
    for i in items:
        if i < limit:
            n += 1
    return n


class Box:
    def xǁBoxǁ__init____mutmut_orig(self, size):
        self.size = size

    def xǁBoxǁ__init____mutmut_1(self, size):
        self.size = None

    def xǁBoxǁfits__mutmut_orig(self, other):
        if other.size <= self.size and other.size > 0:
            logging.warning("Box %s is too small for the item", self.size)
            return True
        return False

    def xǁBoxǁfits__mutmut_1(self, other):
        if other.size <= self.size or other.size > 0:
            logging.warning("Box %s is too small for the item", self.size)
            return True
        return False

    def xǁBoxǁfits__mutmut_2(self, other):
        if other.size <= self.size and other.size > 0:
            logging.warning("XXBox %s is too small for the itemXX", self.size)
            return True
        return False


def x_warn_empty__mutmut_orig(contacts, vcards):
    if vcards is not None:
        logging.info("Enriching contacts from vCards")
    else:
        logging.warning("No contacts found. Pass a vCard file with --enrich-from-vcards")
    return False


def x_warn_empty__mutmut_1(contacts, vcards):
    if vcards is None:
        logging.info("Enriching contacts from vCards")
    else:
        logging.warning("No contacts found. Pass a vCard file with --enrich-from-vcards")
    return False


def x_load__mutmut_orig(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def x_load__mutmut_1(path):
    with open(path, encoding="UTF-8") as f:
        return f.read()
EOF
}

@test "hunkline: a comment above the def doesn't shift the line when the def is in the diff" {
  cat > "$T/show" <<'EOF'
--- a
+++ a
@@ -3,6 +3,6 @@
 def _get_message_count(cursor, filter_empty):
     """Get the total number of messages to process."""
     try:
-        empty_filter = get_cond_for_empty(filter_empty)
+        empty_filter = None
EOF
  run bash "$MU" hunkline 107 < "$T/show"
  [ "$status" -eq 0 ]
  [ "$output" = 110 ]
}

@test "line: finds the mutated line in the source when a comment sits above the def" {
  mod_fixture
  # mutmut show for x_count__mutmut_2. Its text starts at the comment, so
  # the hunk counts 2 lines the def line doesn't, and hunkline says 13.
  cat > "$T/show" <<'EOF'
# pkg.mod.x_count__mutmut_2: survived
--- pkg/mod.py
+++ pkg/mod.py
@@ -4,7 +4,7 @@
     """Count items under limit."""
     n = 0
     for i in items:
-        if i < limit:
+        if i <= limit:
             n += 1
     return n
EOF
  [ "$(bash "$MU" hunkline 7 < "$T/show")" = 13 ]
  run bash "$MU" line pkg.mod.x_count__mutmut_2 "$R/sut/pkg/mod.py" < "$T/show"
  [ "$status" -eq 0 ]
  [ "$output" = 11 ]
}

@test "line: a method is found under its own class, not the first def of its name" {
  mod_fixture
  printf -- '--- a\n+++ a\n@@ -1,2 +1,2 @@\n def __init__(self, size):\n-    self.size = size\n+    self.size = None\n' > "$T/show"
  run bash "$MU" line 'pkg.mod.xǁBoxǁ__init____mutmut_1' "$R/sut/pkg/mod.py" < "$T/show"
  [ "$status" -eq 0 ]
  [ "$output" = 18 ]
}

@test "kind: sorts a change into its operator class" {
  k() { bash "$MU" kind "$1" "$2" | cut -f1; }
  [ "$(k '    n = foo(x)' '    n = None')" = none ]
  [ "$(k '    return total' '    return None')" = none ]
  [ "$(k '        if i < limit:' '        if i <= limit:')" = boundary ]
  [ "$(k 'if ts > 9999999999:' 'if ts > 10000000000:')" = boundary ]
  [ "$(k 'if a and b:' 'if a or b:')" = logic ]
  [ "$(k 'if not key:' 'if key:')" = negate ]
  [ "$(k 'if x is not None:' 'if x is None:')" = negate ]
  [ "$(k 'if a == b:' 'if a != b:')" = negate ]
  [ "$(k 'while True:' 'while False:')" = negate ]
  [ "$(k 'return a + b' 'return a - b')" = arith ]
  [ "$(k 'n += 1' 'n = 1')" = arith ]
  [ "$(k 'return x' 'return y')" = return ]
  [ "$(k 'return hmac.new(key, payload)' 'return hmac.new(payload)')" = other ]
  [ "$(k 'log("Hello")' 'log("XXHelloXX")')" = string ]
  [ "$(k 'break' 'continue')" = other ]
  [ "$(bash "$MU" kind 'if not key:' 'if key:' | cut -f2)" = "not -> ''" ]
  [ "$(bash "$MU" kind '        if i < limit:' '        if i <= limit:' | cut -f2)" = "< -> <=" ]
}

@test "catalog: every listed mutant of the file with its source line, kind and change" {
  mod_fixture
  printf '%s\n' pkg.mod.x_count__mutmut_1 pkg.mod.x_count__mutmut_2 pkg.mod.x_count__mutmut_3 \
    'pkg.mod.xǁBoxǁ__init____mutmut_1' 'pkg.mod.xǁBoxǁfits__mutmut_1' 'pkg.mod.xǁBoxǁfits__mutmut_2' \
    pkg.mod.x_warn_empty__mutmut_1 pkg.mod.x_load__mutmut_1 pkg.mod.x_gone__mutmut_1 pkg.other.x_count__mutmut_1 > "$T/ids"
  run bash "$MU" catalog "$R/work/mutants/pkg/mod.py" "$R/sut/pkg/mod.py" sut/pkg/mod.py < "$T/ids"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 8 ]
  [ "${lines[0]}" = $'pkg.mod.x_count__mutmut_1\tsut/pkg/mod.py\t9\tnone\t0 -> None' ]
  [ "${lines[1]}" = $'pkg.mod.x_count__mutmut_2\tsut/pkg/mod.py\t11\tboundary\t< -> <=' ]
  [ "${lines[2]}" = $'pkg.mod.x_count__mutmut_3\tsut/pkg/mod.py\t9\tboundary\t0 -> 1' ]
  [ "${lines[3]}" = $'pkg.mod.xǁBoxǁ__init____mutmut_1\tsut/pkg/mod.py\t18\tnone\tsize -> None' ]
  [ "${lines[4]}" = $'pkg.mod.xǁBoxǁfits__mutmut_1\tsut/pkg/mod.py\t21\tlogic\tand -> or' ]
  [[ ${lines[5]} == $'pkg.mod.xǁBoxǁfits__mutmut_2\tsut/pkg/mod.py\t22\tstring\t'* ]]
  [ "${lines[6]}" = $'pkg.mod.x_warn_empty__mutmut_1\tsut/pkg/mod.py\t28\tnegate\tnot -> \x27\x27' ]
  [[ ${lines[7]} == $'pkg.mod.x_load__mutmut_1\tsut/pkg/mod.py\t36\tstring\t'* ]]
}

@test "queue: every mutant once, files interleaved, None replacements late" {
  for f in a b; do
    for fn in f1 f2 f3; do
      for i in 1 2 3 4; do
        kind=boundary; [ "$i" -eq 1 ] && kind=none; [ "$i" -eq 2 ] && kind=string
        printf 'm.%s.x_%s__mutmut_%s\tsut/%s.py\t1\t%s\tx\n' "$f" "$fn" "$i" "$f" "$kind"
      done
    done
  done > "$T/catalog.tsv"
  run bash "$MU" queue 91 < "$T/catalog.tsv"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 24 ]
  [ "$(printf '%s\n' "${lines[@]}" | cut -f1 | sort -u | wc -l)" -eq 24 ]
  # files alternate
  [[ ${lines[0]} == m.a.* && ${lines[1]} == m.b.* && ${lines[2]} == m.a.* ]]
  # the first six picks are meaningful, one from each function
  [ "$(printf '%s\n' "${lines[@]:0:6}" | cut -f4 | sort -u)" = boundary ]
  [ "$(printf '%s\n' "${lines[@]:0:6}" | cut -f1 | sed 's/__mutmut_.*//' | sort -u | wc -l)" -eq 6 ]
  # no None replacement comes before the 12th place
  for i in $(seq 0 11); do [[ $(cut -f4 <<< "${lines[$i]}") != none ]]; done
  [ "$output" = "$(bash "$MU" queue 91 < "$T/catalog.tsv")" ]
}

@test "size: the next batch is what fits in the time left at the measured rate" {
  [ "$(bash "$MU" size 300 20 10 1000)" = 135 ]
  [ "$(bash "$MU" size 300 20 10 50)" = 50 ]
  [ "$(bash "$MU" size 0 20 10 50)" = 0 ]
  # a batch under a second counts as a second
  [ "$(bash "$MU" size 10 0 10 1000)" = 90 ]
}

@test "rows: tool results joined with the catalog, only for the mutants run" {
  printf 'm.a__mutmut_1\tsut/a.py\t3\tboundary\t< -> <=\nm.a__mutmut_2\tsut/a.py\t4\tnone\tx -> None\nm.a__mutmut_3\tsut/a.py\t5\tnegate\tnot -> \x27\x27\n' > "$T/catalog.tsv"
  printf 'm.a__mutmut_1\nm.a__mutmut_2\n' > "$T/ran.txt"
  printf '    m.a__mutmut_1: survived\n    m.a__mutmut_2: no tests\n    m.a__mutmut_3: killed\n' > "$T/results"
  run bash "$MU" rows "$T/catalog.tsv" "$T/ran.txt" < "$T/results"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = $'m.a__mutmut_1\tsut/a.py\t3\tsurvived\t< -> <=\tboundary' ]
  [ "${lines[1]}" = $'m.a__mutmut_2\tsut/a.py\t4\tno-tests\tx -> None\tnone' ]
}

@test "notests: a SUT with no tests scores every mutant no-tests, and the harness's kills still count after" {
  printf '# a comment\nm.a__mutmut_1\tsut/a.py\t3\tboundary\t< -> <=\nm.a__mutmut_2\tsut/a.py\t4\tnone\tx -> None\nm.b__mutmut_1\tsut/b.py\t7\tarith\t+ -> -\n' > "$T/catalog.tsv"
  run bash "$MU" notests "$T/catalog.tsv"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[0]}" = $'m.a__mutmut_1\tsut/a.py\t3\tno-tests\t< -> <=\tboundary' ]
  bash "$MU" notests "$T/catalog.tsv" > "$T/before.tsv"
  run bash "$MU" score "$T/before.tsv"
  [ "${lines[3]}" = $'all\t3\t0\t0\t3\t0.0%' ]
  [ "${lines[4]}" = $'meaningful\t2\t0\t0\t2\t0.0%' ]
  # The after phase runs the same ids against the harness. compare counts each as run in both.
  printf 'm.a__mutmut_1\tsut/a.py\t3\tkilled\t< -> <=\tboundary\nm.b__mutmut_1\tsut/b.py\t7\tsurvived\t+ -> -\tarith\n' > "$T/after.tsv"
  run bash "$MU" compare "$T/before.tsv" "$T/after.tsv"
  [ "$status" -eq 0 ]
  [ "${lines[3]}" = $'all\t2\t0\t1\t1\t0\t2\t0\t1' ]
}

@test "score adds a meaningful-only row from the kind column" {
  printf 'm1\tsut/a.py\t3\tkilled\tx\tnone\nm2\tsut/a.py\t4\tsurvived\tx\tboundary\nm3\tsut/a.py\t5\tkilled\tx\tnegate\nm4\tsut/a.py\t6\tkilled\tx\tstring\n' > "$T/r.tsv"
  run bash "$MU" score "$T/r.tsv"
  [ "$status" -eq 0 ]
  [ "${lines[2]}" = $'all\t4\t3\t1\t0\t75.0%' ]
  [ "${lines[3]}" = $'meaningful\t2\t1\t1\t0\t50.0%' ]
}

@test "triage: each survivor gets a class, a likely-equivalent flag and a reason" {
  mod_fixture
  cat > "$R/rows.tsv" <<'EOF'
pkg.mod.x_count__mutmut_2	sut/pkg/mod.py	11	survived	< -> <=	boundary
pkg.mod.x_count__mutmut_1	sut/pkg/mod.py	9	killed	0 -> None	none
pkg.mod.xǁBoxǁfits__mutmut_2	sut/pkg/mod.py	22	survived	"Box %s is too small for the item" -> "XXBox %s is too small for the itemXX"	string
pkg.mod.x_warn_empty__mutmut_1	sut/pkg/mod.py	28	survived	not -> ''	negate
pkg.mod.x_load__mutmut_1	sut/pkg/mod.py	36	survived	"utf-8" -> "UTF-8"	string
pkg.mod.x_count__mutmut_9	sut/pkg/mod.py	12	no-tests	+= -> =	arith
EOF
  run bash "$MU" triage "$R/rows.tsv" "$R"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'# id\tfile\tline\tchange\tclass\tequivalent\twhy' ]
  [ "${#lines[@]}" -eq 5 ]
  [[ ${lines[1]} == $'pkg.mod.x_count__mutmut_2\tsut/pkg/mod.py\t11\t< -> <=\tbehavior\tno\t'* ]]
  [[ ${lines[2]} == $'pkg.mod.xǁBoxǁfits__mutmut_2\tsut/pkg/mod.py\t22\t'*$'\twording-only\tno\t'* ]]
  [[ ${lines[3]} == $'pkg.mod.x_warn_empty__mutmut_1\tsut/pkg/mod.py\t28\tnot -> \x27\x27\tdocumented-message\tno\t'*'README.md:4'* ]]
  [[ ${lines[4]} == $'pkg.mod.x_load__mutmut_1\tsut/pkg/mod.py\t36\t'*$'\tlikely\t'* ]]
  run bash "$MU" classes <(bash "$MU" triage "$R/rows.tsv" "$R")
  [ "$output" = "1 behavior, 1 documented message, 1 wording-only, 1 likely equivalent" ]
}

@test "targets adds the top hotspots the RISK line left out" {
  targets_root
  printf 'STATUS: done\nRISK: sut/app/orders.py\n---\n' > "$R/.framer/recon/stakes.md"
  echo x > "$R/sut/app/main.py"
  printf '# rank\tpath\tfixes\tuntested\tchurn\trecent\tlast\n1\tsut/app/main.py\t7\t3\t71\t1\t2026-01-01\n2\tsut/app/pay/schema.sql\t5\t1\t9\t1\t2026-01-01\n3\tsut/app/util.py\t3\t1\t9\t1\t2026-01-01\n4\tsut/app/orders.py\t1\t1\t4\t1\t2026-01-01\n5\tsut/app/pay/card.py\t0\t1\t4\t1\t2026-01-01\n' > "$R/.framer/recon/hotspots.tsv"
  run bash "$MU" targets "$R/.framer" py
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/app/main.py\nsut/app/util.py\nsut/app/orders.py' ]
  MUTATION_HOTSPOTS=0 run bash "$MU" targets "$R/.framer" py
  [ "$output" = "sut/app/orders.py" ]
}

# Run 10's RISK line held 4 modules, and ios_handler, 5th by hotspots, had
# no mutant, though stakes.md ranked iOS parsing 4th and the cut named iOS
# (testFramer-own.194).
@test "targets adds the modules stakes.md or the cut names, after the risk files" {
  targets_root
  mkdir -p "$R/sut/app/tests"
  for f in app/ios_handler.py app/ios_media.py app/crypt.py app/vcards.py app/__main__.py app/tests/test_orders.py; do echo x > "$R/sut/$f"; done
  git -C "$R" add -A
  printf 'STATUS: done\nRISK: sut/app/orders.py\n---\nRanked areas\n1. Orders: sut/app/orders.py\n2. Decryption: app/crypt.py, lower blast.\nPersonal data in vcards.py. Seen tests: test_orders.py\nHoles: main has no test\n' > "$R/.framer/recon/stakes.md"
  printf 'CUT LINE:     Android e2e + 4 comp by T+75. iOS comp last [claude]\n' > "$R/.framer/report.md"
  printf '# rank\tpath\tfixes\tuntested\tchurn\trecent\tlast\n1\tsut/app/vcards.py\t0\t1\t4\t1\t2026-01-01\n' > "$R/.framer/recon/hotspots.tsv"
  run bash "$MU" targets "$R/.framer" py
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/app/orders.py\nsut/app/vcards.py\nsut/app/crypt.py\nsut/app/ios_handler.py\nsut/app/ios_media.py' ]
  # A word of the cut matches only a module's first name part, and a
  # dunder module or a test file never matches by a word.
  printf 'CUT LINE:     handler and media e2e by T+75 [claude]\n' > "$R/.framer/report.md"
  run bash "$MU" targets "$R/.framer" py
  [ "$output" = $'sut/app/orders.py\nsut/app/vcards.py\nsut/app/crypt.py' ]
}

# Run demo-qs-1's RISK line named reports.py, the HTML tear sheet. mutmut
# spent over 6 minutes on its mutants and no mutant ran (testFramer-own.245).
render_root() {
  R="$T/rroot"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$R/sut/qs/_plot" "$R/.framer/recon" "$R/.framer/logs/mutation"
  touch "$R/sut/qs/__init__.py" "$R/sut/qs/_plot/__init__.py"
  printf 'from . import plots, reports, stats\n' > "$R/sut/qs/__init__.py"
  printf 'from . import utils as _u\nfrom ._mc import run\ndef sharpe(r):\n    return r\n' > "$R/sut/qs/stats.py"
  printf 'import numpy\ndef prep(r):\n    return r\n' > "$R/sut/qs/utils.py"
  # A lazy plot import inside a function doesn't make a module render.
  printf 'def run():\n    from . import plots\n    return plots\n' > "$R/sut/qs/_mc.py"
  printf 'import matplotlib.pyplot as plt\n' > "$R/sut/qs/_plot/core.py"
  printf 'from qs._plot.core import *\n' > "$R/sut/qs/plots.py"
  printf 'from . import plots\ntry:\n    from IPython.display import HTML\nexcept ImportError:\n    pass\ndef html(r):\n    return r\n' > "$R/sut/qs/reports.py"
  git init -q "$R" && git -C "$R" add -A
  printf 'STATUS: done\nRISK: sut/qs/stats.py, sut/qs/utils.py, sut/qs/reports.py\n---\n' > "$R/.framer/recon/stakes.md"
}

@test "targets leaves out a module that renders output and names it in left-out.tsv" {
  render_root
  run bash "$MU" targets "$R/.framer" py
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "mutants.sh: left out sut/qs/reports.py: renders output, imports IPython.display" ]
  [ "${lines[1]}" = sut/qs/stats.py ]
  [ "${lines[2]}" = sut/qs/utils.py ]
  [ "${#lines[@]}" -eq 3 ]
  [ "$(cat "$R/.framer/logs/mutation/left-out.tsv")" = $'sut/qs/reports.py\trender\trenders output, imports IPython.display' ]
  run python3 "$BATS_TEST_DIRNAME/mutants.py" render "$R/sut" qs/plots.py qs/_plot/core.py qs/_mc.py qs/stats.py
  [ "$output" = $'qs/plots.py\timports qs._plot.core\nqs/_plot/core.py\timports matplotlib' ]
}

@test "targets keeps rendering modules when every target renders, or with MUTATION_RENDER=keep" {
  render_root
  MUTATION_RENDER=keep run bash "$MU" targets "$R/.framer" py
  [ "$output" = $'sut/qs/stats.py\nsut/qs/utils.py\nsut/qs/reports.py' ]
  [ ! -s "$R/.framer/logs/mutation/left-out.tsv" ]
  printf 'STATUS: done\nRISK: sut/qs/reports.py, sut/qs/plots.py\n---\n' > "$R/.framer/recon/stakes.md"
  run bash "$MU" targets "$R/.framer" py
  [ "$output" = $'sut/qs/reports.py\nsut/qs/plots.py' ]
}

@test "triage: a flipped guard on a raise is behavior, its message text is wording" {
  R="$T/root2"
  mkdir -p "$R/sut"
  printf 'def top(n):\n    if n < 0:\n        raise ValueError("n must be 0 or more")\n    return n\n' > "$R/sut/c.py"
  printf 'c.x_top__mutmut_1\tsut/c.py\t2\tsurvived\t< -> <=\tboundary\nc.x_top__mutmut_4\tsut/c.py\t3\tsurvived\t"n must be 0 or more" -> "XXn must be 0 or moreXX"\tstring\n' > "$R/rows.tsv"
  run bash "$MU" triage "$R/rows.tsv" "$R"
  [ "$status" -eq 0 ]
  [ "$(cut -f5 <<< "${lines[1]}")" = behavior ]
  [ "$(cut -f5 <<< "${lines[2]}")" = wording-only ]
}

@test "triage: help and description text in argparse is wording, a subcommand name is behavior" {
  R="$T/root3"
  mkdir -p "$R/sut"
  printf 'import argparse\np = argparse.ArgumentParser(prog="tally", description="Count the words in a file.")\nsub = p.add_subparsers(dest="cmd", required=True)\nt = sub.add_parser("top", help="the N most common words")\n' > "$R/sut/m.py"
  cat > "$R/rows.tsv" <<'EOF'
m.x_main__mutmut_5	sut/m.py	2	survived	description="Count the words in a file." -> ''	other
m.x_main__mutmut_6	sut/m.py	2	survived	"Count the words in a file." -> "XXCount the words in a file.XX"	string
m.x_main__mutmut_22	sut/m.py	4	survived	"the N most common words" -> None	none
m.x_main__mutmut_23	sut/m.py	4	survived	"top" -> "XXtopXX"	string
m.x_main__mutmut_19	sut/m.py	3	survived	True -> False	negate
EOF
  run bash "$MU" triage "$R/rows.tsv" "$R"
  [ "$status" -eq 0 ]
  [ "$(cut -f5 <<< "${lines[1]}")" = wording-only ]
  [ "$(cut -f5 <<< "${lines[2]}")" = wording-only ]
  [ "$(cut -f5 <<< "${lines[3]}")" = wording-only ]
  [ "$(cut -f5 <<< "${lines[4]}")" = behavior ]
  [ "$(cut -f5 <<< "${lines[5]}")" = behavior ]
}

@test "triage: moving a report from stderr to stdout is behavior" {
  R="$T/root4"
  mkdir -p "$R/sut"
  printf 'import sys\ndef f(e):\n    print(f"tally: {e}", file=sys.stderr)\n' > "$R/sut/p.py"
  printf 'p.x_f__mutmut_1\tsut/p.py\t3\tsurvived\tfile=sys.stderr -> \x27\x27\tother\np.x_f__mutmut_2\tsut/p.py\t3\tsurvived\tsys.stderr -> None\tnone\np.x_f__mutmut_3\tsut/p.py\t3\tsurvived\tf"tally: {e}" -> None\tnone\n' > "$R/rows.tsv"
  run bash "$MU" triage "$R/rows.tsv" "$R"
  [ "$(cut -f5 <<< "${lines[1]}")" = behavior ]
  [ "$(cut -f5 <<< "${lines[2]}")" = behavior ]
  [ "$(cut -f5 <<< "${lines[3]}")" = wording-only ]
}

# testFramer-own.169: run 9 hid _get_json_files__mutmut_11, SystemExit(1) to
# SystemExit(None), as wording because a log line sits above it. An exit
# code is what a caller sees, so it's behavior. The text of an exit stays a
# message.
@test "triage: an exit code change is behavior, and only an exit's text is wording" {
  R="$T/root5"
  mkdir -p "$R/sut"
  cat > "$R/sut/u.py" <<'EOF'
import logging
import sys


def get_json_files(names):
    json_files = [f for f in names if f.endswith('.json')]
    if not json_files:
        logging.error("No JSON files found in the source directory.")
        raise SystemExit(1)
    return json_files


def need(path):
    if not path:
        sys.exit("give a path to read")
    print("reading", file=sys.stderr)
    exit(2)
EOF
  cat > "$R/rows.tsv" <<'EOF'
u.x_get_json_files__mutmut_11	sut/u.py	9	survived	1 -> None	none
u.x_get_json_files__mutmut_12	sut/u.py	9	survived	1 -> 2	boundary
u.x_need__mutmut_1	sut/u.py	15	survived	"give a path to read" -> None	none
u.x_need__mutmut_2	sut/u.py	15	survived	"give a path to read" -> "XXgive a path to readXX"	string
u.x_need__mutmut_3	sut/u.py	17	survived	2 -> None	none
u.x_get_json_files__mutmut_9	sut/u.py	8	survived	"No JSON files found in the source directory." -> None	none
EOF
  run bash "$MU" triage "$R/rows.tsv" "$R"
  [ "$status" -eq 0 ]
  [[ ${lines[1]} == $'u.x_get_json_files__mutmut_11\tsut/u.py\t9\t1 -> None\tbehavior\tno\tchanges the exit code a caller sees' ]]
  [ "$(cut -f5 <<< "${lines[2]}")" = behavior ]
  # sys.exit("text") exits 1, and None makes it exit 0.
  [ "$(cut -f5,7 <<< "${lines[3]}")" = $'behavior\tchanges the exit code a caller sees' ]
  [ "$(cut -f5 <<< "${lines[4]}")" = wording-only ]
  [ "$(cut -f5 <<< "${lines[5]}")" = behavior ]
  [ "$(cut -f5 <<< "${lines[6]}")" = wording-only ]
}

# testFramer-own.162: run 9's merge__mutmut_22 and _29 pass None for a name
# the callee only logs. Two survivor beads pinned log text for them.
@test "triage: an argument the callee only logs is wording-only, one it acts on is behavior" {
  R="$T/root6"
  mkdir -p "$R/sut"
  cat > "$R/sut/m.py" <<'EOF'
import logging
import os
import shutil


class Merger:
    def _copy_new_file(self, source_path, target_path, target_dir, json_file):
        logging.info(f"Copying '{json_file}' to target directory...")
        os.makedirs(target_dir, exist_ok=True)
        shutil.copy2(source_path, target_path)

    def _merge_json_file(self, source_path, target_path, json_file):
        logging.info(f"Merging '{json_file}'...", extra={"clear": True})
        if os.path.getsize(source_path):
            logging.info(f"Changes detected in '{json_file}', updating target file...")

    def merge(self, source_dir, target_dir, json_files):
        for json_file in json_files:
            source_path = os.path.join(source_dir, json_file)
            target_path = os.path.join(target_dir, json_file)
            if not os.path.exists(target_path):
                self._copy_new_file(source_path, target_path, target_dir, json_file)
            else:
                self._merge_json_file(source_path, target_path, json_file=json_file)


def note(name, out):
    print(f"wrote {name}")
    out.append(name)


def run(names, out):
    for n in names:
        note(n, out)
EOF
  cat > "$R/rows.tsv" <<'EOF'
m.xǁMergerǁmerge__mutmut_22	sut/m.py	22	survived	json_file -> None	none
m.xǁMergerǁmerge__mutmut_29	sut/m.py	24	survived	json_file=json_file -> json_file=None	none
m.xǁMergerǁmerge__mutmut_20	sut/m.py	22	survived	target_dir -> None	none
m.x_run__mutmut_1	sut/m.py	34	survived	n -> None	none
EOF
  run bash "$MU" triage "$R/rows.tsv" "$R"
  [ "$status" -eq 0 ]
  [ "$(cut -f5,7 <<< "${lines[1]}")" = $'wording-only\tthe argument reaches only log text in _copy_new_file' ]
  [ "$(cut -f5,7 <<< "${lines[2]}")" = $'wording-only\tthe argument reaches only log text in _merge_json_file' ]
  [ "$(cut -f5 <<< "${lines[3]}")" = behavior ]
  [ "$(cut -f5 <<< "${lines[4]}")" = behavior ]
}

# testFramer-own.139: the value bar. Run 8 made 12 survivor beads from the
# argparse block of its top hotspot. tests/run8 holds that run's survivor
# rows and source, with names changed.

run8_rows() {
  R8="$BATS_TEST_DIRNAME/../../tests/run8"
  awk -F'\t' -v OFS='\t' 'NR == FNR { k[$1] = $6; next }
    $1 ~ /setup_argument_parser__mutmut_(9|12|15|18|38|44|68|92|109|115|133|151)$/ { print $1, $2, $3, "survived", $4, k[$1] }' \
    "$R8/.framer/gain/mutants-before.tsv" "$R8/.framer/gain/survivors-before.tsv" > "$T/rows.tsv"
}

@test "triage: run 8's 12 survivor beads class as equivalent or wording-only" {
  run8_rows
  [ "$(grep -c . "$T/rows.tsv")" -eq 12 ]
  run bash "$MU" triage "$T/rows.tsv" "$R8"
  [ "$status" -eq 0 ]
  echo "$output" > "$T/out.tsv"
  # 7 dest=None, which argparse fills back from the flag.
  [ "$(awk -F'\t' '$6 == "likely" && $7 ~ /argparse derives dest/' "$T/out.tsv" | wc -l)" -eq 7 ]
  grep -qP '__mutmut_18\t.*\tlikely\targparse derives dest debug from the flag' "$T/out.tsv"
  grep -qP '__mutmut_44\t.*\tlikely\targparse derives dest robot from the flag' "$T/out.tsv"
  # 5 --help strings: 3 of the description and epilog, 2 group titles.
  [ "$(awk -F'\t' '$5 == "wording-only" && $7 ~ /only --help shows/' "$T/out.tsv" | wc -l)" -eq 5 ]
  grep -qP '__mutmut_9\t.*\twording-only\tno\tchanges the description text of ArgumentParser\(\)' "$T/out.tsv"
  grep -qP '__mutmut_15\t.*\twording-only\tno\tchanges the epilog text of ArgumentParser\(\)' "$T/out.tsv"
  grep -qP '__mutmut_38\t.*\twording-only\tno\tchanges the title text of add_argument_group\(\)' "$T/out.tsv"
  run bash "$MU" classes "$T/out.tsv"
  [ "$output" = "0 behavior, 0 documented message, 5 wording-only, 7 likely equivalent" ]
}

@test "triage: run 8's description mutants are wording-only though the README quotes the blurb" {
  R8="$BATS_TEST_DIRNAME/../../tests/run8"
  awk -F'\t' -v OFS='\t' '$1 ~ /setup_argument_parser__mutmut_([2-9]|1[0-2])$/ { print $1, $2, $3, "survived", $5, $6 }' \
    "$R8/.framer/gain/mutants-before.tsv" > "$T/rows.tsv"
  [ "$(grep -c . "$T/rows.tsv")" -eq 11 ]
  # In run 8 a README line held the description, so 5 of these read as
  # documented-message. A program's blurb in its README is no contract.
  mkdir -p "$T/r8/sut"
  cp -r "$R8/sut/chat_exporter" "$T/r8/sut/"
  printf 'A customizable Robot and HandOS/SlateOS Messenger database parser that will give you the history of your Messenger conversations in HTML and JSON.\n' > "$T/r8/sut/README.md"
  run bash "$MU" triage "$T/rows.tsv" "$T/r8"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "${lines[@]:1}" | cut -f5 | sort | uniq -c | xargs)" = "11 wording-only" ]
}

@test "compare --root: a --help mutant a harness test killed leaves the score too" {
  R8="$BATS_TEST_DIRNAME/../../tests/run8"
  awk -F'\t' -v OFS='\t' '$1 ~ /setup_argument_parser__mutmut_(10|11)$/ || $1 ~ /x_validate_args__mutmut_1$/' \
    "$R8/.framer/gain/mutants-before.tsv" > "$T/b.tsv"
  awk -F'\t' -v OFS='\t' '{ $4 = "killed"; print }' "$T/b.tsv" > "$T/h.tsv"
  run bash "$MU" compare "$T/b.tsv" "$T/h.tsv"
  [ "${lines[2]}" = $'all\t3\t0\t3\t0\t0\t1\t0\t1' ]
  run bash "$MU" compare "$T/b.tsv" "$T/h.tsv" --root "$R8"
  [ "${lines[2]}" = $'all\t1\t0\t1\t0\t2\t1\t0\t1' ]
}

@test "triage: help text a doc quotes is still wording-only, and a help=( ) block counts" {
  R="$T/root5"
  mkdir -p "$R/sut"
  printf 'Tally counts the words in a file and prints the top ones.\n' > "$R/sut/README.md"
  cat > "$R/sut/m.py" <<'PY'
import argparse
p = argparse.ArgumentParser(
    description="Tally counts the words in a file "
    "and prints the top ones.")
p.add_argument(
    "--top",
    type=int,
    help=("How many words to print. "
          "Ties keep file order."),
)
PY
  cat > "$R/rows.tsv" <<'EOF2'
m.x_main__mutmut_1	sut/m.py	3	survived	"Tally counts the words in a file " -> None	none
m.x_main__mutmut_2	sut/m.py	9	survived	"Ties keep file order." -> "XXTies keep file order.XX"	string
m.x_main__mutmut_3	sut/m.py	7	survived	type=int, -> help=("How many words to print. "	other
EOF2
  run bash "$MU" triage "$R/rows.tsv" "$R"
  [ "$status" -eq 0 ]
  [ "$(cut -f5 <<< "${lines[1]}")" = wording-only ]
  [ "$(cut -f5 <<< "${lines[2]}")" = wording-only ]
  [[ ${lines[2]} == *"changes the help text of add_argument()"* ]]
  [ "$(cut -f5,6 <<< "${lines[3]}")" = $'behavior\tno' ]
}

@test "triage: dropping a default argparse already uses is equivalent, a renamed dest or a dropped flag isn't" {
  R="$T/root6"
  mkdir -p "$R/sut"
  cat > "$R/sut/m.py" <<'PY'
import argparse
p = argparse.ArgumentParser()
p.add_argument("-v", "--verbose", dest="verbose", default=False, action="store_true", help="say more")
p.add_argument("--out-dir", dest="out_dir", default=None, help="where to write")
p.add_argument("--call-db", dest="call_db_hand", default=None, help="the call database")
p.add_argument("--keep", dest="keep", default=True, action="store_true", help="keep files")
PY
  cat > "$R/rows.tsv" <<'EOF2'
m.x_main__mutmut_1	sut/m.py	3	survived	default=False, -> action="store_true",	other
m.x_main__mutmut_2	sut/m.py	4	survived	dest="out_dir", -> default=None,	other
m.x_main__mutmut_3	sut/m.py	4	survived	default=None, -> help="where to write"	other
m.x_main__mutmut_4	sut/m.py	5	survived	"call_db_hand" -> None	none
m.x_main__mutmut_5	sut/m.py	3	survived	"--verbose", -> ''	other
m.x_main__mutmut_6	sut/m.py	6	survived	default=True, -> action="store_true",	other
m.x_main__mutmut_7	sut/m.py	4	survived	"out_dir" -> "XXout_dirXX"	string
EOF2
  run bash "$MU" triage "$R/rows.tsv" "$R"
  [ "$status" -eq 0 ]
  [ "$(cut -f6 <<< "${lines[1]}")" = likely ]
  [[ ${lines[1]} == *"default=False is what argparse uses for action store_true anyway"* ]]
  [ "$(cut -f6 <<< "${lines[2]}")" = likely ]
  [[ ${lines[2]} == *"argparse derives dest out_dir from the flag"* ]]
  [ "$(cut -f6 <<< "${lines[3]}")" = likely ]
  [ "$(cut -f5,6 <<< "${lines[4]}")" = $'behavior\tno' ]
  [ "$(cut -f5,6 <<< "${lines[5]}")" = $'behavior\tno' ]
  [ "$(cut -f5,6 <<< "${lines[6]}")" = $'behavior\tno' ]
  [ "$(cut -f5,6 <<< "${lines[7]}")" = $'behavior\tno' ]
}

@test "score with a survivors file leaves the equivalent and wording-only mutants out" {
  printf 'm1\tsut/a.py\t3\tkilled\tx\tnone\nm2\tsut/a.py\t4\tsurvived\tx\tboundary\nm3\tsut/a.py\t5\tsurvived\tx\tstring\nm4\tsut/a.py\t6\tsurvived\tx\tnone\n' > "$T/r.tsv"
  printf '# id\tfile\tline\tchange\tclass\tequivalent\twhy\nm2\tsut/a.py\t4\tx\tbehavior\tno\tw\nm3\tsut/a.py\t5\tx\twording-only\tno\tw\nm4\tsut/a.py\t6\tx\tbehavior\tlikely\tw\n' > "$T/s.tsv"
  run bash "$MU" score "$T/r.tsv" "$T/s.tsv"
  [ "$status" -eq 0 ]
  [ "${lines[2]}" = $'all\t2\t1\t1\t0\t50.0%' ]
  [ "${lines[4]}" = $'left-out\t2' ]
  run bash "$MU" score "$T/r.tsv"
  [ "${lines[2]}" = $'all\t4\t1\t3\t0\t25.0%' ]
  [ "${#lines[@]}" -eq 4 ]
}

# testFramer-own.142: before and after share a denominator.

@test "compare: only mutants both phases ran count, per file, and left-out ones are named" {
  printf 'm1\tsut/a.py\t1\tkilled\tx\tnone\nm2\tsut/a.py\t2\tsurvived\tx\tboundary\nm3\tsut/a.py\t3\tsurvived\tx\tnegate\nm4\tsut/b.py\t1\tsurvived\tx\tstring\nm5\tsut/b.py\t2\tsurvived\tx\tnone\n' > "$T/b.tsv"
  # The after phase ran m1, m2 and m4, and stopped before m3 and m5.
  printf 'm1\tsut/a.py\t1\tsurvived\tx\tnone\nm2\tsut/a.py\t2\tkilled\tx\tboundary\nm4\tsut/b.py\t1\tkilled\tx\tstring\nm9\tsut/b.py\t9\tkilled\tx\tlogic\n' > "$T/h.tsv"
  printf 'm4\tsut/b.py\t1\tx\twording-only\tno\tw\n' > "$T/s.tsv"
  run bash "$MU" compare "$T/b.tsv" "$T/h.tsv" "$T/s.tsv"
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = $'sut/a.py\t2\t1\t2\t1\t0\t1\t0\t1' ]
  [ "${lines[2]}" = $'sut/b.py\t0\t0\t0\t1\t1\t0\t0\t0' ]
  [ "${lines[3]}" = $'all\t2\t1\t2\t2\t1\t1\t0\t1' ]
}

# An unclocked run mutates the whole SUT, not the risk files alone
# (testFramer-1mq.2). The ranked files still run first.
@test "targets with MUTATION_SCOPE=all adds every other source file, less tests, docs and examples" {
  targets_root
  mkdir -p "$R/sut/app/tests" "$R/sut/docs" "$R/sut/examples"
  for f in app/zeta.py app/tests/test_orders.py app/conftest.py docs/conf.py examples/demo.py app/notes.txt; do echo x > "$R/sut/$f"; done
  git -C "$R" add -A
  printf 'STATUS: done\nRISK: sut/app/orders.py\n---\n' > "$R/.framer/recon/stakes.md"
  run bash "$MU" targets "$R/.framer" py
  [ "$status" -eq 0 ]
  [ "$output" = "sut/app/orders.py" ]
  MUTATION_SCOPE=all run bash "$MU" targets "$R/.framer" py
  [ "$status" -eq 0 ]
  [ "$output" = $'sut/app/orders.py\nsut/app/pay/__init__.py\nsut/app/pay/bank.py\nsut/app/pay/card.py\nsut/app/pay/fees.py\nsut/app/util.py\nsut/app/zeta.py' ]
}

@test "targets reads MUTATION_SCOPE and the file counts from run.env, last value winning" {
  targets_root
  printf 'STATUS: done\nRISK: sut/app/pay/\n---\n' > "$R/.framer/recon/stakes.md"
  printf 'MUTATION_DIR_FILES=2\nMUTATION_DIR_FILES=1\n' > "$R/.framer/run.env"
  run bash "$MU" targets "$R/.framer" py
  [ "$output" = "sut/app/pay/__init__.py" ]
  grep -E '^MUTATION_SCOPE=' "$BATS_TEST_DIRNAME/../framer-run/unclocked.env" >> "$R/.framer/run.env"
  run bash "$MU" targets "$R/.framer" py
  [ "${lines[0]}" = "sut/app/pay/__init__.py" ]
  [ "${#lines[@]}" -eq 6 ]
  # The environment still wins over run.env.
  MUTATION_SCOPE=risk run bash "$MU" targets "$R/.framer" py
  [ "$output" = "sut/app/pay/__init__.py" ]
}
