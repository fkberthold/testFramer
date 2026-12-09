#!/usr/bin/env bash
# Name a Python SUT's doctests as its suite when it has no test files
# (testFramer-qkr). The tests lane calls it after step 1 lists test files.
# usage: doctests.sh <root> [<test files list>]
#
# bond_pricing ships no test files, only 72 `>>>` lines in its docstrings,
# and nothing in the project runs them. In run demo-bp-pc the lane wrote
# `Command: none`, so every before number read 0 and mutation had no
# baseline. The user decided the doctests are the before suite.
#
# It applies when the list (default <root>/.framer/logs/test-files.txt) is
# empty, sut/ holds a Python manifest, and a package's modules hold `>>>`
# lines. Packages are the folders under sut/ (or sut/src/) with an
# __init__.py, less tests, docs, examples, benchmarks and scripts. It prints:
#   DOCTESTS: <n> examples in <m> modules of <pkgs>, no test files, <who runs them>
#   Command: <runner> pytest -q --doctest-modules <pkgs> (doctests.sh, the package's doctests)
# and exits 0. Otherwise it prints `DOCTESTS: none, <why>` and exits 1.
#
# The runner is `uv run --no-sync --with pytest`, from sut/, on the venv the
# stand-up filled. Plain `uv run --with pytest` resolved bond_pricing's
# `requires-python >= 3.0` to pandas 0.13.1 and failed to build. A poetry
# SUT gets `poetry run`. <who runs them> names the CI or config files that
# mention doctest, else says nothing in the project runs them.
set -euo pipefail

[[ $# -ge 1 && $# -le 2 ]] || { echo "usage: doctests.sh <root> [<test files list>]" >&2; exit 2; }
root=$1 sut=$1/sut
list=${2:-$root/.framer/logs/test-files.txt}
[[ -d $sut ]] || { echo "doctests.sh: no sut/ under $root" >&2; exit 2; }
[[ -f $list ]] || { echo "doctests.sh: no test file list at $list. Run step 1 first." >&2; exit 2; }

n=$(grep -c . "$list" || true)
if [[ $n -gt 0 ]]; then
  echo "DOCTESTS: none, the SUT has $n test files, so its own command stands"
  exit 1
fi
if [[ ! -f $sut/pyproject.toml && ! -f $sut/setup.py && ! -f $sut/setup.cfg ]]; then
  echo "DOCTESTS: none, not a Python SUT (no pyproject.toml, setup.py or setup.cfg)"
  exit 1
fi

skip_dir='^(tests?|testing|docs?|examples?|benchmarks?|bench|scripts?|build|dist|site-packages|\..*|_+pycache_+)$'
pkgs=()
for b in src .; do
  [[ -d $sut/$b ]] || continue
  while IFS= read -r d; do
    nm=$(basename "$d")
    [[ $nm =~ $skip_dir || ! -f $d/__init__.py ]] && continue
    pkgs+=("${d#"$sut"/}")
  done < <(find "$sut/$b" -mindepth 1 -maxdepth 1 -type d | sort)
  [[ ${#pkgs[@]} -eq 0 ]] || break
done
pkgs=("${pkgs[@]#./}")

with=() ex=0 mods=0
for p in "${pkgs[@]}"; do
  k=0
  while IFS= read -r f; do
    inner=$(dirname "${f#"$sut/$p"/}") hit=''
    IFS=/ read -ra parts <<< "$inner"
    for c in "${parts[@]}"; do [[ $c != . && $c =~ $skip_dir ]] && hit=1; done
    [[ -z $hit ]] || continue
    c=$(grep -cE '^[[:space:]]*>>>' "$f" || true)
    [[ $c -gt 0 ]] || continue
    ex=$((ex + c)) mods=$((mods + 1)) k=1
  done < <(find "$sut/$p" -name '*.py' -type f | sort)
  [[ $k -eq 0 ]] || with+=("$p")
done
if [[ ${#with[@]} -eq 0 ]]; then
  echo "DOCTESTS: none, no >>> examples in the package modules"
  exit 1
fi

# Who runs them: a CI or config file that mentions doctest.
runs=$(cd "$sut" && { find .github/workflows -type f 2>/dev/null; ls .gitlab-ci.yml .circleci/config.yml tox.ini noxfile.py Makefile pytest.ini setup.cfg pyproject.toml 2>/dev/null || true; } |
  while IFS= read -r f; do if grep -qi doctest "$f" 2>/dev/null; then echo "${f#./}"; fi; done | paste -sd, - | sed 's/,/, /g')
if [[ -n $runs ]]; then who="run by $runs"; else who="and nothing in the project runs them"; fi

if [[ -f $sut/poetry.lock ]] || grep -q '^\[tool\.poetry\]' "$sut/pyproject.toml" 2>/dev/null; then
  runner="poetry run pytest"
else
  runner="uv run --no-sync --with pytest pytest"
fi
echo "DOCTESTS: $ex examples in $mods modules of ${with[*]}, no test files, $who"
echo "Command: $runner -q --doctest-modules ${with[*]} (doctests.sh, the package's doctests)"
