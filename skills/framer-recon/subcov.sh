#!/usr/bin/env bash
# Make coverage follow the SUT when its tests start it as its own process.
# usage: subcov.sh detect <tree>
#        subcov.sh config <tree> -- <python command> [args...]
#
# detect prints a `SUBPROCESS: <path>:<line>: <text>` line for each test line
# that starts a process, then a count. It exits 1 with `SUBPROCESS: none`
# when no test does. It looks for subprocess, os.system and sys.executable
# calls, the SUT's console scripts by name, and the Go, Node, JVM and .NET
# process calls. A hit that starts some other program costs nothing, since
# only a child that imports coverage records anything.
#
# config asks the run's python, such as `uv run --with pytest-cov python`
# run from sut/, for its coverage and pytest-cov versions, then writes
# rig-side config under <tree>/.framer/logs/coverage/. It never writes a
# tracked file under sut/. The SUT's own coverage settings carry over.
#   coverage 7.10 or later: `patch = subprocess` in a rig config file.
#   pytest-cov before 7: nothing, since it follows subprocesses itself.
#   otherwise: `parallel = true` in the rig file, a .pth startup hook in the
#   python's site-packages, and COVERAGE_PROCESS_START in .framer/test.env.
# Rehearsal 1's CLI read 0% without it (testFramer-own.104).
set -euo pipefail

usage() {
  echo "usage: subcov.sh detect <tree> | subcov.sh config <tree> -- <python command> [args...]" >&2
  exit 2
}
[[ $# -ge 2 ]] || usage
mode=$1 tree=$2
shift 2
sut=$tree/sut

# The console scripts a manifest names, one a line.
scripts() {
  if [[ -f $sut/pyproject.toml ]]; then
    awk '/^\[/ { on = ($0 ~ /^\[project\.scripts\]/ || $0 ~ /^\[tool\.poetry\.scripts\]/) ; next }
      on && /=/ { n = $0; sub(/[[:space:]]*=.*/, "", n); gsub(/["'\''[:space:]]/, "", n); if (n != "") print n }' "$sut/pyproject.toml"
  fi
  if [[ -f $sut/setup.cfg ]]; then
    awk '/^\[/ { on = 0 } /^console_scripts/ { on = 1; next }
      on && /=/ { n = $0; sub(/=.*/, "", n); gsub(/[[:space:]]/, "", n); if (n != "") print n }' "$sut/setup.cfg"
  fi
  if [[ -f $sut/package.json ]] && command -v jq >/dev/null; then
    jq -r '.bin | if type == "object" then keys[] elif type == "string" then empty else empty end' "$sut/package.json" 2>/dev/null || true
  fi
}

detect() {
  local files pat names hits
  files=$(git -C "$tree" ls-files sut | grep -E '(^|/)(tests?|specs?|__tests__|e2e|integration|it)/|(^|/)(test_[^/]*\.py|[^/]*_test\.(py|go)|conftest\.py|[^/]*\.(test|spec)\.[cm]?[jt]sx?|[^/]*Tests?\.(java|kt|scala|cs)|[^/]*Spec\.(scala|kt))$' || true)
  [[ -n $files ]] || { echo "SUBPROCESS: none"; return 1; }
  pat='subprocess\.(run|call|check_call|check_output|Popen|getoutput|getstatusoutput)|os\.(system|popen|exec[lv]p?e?|spawn[lv]p?e?)\(|asyncio\.create_subprocess_|pexpect\.(spawn|run)|sys\.executable|exec\.Command(Context)?\(|child_process|\bexeca\b|\b(spawn|exec|execFile)Sync\(|ProcessBuilder|Runtime\.getRuntime\(\)\.exec|scala\.sys\.process|Process\.Start|ProcessStartInfo'
  names=$(scripts | sort -u | sed 's/[][\.*^$+?(){}|]/\\&/g' | paste -sd'|')
  [[ -z $names ]] || pat="$pat|[\"'](${names})[\"' ]"
  hits=$(cd "$tree" && printf '%s\n' "$files" | tr '\n' '\0' | xargs -0 grep -H -n -I -E "$pat" -- 2>/dev/null || true)
  if [[ -z $hits ]]; then echo "SUBPROCESS: none"; return 1; fi
  printf '%s\n' "$hits" | head -20 | awk '{ f = $0; sub(/:.*/, "", f); r = substr($0, length(f) + 2); l = r; sub(/:.*/, "", l); t = substr(r, length(l) + 2); gsub(/^[[:space:]]+|[[:space:]]+$/, "", t); print "SUBPROCESS: " f ":" l ": " substr(t, 1, 80) }'
  echo "SUBPROCESS: $(printf '%s\n' "$hits" | wc -l) lines in $(printf '%s\n' "$hits" | cut -d: -f1 | sort -u | wc -l) files"
}

# put_line <file> <section header regex> <header to add> <line>: the line goes
# right under the first matching header, or at the end under a new header.
put_line() {
  local f=$1 rx=$2 head=$3 line=$4
  if grep -qE "$rx" "$f"; then
    RX=$rx LINE=$line awk '{ print } !done && $0 ~ ENVIRON["RX"] { print ENVIRON["LINE"]; done = 1 }' "$f" > "$f.tmp"
    mv "$f.tmp" "$f"
  else
    [[ ! -s $f ]] || printf '\n' >> "$f"
    printf '%s\n%s\n' "$head" "$line" >> "$f"
  fi
}

config() {
  [[ ${1:-} == -- && $# -ge 2 ]] || usage
  shift
  local out cov site pycov base='' cfg kind=ini line
  out=$("$@" -c 'import sys, sysconfig
import coverage
print(coverage.__version__)
print(sysconfig.get_paths()["purelib"])
try:
    import pytest_cov
    print(pytest_cov.__version__)
except Exception:
    print("none")' 2>&1) || { echo "METHOD: none, the run's python can't import coverage: ${out##*$'\n'}"; return 1; }
  cov=$(sed -n 1p <<<"$out") site=$(sed -n 2p <<<"$out") pycov=$(sed -n 3p <<<"$out")
  echo "COVERAGE: $cov, pytest-cov $pycov"

  local ma mi pa
  IFS=. read -r ma mi _ <<<"$cov"
  IFS=. read -r pa _ <<<"${pycov/none/99.0}"
  if ! (( ma > 7 || (ma == 7 && mi >= 10) )) && (( pa < 7 )); then
    echo "METHOD: pytest-cov, which follows subprocesses itself before 7.0"
    return 0
  fi

  # The SUT's own settings, in the order coverage.py looks for them.
  if [[ -f $sut/.coveragerc ]]; then base=$sut/.coveragerc
  elif [[ -f $sut/setup.cfg ]] && grep -q '^\[coverage:' "$sut/setup.cfg"; then base=$sut/setup.cfg
  elif [[ -f $sut/tox.ini ]] && grep -q '^\[coverage:' "$sut/tox.ini"; then base=$sut/tox.ini
  elif [[ -f $sut/pyproject.toml ]] && grep -q '^\[tool\.coverage' "$sut/pyproject.toml"; then base=$sut/pyproject.toml kind=toml
  fi
  mkdir -p "$tree/.framer/logs/coverage"
  if [[ $kind == toml ]]; then cfg=$tree/.framer/logs/coverage/subprocess.toml; else cfg=$tree/.framer/logs/coverage/subprocess.cfg; fi
  if [[ -n $base ]]; then cp "$base" "$cfg"; else : > "$cfg"; fi

  if (( ma > 7 || (ma == 7 && mi >= 10) )); then
    if [[ $kind == toml ]]; then
      put_line "$cfg" '^\[tool\.coverage\.run\]' '[tool.coverage.run]' 'patch = ["subprocess"]'
    else
      put_line "$cfg" '^\[(coverage:)?run\]' '[run]' 'patch = subprocess'
    fi
    echo "METHOD: patch"
    echo "CONFIG: $cfg"
    echo "USE: pytest --cov-config=$cfg, or coverage run --rcfile=$cfg"
    return 0
  fi

  if [[ $kind == toml ]]; then
    put_line "$cfg" '^\[tool\.coverage\.run\]' '[tool.coverage.run]' 'parallel = true'
  else
    put_line "$cfg" '^\[(coverage:)?run\]' '[run]' 'parallel = true'
  fi
  echo 'import coverage; coverage.process_startup()' > "$site/framer-subcov.pth"
  line="export COVERAGE_PROCESS_START=$cfg"
  touch "$tree/.framer/test.env"
  grep -qxF "$line" "$tree/.framer/test.env" || echo "$line" >> "$tree/.framer/test.env"
  echo "METHOD: startup-hook"
  echo "CONFIG: $cfg"
  echo "PTH: $site/framer-subcov.pth"
  echo "ENV: $line (in .framer/test.env)"
  echo "USE: pytest --cov-config=$cfg, or coverage run --rcfile=$cfg, then coverage combine --rcfile=$cfg"
}

case $mode in
  detect) detect ;;
  config) config "$@" ;;
  *) usage ;;
esac
