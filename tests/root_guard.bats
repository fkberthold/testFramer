#!/usr/bin/env bats
# A script that takes the working repo's root must refuse a relative one. A
# mutinc.sh job read its own file while an agent rewrote it, parsed its
# arguments again, and took ROOT=5. It wrote a .framer tree under ./5 in the
# rig repo, its cwd (testFramer-own.177).

setup() {
  SK="$(cd "$BATS_TEST_DIRNAME/.." && pwd)/skills"
  cd "$BATS_TEST_TMPDIR" || return 1
  mkdir 5
}

refuses() {
  [ "$status" -eq 2 ]
  [[ $output == *"must be an absolute path"* ]]
  [ ! -e 5/.framer ]
}

@test "root guard: mutinc.sh refuses a relative ROOT" {
  run bash "$SK/framer-recon/mutinc.sh" merge 5
  refuses
}

@test "root guard: mutinc.sh's job refuses a relative ROOT" {
  run bash "$SK/framer-recon/mutinc.sh" _job 5 merge 5
  refuses
}

@test "root guard: suite-lock.sh refuses a relative root" {
  run bash "$SK/framer-recon/suite-lock.sh" 5 tests -- true
  refuses
}

@test "root guard: trace.sh refuses a relative ROOT" {
  run bash "$SK/framer-run/trace.sh" reruns 5 1
  refuses
}

@test "root guard: precheck.sh refuses a relative ROOT" {
  run bash "$SK/framer-gate/precheck.sh" next 5
  refuses
}

@test "root guard: explore.py refuses a relative root" {
  run python3 "$SK/framer-run/explore.py" 5
  refuses
}

@test "root guard: docs-render.py refuses a relative root" {
  run python3 "$SK/framer-run/docs-render.py" 5 merged
  refuses
}
