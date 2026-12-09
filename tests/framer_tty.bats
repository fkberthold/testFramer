#!/usr/bin/env bats
# framer must hand the VM a terminal when Frank runs it from one. Without it,
# Claude in the VM runs without a terminal and exits at the first pause. The
# first rehearsal hit this: the check ran inside $(...), where stdout is a pipe.

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  STUB="$BATS_TEST_TMPDIR/vm-ssh"
  LOG="$BATS_TEST_TMPDIR/tty.log"
  # Stand-in for ssh into the VM. It records whether the setup call asked for
  # a terminal, and succeeds for everything else (alive checks, trust).
  cat > "$STUB" <<STUB
#!/usr/bin/env bash
case \$1 in
  *setup_framer.sh*) echo "tty=\${FRAMER_VM_TTY:-0}" >> "$LOG" ;;
  *"tar -xf"*) cat > /dev/null ;;  # framer pipes the rig in here
esac
exit 0
STUB
  chmod +x "$STUB"
  export FRAMER_VM_SSH="$STUB"
}

@test "framer passes a terminal to the VM when run from one" {
  script -qec "'$ROOT/framer' '$HOME/work' github.com/o/r --go early" /dev/null
  grep -qx 'tty=1' "$LOG"
}

@test "framer passes no terminal when its output is piped" {
  "$ROOT/framer" "$HOME/work" github.com/o/r --go early </dev/null | cat
  grep -qx 'tty=0' "$LOG"
}
