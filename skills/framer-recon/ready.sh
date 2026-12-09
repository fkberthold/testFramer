#!/usr/bin/env bash
# Say whether the stand-up lane has settled, so a suite can run.
# usage: ready.sh <recon/standup.md>
#
# Exits 0 and prints the ENV and READY lines once the lane has ended, or
# once ENV and READY both hold a final value: a time, none or failed.
# pending, or ENV still pending, means wait. On one run the lane's first
# write held `ENV: pending` and `READY: none`, and the tests lane took that
# as settled and ran nothing (testFramer-own.95). Exits 1 while unsettled.
set -euo pipefail

f=${1:?usage: ready.sh <recon/standup.md>}
[[ -f $f ]] || exit 1
head=$(sed '/^---/q' "$f")
env=$(grep -m1 '^ENV:' <<< "$head" || true)
ready=$(grep -m1 '^READY:' <<< "$head" || true)
if grep -qE '^STATUS: (done|failed)' <<< "$head"; then
  printf '%s\n' "$env" "$ready" | sed '/^$/d'
  exit 0
fi
case $env in "ENV: failed"*)
  echo "$env"
  [[ -n $ready ]] && echo "$ready"
  exit 0
  ;;
esac
case $ready in "READY: failed"*)
  [[ -n $env ]] && echo "$env"
  echo "$ready"
  exit 0
  ;;
esac
[[ $env == "ENV: ready"* ]] || exit 1
[[ $ready =~ ^READY:\ ([0-9]{1,2}:[0-9]{2}|none) ]] || exit 1
printf '%s\n' "$env" "$ready"
