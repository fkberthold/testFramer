#!/usr/bin/env bash
# Shellcheck every bash or sh script git knows about, found by its first
# line, so scripts without a .sh suffix are covered. Vendored wrappers in
# profiles/samples/ (mvnw, gradlew, mill) aren't ours, so they're skipped.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
files=()
while IFS= read -r f; do
  [[ -f $f ]] || continue
  case $f in profiles/samples/*/sut/*) continue ;; esac
  head -n1 "$f" | grep -qE '^#!.*[/ ](bash|sh)$' && files+=("$f")
done < <(git ls-files --cached --others --exclude-standard)
shellcheck "${files[@]}"
echo "shellcheck: ${#files[@]} files clean"
