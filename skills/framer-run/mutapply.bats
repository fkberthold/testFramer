#!/usr/bin/env bats
# Tests for mutapply.py, which puts one mutmut mutant into the function its
# id names (testFramer-own.209). mutmut 3.8.1's own apply takes the first
# method with the name in any class, so run 11's kill check put
# Message.__init__'s mutants into Timing.__init__.

setup() {
  A="$BATS_TEST_DIRNAME/mutapply.py"
  D="$BATS_TEST_TMPDIR"
  # Two classes with an __init__ each, and a top-level function.
  cat > "$D/orig.py" <<'PY'
class Timing:
    def __init__(self, offset):
        self.offset = offset


class Message:
    @classmethod
    def make(cls):
        return cls(1)

    def __init__(self, n, timing=Timing(0)):
        self.n = n


def size(s):
    return int(s) * 1024
PY
  # mutmut's generated file: each mutant a renamed copy beside the original.
  cat > "$D/mutants.py" <<'PY'
class Timing:
    def xǁTimingǁ__init____mutmut_orig(self, offset):
        self.offset = offset

    def xǁTimingǁ__init____mutmut_1(self, offset):
        self.offset = None


class Message:
    def xǁMessageǁ__init____mutmut_orig(self, n, timing=Timing(0)):
        self.n = n

    def xǁMessageǁ__init____mutmut_1(self, n, timing=Timing(0)):
        self.n = None


def x_size__mutmut_1(s):
    return int(s) / 1024
PY
}

@test "mutapply: a method mutant goes into its own class, not the first method with the name" {
  run python3 "$A" apply "$D/mutants.py" "$D/orig.py" 'pkg.m.xǁMessageǁ__init____mutmut_1' "$D/out.py"
  [ "$status" -eq 0 ]
  # Timing keeps its body, Message's __init__ takes the mutant, and the decorator above make stays.
  grep -qx '        self.offset = offset' "$D/out.py"
  grep -qx '        self.n = None' "$D/out.py"
  grep -qx '    def __init__(self, n, timing=Timing(0)):' "$D/out.py"
  grep -qx '    @classmethod' "$D/out.py"
  python3 -c "import ast, sys; ast.parse(open(sys.argv[1]).read())" "$D/out.py"
  run python3 "$A" check "$D/orig.py" "$D/out.py" 'pkg.m.xǁMessageǁ__init____mutmut_1'
  [ "$status" -eq 0 ]
}

@test "mutapply: a top-level function mutant replaces that function" {
  run python3 "$A" apply "$D/mutants.py" "$D/orig.py" 'pkg.m.x_size__mutmut_1' "$D/out.py"
  [ "$status" -eq 0 ]
  grep -qx '    return int(s) / 1024' "$D/out.py"
  [ "$(diff "$D/orig.py" "$D/out.py" | grep -c '^[<>]')" -eq 2 ]
}

@test "mutapply: check fails a mutant that landed in another class's method, or broke the file" {
  # What mutmut 3.8.1 does: Message's mutant body in Timing's __init__.
  sed '3s/.*/        self.n = None/' "$D/orig.py" > "$D/wrong.py"
  run python3 "$A" check "$D/orig.py" "$D/wrong.py" 'pkg.m.xǁMessageǁ__init____mutmut_1'
  [ "$status" -eq 1 ]
  [[ $output == *"outside Message.__init__"* ]]
  printf 'def size(s:\n' > "$D/broken.py"
  run python3 "$A" check "$D/orig.py" "$D/broken.py" 'pkg.m.x_size__mutmut_1'
  [ "$status" -eq 1 ]
  [[ $output == *"syntax error"* ]]
  run python3 "$A" check "$D/orig.py" "$D/orig.py" 'pkg.m.x_size__mutmut_1'
  [ "$status" -eq 1 ]
  [[ $output == *"unchanged"* ]]
  # An id from another tool has nothing to check.
  run python3 "$A" check "$D/orig.py" "$D/wrong.py" 'mu_1'
  [ "$status" -eq 3 ]
}

@test "mutapply: a mutant missing from mutmut's file can't apply" {
  run python3 "$A" apply "$D/mutants.py" "$D/orig.py" 'pkg.m.xǁMessageǁ__init____mutmut_9' "$D/out.py"
  [ "$status" -eq 1 ]
  [[ $output == *"__mutmut_9"* ]]
  [ ! -e "$D/out.py" ]
}
