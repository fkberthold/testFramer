#!/usr/bin/env bash
# Classify the SUT's own tests as none, thin or mature, and set the strategy.
# A none, thin or unknown suite gets a DEFAULT line, risk, whose reason is
# the class and its numbers. A mature suite gets a DECIDE line, rec gaps,
# so Frank weighs risk against gaps (testFramer-own.147).
# usage: maturity.sh [--expect <n>] [--errors <n>] <tests ran> <coverage.tsv | -> <recon/stakes.md>
#
# The TSV holds "path covered statements missing" per file, as cov2tsv.sh
# writes it. Risk modules come from the RISK: line above the --- in the
# stakes lane file, comma separated, a trailing / meaning a directory.
# mature needs line coverage at MATURE_LINE percent and the risk modules
# at MATURE_RISK, both from the environment (defaults 80 and 70).
#
# A degraded run classes nothing. --expect is the count the tests lane's
# last round ran, and a run under nine tenths of it is degraded. --errors
# counts tests that errored for a cause the rig owns, such as a service
# another run held. Either makes the class unknown, keeps the numbers on the
# line and defaults to risk, which needs no mature suite (testFramer-own.95).
set -euo pipefail

usage() {
  echo "usage: maturity.sh [--expect <n>] [--errors <n>] <tests ran> <coverage.tsv | -> <recon/stakes.md>" >&2
  exit 2
}
expect=0 errors=0
while [[ ${1:-} == --* ]]; do
  [[ $# -ge 2 && $2 =~ ^[0-9]+$ ]] || usage
  case $1 in
    --expect) expect=$2 ;;
    --errors) errors=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[[ $# -eq 3 && $1 =~ ^[0-9]+$ ]] || usage
ran=$1 tsv=$2 stakes=$3
L=${MATURE_LINE:-80} R=${MATURE_RISK:-70}
rule="mature at $L/$R"

risk=$(awk '/^---/ { exit } /^RISK:/ { sub(/^RISK:[[:space:]]*/, ""); print; exit }' "$stakes" 2>/dev/null |
  tr ',' '\n' | sed -E 's/^[[:space:]]+|[[:space:]]+$//g' | sed '/^$/d')

# $1 is the MATURITY text. The reason drops the raw (covered/statements)
# counts, which stay on the MATURITY line, so the reason holds no parens.
default() { echo "DEFAULT: strategy: risk ($(sed -E 's# \([0-9]+/[0-9]+\)##g' <<< "$1")) recon/coverage.md"; }

degraded=""
if ((expect > 0 && 10 * ran < 9 * expect)); then degraded="$ran of $expect tests ran"; fi
if ((errors > 0)); then degraded="${degraded:-$ran tests ran}, $errors rig errors"; fi

# Prints the class line. $1 is the class the numbers give, $2 the rest.
classify() {
  local text
  if [[ -n $degraded ]]; then
    text="unknown, degraded run: $degraded, ${2#*tests ran, }"
  else
    text="$1, $2"
  fi
  echo "MATURITY: $text"
  if [[ $text == mature,* ]]; then
    echo "DECIDE: strategy: risk, gaps (rec gaps) recon/coverage.md"
  else
    default "$text"
  fi
}

none=''
if ((ran == 0)) && [[ -z $degraded ]]; then
  # A SUT with no tests still has a baseline when importcov.sh wrote one,
  # the lines its modules run on import (testFramer-qkr). The class stays
  # none, and the line keeps the figures.
  if [[ $tsv == - || ! -s $tsv ]]; then
    classify none "0 tests ran, $rule"
    exit 0
  fi
  none=1
fi
if [[ $tsv == - || ! -s $tsv ]]; then
  classify thin "$ran tests ran, coverage unknown, $rule"
  exit 0
fi

out=$(RISK="$risk" L="$L" R="$R" RAN="$ran" RULE="$rule" awk -F'\t' '
  function pct(a, b) { return sprintf("%.1f%%", b ? 100 * a / b : 0) }
  BEGIN { n = split(ENVIRON["RISK"], rp, "\n") }
  /^#/ || NF < 3 { next }
  {
    c += $2; s += $3
    for (i = 1; i <= n; i++) {
      p = rp[i]
      if ($1 == p || (p ~ /\/$/ && index($1, p) == 1)) { rc += $2; rs += $3; hit[i] = 1; break }
    }
  }
  END {
    if (s == 0) { print "thin\t" ENVIRON["RAN"] " tests ran, coverage unknown, " ENVIRON["RULE"]; exit }
    line = pct(c, s) " line (" c "/" s ")"
    ok = (100 * c >= ENVIRON["L"] * s)
    if (n == 0) risk = "risk modules not named"
    else {
      risk = "risk modules " pct(rc, rs) " (" rc "/" rs ")"
      if (rs == 0 || 100 * rc < ENVIRON["R"] * rs) ok = 0
      un = ""
      for (i = 1; i <= n; i++) if (!(i in hit)) un = un (un == "" ? "" : " ") rp[i]
      if (un != "") { risk = risk ", unmeasured: " un; ok = 0 }
    }
    print (ok ? "mature" : "thin") "\t" ENVIRON["RAN"] " tests ran, " line ", " risk ", " ENVIRON["RULE"]
  }' "$tsv")
if [[ -n $none ]]; then
  if [[ $out == *"coverage unknown"* ]]; then
    classify none "0 tests ran, $rule"
  else
    classify none "$(sed -E 's#^(0 tests ran, [0-9.]+% line \([0-9]+/[0-9]+\))#\1 with no test run#' <<< "${out#*$'\t'}")"
  fi
  exit 0
fi
classify "${out%%$'\t'*}" "${out#*$'\t'}"
