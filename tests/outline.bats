#!/usr/bin/env bats
# outline.py reads each function's decisions with tree-sitter
# (testFramer-own.155): the shape the file view's branch tree draws. It runs
# through uv with pinned wheels, so these tests need uv and its cache.

setup() {
  T="$BATS_TEST_DIRNAME/../skills/framer-run/tree"
  D="$BATS_TEST_TMPDIR"
  command -v uv >/dev/null || skip "needs uv"
}

# arms <file> <function>: one line per decision, "kind@line weak? : arm labels".
arms() {
  python3 "$T/outline.py" "$1" > "$D/out.json"
  python3 - "$D/out.json" "$2" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
fn = next(f for o in doc["files"].values() for f in o["functions"] if f["name"] == sys.argv[2])
def walk(ds, depth):
    for d in ds:
        print("%s%s@%d%s: %s" % ("  " * depth, d["kind"], d["line"], " weak" if d["weak"] else "",
                                  " | ".join(a["label"] + ("*" if a["implicit"] else "") for a in d["arms"])))
        for a in d["arms"]:
            walk(a["decisions"], depth + 1)
walk(fn["decisions"], 0)
PY
}

@test "python: if, elif and else arms, a loop's exit, try and except, match, and early exits" {
  cat > "$D/m.py" <<'EOF'
def pick(n, xs):
    if n > 5:
        return "big"
    elif n == 2 or n == 3:
        n += 1
    else:
        pass
    for x in xs:
        if x: break
    try:
        n = int(n)
    except ValueError:
        raise
    finally:
        xs.clear()
    match n:
        case 1:
            return "one"
        case _:
            pass
    return "done"
EOF
  run arms "$D/m.py" pick
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = 'if@2 weak: then | elif n == 2 or n == 3 | else' ]
  [ "${lines[1]}" = '  exit@3: ' ]
  [ "${lines[2]}" = 'loop@8: body | exit*' ]
  [ "${lines[3]}" = '  if@9: then | no else*' ]
  [ "${lines[4]}" = 'try@10 weak: try | except ValueError | finally' ]
  [ "${lines[5]}" = '  exit@13: ' ]
  [ "${lines[6]}" = 'switch@16 weak: case 1 | case _' ]
  [ "${lines[7]}" = '  exit@18: ' ]
  # The last return is the function's normal way out, so it isn't listed.
  [ "${#lines[@]}" -eq 8 ]
  grep -q '"by":"tree-sitter 0.25.2, tree-sitter-python 0.25.0"' "$D/out.json"
}

@test "typescript: an else-if chain, a one-line if, a switch, and a nested function kept apart" {
  cat > "$D/m.ts" <<'EOF'
export function grade(n: number): string {
  if (n > 90) {
    return "a";
  } else if (n > 80) {
    n++;
  } else {
    n--;
  }
  if (n < 0) n = 0;
  const f = (k: number) => { if (k) return 1; return 2; };
  switch (n) {
    case 1: return "one";
    default: break;
  }
  while (n > 0 && f(n)) n--;
  return "f";
}
EOF
  run arms "$D/m.ts" grade
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = 'if@2: then | else if n > 80 | else' ]
  [ "${lines[1]}" = '  exit@3: ' ]
  [ "${lines[2]}" = 'if@9: then | no else*' ]
  [ "${lines[3]}" = 'switch@11 weak: case 1 | default' ]
  [ "${lines[4]}" = '  exit@12: ' ]
  [ "${lines[5]}" = 'loop@15 weak: body | exit*' ]
  [ "${#lines[@]}" -eq 6 ]
  run arms "$D/m.ts" f
  [ "${lines[0]}" = 'if@10: then | no else*' ]
  grep -q 'tree-sitter-typescript 0.23.2' "$D/out.json"
}

@test "go: if with an initializer, else if, a range loop and a tagless switch, on the sut-cli sample" {
  run arms "$BATS_TEST_DIRNAME/connectors/go-sample/main.go" sumInput
  echo "$output"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = 'if@85: then | no else*' ]
  [ "${lines[1]}" = '  if@87: then | no else*' ]
  [ "${lines[2]}" = '    exit@89: ' ]
  [[ "$output" == *'switch@101 weak: case errors.Is(err, ErrNoColumn) | case errors.As(err, &badValue), errors.As(err, &badCSV) | default'* ]]
  grep -q 'tree-sitter-go 0.25.0' "$D/out.json"
}

@test "a case's lines stop where the next case starts, and arms carry their statement lines" {
  python3 "$T/outline.py" "$BATS_TEST_DIRNAME/connectors/go-sample/main.go" > "$D/out.json"
  run jq -c '[.files[].functions[] | select(.name == "run") | .decisions[] | select(.kind == "switch") | .arms[] | [.line, .end, .stmts]]' "$D/out.json"
  echo "$output"
  [ "$output" = '[[44,45,[45]],[46,47,[47]],[48,49,[49]]]' ]
}

@test "a language with no grammar gets no outline, and FRAMER_OUTLINE=off turns it off" {
  printf 'fn main() {}\n' > "$D/m.rs"
  run python3 "$T/outline.py" "$D/m.rs"
  [ "$status" -eq 0 ]
  [ "$output" = '{"by":null,"files":{}}' ]
  printf 'def f():\n    return 1\n' > "$D/m.py"
  FRAMER_OUTLINE=off run python3 "$T/outline.py" "$D/m.py"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FRAMER_OUTLINE is off"* ]]
}

@test "hostile source text stays data in labels" {
  printf 'def f(x):\n    if x == "<img src=x onerror=alert(1)>":\n        return 1\n    return 2\n' > "$D/m.py"
  python3 "$T/outline.py" "$D/m.py" > "$D/out.json"
  run jq -r '.files[].functions[0].decisions[0].text' "$D/out.json"
  [ "$output" = 'if x == "<img src=x onerror=alert(1)>":' ]
}

@test "the rig's outline venv runs before uv, so a VM with no uv cache still gets outlines (testFramer-own.164)" {
  # A stand-in venv whose python answers the --stdin request. No uv on PATH.
  mkdir -p "$D/venv/bin" "$D/nouv"
  cat > "$D/venv/bin/python3" <<'SH'
#!/usr/bin/env bash
echo "$*" > "$(dirname "$0")/../called"
cat > /dev/null
echo '{"by":"tree-sitter 9.9","files":{"m.py":{"lang":"python","functions":[]}}}'
SH
  chmod +x "$D/venv/bin/python3"
  ln -s "$(command -v python3)" "$D/nouv/python3"
  for c in bash cat dirname; do ln -s "$(command -v $c)" "$D/nouv/$c"; done
  printf 'def f():\n    return 1\n' > "$D/m.py"
  cd "$D"
  PATH="$D/nouv" FRAMER_OUTLINE_VENV="$D/venv" run python3 "$T/outline.py" m.py
  [ "$status" -eq 0 ]
  [[ $output == *'"by":"tree-sitter 9.9"'* ]]
  [[ $(cat "$D/venv/called") == *"outline.py --stdin" ]]
  # With no venv and no uv, the reason names both.
  PATH="$D/nouv" FRAMER_OUTLINE_VENV="$D/none" run python3 "$T/outline.py" m.py
  [ "$status" -eq 1 ]
  [[ $output == *"tree-sitter didn't run"* ]]
  [[ $output == *"lib/prewarm.sh devbox"* ]]
}
