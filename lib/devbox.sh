#!/usr/bin/env bash
# Devbox setup for setup_framer.sh. Sourced, not run.

# Devbox lives at the working repo root, beside sut/ and never inside it.
# Inside, the SUT's own checks scan .devbox/. Petclinic's NoHttp check failed
# its build on JDK man pages found there. Recon adds the SUT's packages to
# this same file later.
init_devbox() {
  local target=$1
  cp "$FRAMER_HOME/templates/devbox/devbox.json" "$FRAMER_HOME/templates/devbox/devbox.lock" "$target/"
  printf '.devbox/\n' >> "$target/.gitignore"
  framer_git -C "$target" add devbox.json devbox.lock .gitignore
  framer_git -C "$target" commit -qm "Add devbox environment for the rig"
}
