#!/usr/bin/env bash
# Save, restore and derive checkpoints of a working repo (handoff
# 2026-12-06, section 9). A checkpoint is one working repo frozen at a stage
# boundary, so a fix can be replayed on real state without a full run.
#
# usage: checkpoint.sh save ENV NAME REPO --point P --t MIN [--note TEXT]
#        checkpoint.sh restore ENV NAME DEST
#        checkpoint.sh derive ENV FROM NAME --at-merge K [--note TEXT]
#        checkpoint.sh list [ENV]
#        checkpoint.sh drop ENV NAME
#
# Checkpoints live under CK_HOME (default ~/checkpoints) as ENV/NAME/:
#   repo.tar.zst  the working repo, .git, .framer, .venv and .beads included
#   meta.env      CK_ENV CK_NAME CK_POINT CK_T ORIG_ROOT MAIN_SHA RIG_COMMIT
#                 CREATED DERIVED_FROM NOTE
#   beads.jsonl   bd export, to read without restoring
#   manifest.txt  sizes of what went in
#
# P names the stage boundary the state sits at: after-setup, after-recon,
# after-picks, after-approve, merge-K-pending (main at merge K, its job not
# run), merge-K, pre-wrap, after-wrap. replay.sh matches expectations on it.
# MIN is the run clock, minutes since BUILD_START, that the state stands for,
# and 0 before the build starts. A live run saves with framer.sh checkpoint.
#
# Left out, since a restore rebuilds them or they're build output: .devbox,
# __pycache__, .framer/wt (worktrees, their branches are in .git), and
# nuitka's *.build, *.dist and *.onefile-build folders.
#
# restore unpacks into DEST, which must not exist, and makes it stand alone:
# - every text file and symlink naming the old root names DEST instead.
#   A cp -a copy keeps its venv's editable install pointing at the original
#   sut/, so the copy tested the original SUT (bd memories replay).
# - devbox's profile is rebuilt from devbox.lock.
# - run.env gets a new line for each of RUN_START, BUILD_START and PLAN_GO
#   it already has, all shifted alike so the run clock reads CK_T now,
#   since wrap sizes its steps from the time left. One it lacks stays
#   unset, so an after-recon state doesn't look like a build started.
# - each editable package must import from DEST, or the restore fails.
#
# derive restores FROM, rewinds it to merge K on main and saves NAME at
# merge-K-pending. Files outside .framer go back to merge K. .framer stays
# as FROM had it, but the per-merge mutation state (merges.tsv, state.tsv,
# deselects.tsv) keeps only jobs for merges before K, and the copy's setup
# (tool.env, work, deps) stays. It's an
# approximation of the live state at merge K: .framer files other than the
# mutation state are FROM's. NOTE says so.
set -uo pipefail

CK_HOME=${CK_HOME:-$HOME/checkpoints}

die() { echo "checkpoint: $*" >&2; exit 1; }
usage() { sed -n '6,10p' "$0" >&2; exit 2; }
name_ok() { [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "bad name '$1'"; }

zst() { if command -v zstd >/dev/null; then zstd -q -T0 -10 "$@"; else die "zstd isn't on PATH"; fi; }

save() {
  local env=$1 name=$2 repo point='' t='' note='' derived='' d tmp
  repo=$(cd "$3" && pwd) || die "no repo $3"
  shift 3
  while (($#)); do
    case $1 in
      --point) point=$2; shift 2 ;;
      --t) t=$2; shift 2 ;;
      --note) note=$2; shift 2 ;;
      --derived-from) derived=$2; shift 2 ;;
      *) usage ;;
    esac
  done
  name_ok "$env"; name_ok "$name"
  [[ -n $point && $t =~ ^[0-9]+$ ]] || die "save needs --point and --t minutes"
  [[ -d $repo/.git && -d $repo/.framer ]] || die "$repo isn't a working repo"
  d=$CK_HOME/$env/$name
  [[ ! -e $d ]] || die "$d exists. Pick another name"
  tmp=$CK_HOME/$env/.$name.tmp
  mkdir -p "$tmp" || die "can't make $tmp"
  echo "checkpoint: packing $repo"
  tar -C "$repo" -cf - \
    --exclude=./.devbox --exclude='__pycache__' --exclude=./.framer/wt \
    --exclude='./sut/*.build' --exclude='./sut/*.dist' --exclude='./sut/*.onefile-build' \
    --exclude='*.gate.lock' . | zst -o "$tmp/repo.tar.zst"
  # GNU tar exits 1 when a file changed while it read it, as in a live run.
  # What it packed is still whole. 2 and up is a failure.
  local codes=("${PIPESTATUS[@]}")
  ((codes[0] <= 1 && codes[1] == 0)) || die "packing failed, tar ${codes[0]}, zstd ${codes[1]}"
  (cd "$repo" && bd export 2>/dev/null) > "$tmp/beads.jsonl" || true
  du -sk "$repo"/.framer "$repo"/.venv "$repo"/.git "$repo"/.beads "$repo"/sut 2>/dev/null | sed "s|$repo/||" > "$tmp/manifest.txt"
  {
    printf 'CK_ENV=%q\nCK_NAME=%q\nCK_POINT=%q\nCK_T=%q\n' "$env" "$name" "$point" "$t"
    printf 'ORIG_ROOT=%q\n' "$repo"
    printf 'MAIN_SHA=%q\n' "$(git -C "$repo" rev-parse -q --verify main)"
    printf 'RIG_COMMIT=%q\n' "$(sed -n 's/^RIG_COMMIT=//p' "$repo/.framer/rig.env" 2>/dev/null | tail -n 1)"
    printf 'CREATED=%q\nDERIVED_FROM=%q\nNOTE=%q\n' "$(date +%s)" "$derived" "$note"
  } > "$tmp/meta.env"
  mv "$tmp" "$d" || die "can't move $tmp to $d"
  echo "checkpoint: saved $env/$name at $point, T+$t, $(du -sh "$d/repo.tar.zst" | cut -f1)"
}

# Rewrite OLD to NEW in every text file and symlink under DIR. A boundary
# after OLD keeps test-wce-1 from matching inside test-wce-11.
rebase() {
  local dir=$1 old=$2 new=$3 l t n=0
  local re
  re=$(printf '%s' "$old" | sed 's/[][\.*^$#]/\\&/g')
  while IFS= read -r -d '' f; do
    sed -i "s#${re}\([^A-Za-z0-9._-]\|\$\)#${new}\1#g" "$f" && n=$((n + 1))
  done < <(grep -rlIZF --exclude-dir=objects -- "$old" "$dir" 2>/dev/null)
  while IFS= read -r -d '' l; do
    t=$(readlink "$l")
    case $t in "$old"|"$old"/*) ln -sfn "$new${t#"$old"}" "$l"; n=$((n + 1)) ;; esac
  done < <(find "$dir" -type l -print0)
  echo "checkpoint: rebased $n files and links from $old"
}

# Each editable install in DEST's venvs must import from DEST.
check_editables() {
  local dest=$1 py bad=0
  for py in "$dest"/.venv/bin/python "$dest"/.framer/logs/mutation/work/.venv/bin/python; do
    [[ -x $py ]] || continue
    "$py" - "$dest" <<'PY' || bad=1
import glob, importlib, os, re, sys, sysconfig
dest = os.path.realpath(sys.argv[1])
site = sysconfig.get_paths()["purelib"]
mods = []
for f in glob.glob(os.path.join(site, "__editable__*finder.py")):
    m = re.search(r"MAPPING[^=]*=\s*(\{.*?\})", open(f).read(), re.S)
    if m:
        mods += list(eval(m.group(1)).keys())
for f in glob.glob(os.path.join(site, "*.pth")):
    for line in open(f):
        line = line.strip()
        if line.startswith("/") and not os.path.realpath(line).startswith(dest):
            print(f"checkpoint: {f} names {line}, outside {dest}")
            sys.exit(1)
for name in mods:
    mod = importlib.import_module(name)
    path = os.path.realpath(mod.__file__)
    if not path.startswith(dest + os.sep):
        print(f"checkpoint: {name} imports from {path}, outside {dest}")
        sys.exit(1)
    print(f"checkpoint: {name} imports from {os.path.relpath(path, dest)}")
PY
  done
  return $bad
}

# Append clock lines to RUN_ENV so its run clock reads T now. The keys it
# has all move by one shift. With BUILD_START, the shift puts it T minutes
# ago. Without one, the state is from before the build, so RUN_START moves
# by the time since CREATED.
shift_clock() {
  local f=$1 t=$2 created=$3 what=$4 now k v bs shift out=''
  [[ -f $f ]] || return 0
  now=$(date +%s)
  bs=$(sed -n 's/^BUILD_START=\([0-9]*\)$/\1/p' "$f" | tail -n 1)
  if [[ -n $bs ]]; then shift=$(( now - t * 60 - bs )); else shift=$(( now - created )); fi
  for k in RUN_START BUILD_START PLAN_GO; do
    v=$(sed -n "s/^$k=\([0-9]*\)\$/\1/p" "$f" | tail -n 1)
    [[ -z $v ]] || out+="$k=$(( v + shift ))"$'\n'
  done
  [[ -n $out ]] || return 0
  printf '# replay: the run clock moved %ss so T is %s now (%s)\n%s' "$shift" "$t" "$what" "$out" >> "$f"
}

restore() {
  local env=$1 name=$2 dest=$3 d
  d=$CK_HOME/$env/$name
  [[ -f $d/meta.env ]] || die "no checkpoint $env/$name"
  [[ ! -e $dest ]] || die "$dest exists"
  # shellcheck source=/dev/null
  . "$d/meta.env"
  mkdir -p "$dest" && dest=$(cd "$dest" && pwd)
  zstd -q -d -c "$d/repo.tar.zst" | tar -C "$dest" -xf - || die "unpack failed"
  rebase "$dest" "$ORIG_ROOT" "$dest"
  git -C "$dest" worktree prune
  if [[ -f $dest/devbox.json ]] && command -v devbox >/dev/null; then
    devbox shellenv -c "$dest" > /dev/null 2> "$dest/.framer/logs/replay-devbox.log" ||
      die "devbox couldn't rebuild the profile, see $dest/.framer/logs/replay-devbox.log"
  fi
  # shellcheck disable=SC2153 # CREATED comes from meta.env
  shift_clock "$dest/.framer/run.env" "$CK_T" "$CREATED" "$env/$name"
  check_editables "$dest" || die "an editable install points outside $dest"
  printf 'REPLAY_FROM=%q\nREPLAY_POINT=%q\nREPLAY_START=%s\n' "$env/$name" "$CK_POINT" "$(date +%s)" > "$dest/.framer/replay.env"
  echo "checkpoint: restored $env/$name ($CK_POINT, T+$CK_T) into $dest"
}

derive() {
  local env=$1 from=$2 name=$3 k='' note='' tmp sha I n
  shift 3
  while (($#)); do
    case $1 in
      --at-merge) k=$2; shift 2 ;;
      --note) note=$2; shift 2 ;;
      *) usage ;;
    esac
  done
  [[ $k =~ ^[0-9]+$ ]] || die "derive needs --at-merge K"
  tmp=$CK_HOME/$env/.derive-$name-$$
  restore "$env" "$from" "$tmp" >/dev/null || exit 1
  sha=$(git -C "$tmp" log main --first-parent --merges --reverse --format=%H | sed -n "${k}p")
  [[ -n $sha ]] || die "main has no merge $k"
  # .framer stays as FROM had it. Run 11 committed files such as cover-run
  # only at wrap, though they existed from recon, so a hard reset to merge K
  # deleted them and every replayed job reached every mutant.
  tar -C "$tmp" -cf "$tmp.framer.tar" .framer || die "can't save .framer"
  { git -C "$tmp" checkout -q main && git -C "$tmp" reset -q --hard "$sha"; } || die "can't rewind to $sha"
  { tar -C "$tmp" -xf "$tmp.framer.tar" && rm -f "$tmp.framer.tar"; } || die "can't put .framer back"
  I=$tmp/.framer/logs/mutation/inc
  if [[ -f $I/merges.tsv ]]; then
    cp "$I/merges.tsv" "$CK_HOME/$env/.derive-merges-$$"
    # A job's key is its merges.tsv row number, and state.tsv's column 7.
    # Keep the rows and state of jobs before K.
    head -n $((k - 1)) "$I/merges.tsv" > "$I/merges.tmp" && mv "$I/merges.tmp" "$I/merges.tsv"
    awk -F'\t' -v k="$k" '$7 + 0 < k' "$I/state.tsv" > "$I/state.tmp" && mv "$I/state.tmp" "$I/state.tsv"
    [[ ! -f $I/deselects.tsv ]] ||
      { awk -F'\t' -v k="$k" '$1 + 0 < k' "$I/deselects.tsv" > "$I/deselects.tmp" && mv "$I/deselects.tmp" "$I/deselects.tsv"; }
    rm -f "$I/wrap.done" "$I/wrap.stop" "$I/preflight.ok" "$I/broken" "$I/partial.tsv"
  fi
  # Wrap's outputs, so a check can't pass on FROM's copy of them.
  rm -f "$tmp/.framer/gain.md" "$tmp/.framer/value-audit.tsv"
  [[ ! -d $tmp/.framer/logs/trace ]] || find "$tmp/.framer/logs/trace" -depth -delete
  # The run clock at merge K: its merges.tsv epoch less the run's own
  # BUILD_START, the last one before restore's replay lines.
  n=$(sed -n 's/^CK_T=//p' "$CK_HOME/$env/$from/meta.env")
  local me bs
  me=$(awk -F'\t' -v k="$k" '$1 == k { print $4; exit }' "$CK_HOME/$env/.derive-merges-$$" 2>/dev/null)
  bs=$(sed '/^# replay:/,$d' "$tmp/.framer/run.env" | sed -n 's/^BUILD_START=//p' | tail -n 1)
  [[ $me =~ ^[0-9]+$ && $bs =~ ^[0-9]+$ ]] && n=$(( (me - bs) / 60 ))
  rm -f "$CK_HOME/$env/.derive-merges-$$"
  save "$env" "$name" "$tmp" --point "merge-$k-pending" --t "$n" --derived-from "$from" \
    --note "${note:+$note. }Derived from $from: main rewound to merge $k ($(git -C "$tmp" log -1 --format=%h "$sha")), per-merge mutation state cut to jobs before $k. Other .framer files are $from's." || exit 1
  find "$tmp" -depth -delete 2>/dev/null || echo "checkpoint: couldn't remove all of $tmp" >&2
}

# Remove a checkpoint by its named files, never a recursive delete.
drop() {
  local d=$CK_HOME/$1/$2
  name_ok "$1"; name_ok "$2"
  [[ -f $d/meta.env ]] || die "no checkpoint $1/$2"
  { rm -f "$d/repo.tar.zst" "$d/meta.env" "$d/beads.jsonl" "$d/manifest.txt" && rmdir "$d"; } || die "couldn't remove all of $d"
  echo "checkpoint: dropped $1/$2"
}

list() {
  local m
  local envs=${1:-*}
  # shellcheck disable=SC2231 # ENV may be a glob
  for m in "$CK_HOME"/$envs/*/meta.env; do
    [[ -f $m ]] || continue
    (
      # shellcheck source=/dev/null
      . "$m"
      # shellcheck disable=SC2153 # NOTE comes from meta.env
      printf '%-8s %-24s %-18s T+%-4s rig %-8s %6s  %s\n' "$CK_ENV" "$CK_NAME" "$CK_POINT" "$CK_T" "${RIG_COMMIT:0:7}" \
        "$(du -sh "$(dirname "$m")/repo.tar.zst" | cut -f1)" "$NOTE"
    )
  done
}

cmd=${1:-}; shift || true
case $cmd in
  save) (($# >= 3)) || usage; save "$@" ;;
  restore) (($# == 3)) || usage; restore "$@" ;;
  derive) (($# >= 3)) || usage; derive "$@" ;;
  list) list "$@" ;;
  drop) (($# == 2)) || usage; drop "$@" ;;
  *) usage ;;
esac
