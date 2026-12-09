#!/usr/bin/env bats
# Cross-file checks on the scala profile. The profile's config block, its
# sample and the plugins prewarm adds to a SUT have to agree, and a record
# that ran on a JDK other than sbt's own has to say how sbt found it.

setup() {
  REPO="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  PROFILE="$REPO/profiles/scala.md"
  CONF="$REPO/profiles/samples/scala/sut/stryker4s.conf"
  EXTRAS="$REPO/vm/sut-extras/sbt/project/framer-prewarm.sbt"
}

# tool_version <H3 name>: the version field under that Tools entry.
tool_version() {
  awk -v h="### $1" '$0 == h { in_tool = 1; next } /^##/ { in_tool = 0 }
    in_tool && /^- version: / { sub(/^- version: /, ""); print; exit }' "$PROFILE"
}

# hocon_block: the first hocon fence in the profile.
hocon_block() {
  awk '/^```hocon$/ { on = 1; next } on && /^```$/ { exit } on' "$PROFILE"
}

# jdk_records: each command record whose checked line names a JDK other than
# the devbox default, as "<command>" lines.
jdk_records() {
  awk '/^- `/ { cmd = $0; next }
    /^  - checked: / && /JDK (8|11|17|25)/ { print cmd }' "$PROFILE"
}

@test "the sample's stryker4s.conf asks for the JSON reporter" {
  grep -qE '^ *reporters: *\[.*"json".*\]' "$CONF"
}

@test "scala.md shows the sample's stryker4s.conf as it is" {
  diff <(hocon_block) "$CONF"
}

@test "the sbt plugins prewarm adds match scala.md's versions" {
  scov=$(tool_version scoverage | grep -oE 'sbt-scoverage [0-9.]+' | cut -d ' ' -f 2)
  stry=$(tool_version Stryker4s)
  [ -n "$scov" ] && [ -n "$stry" ]
  grep -qF "\"sbt-scoverage\" % \"$scov\"" "$EXTRAS"
  grep -qF "\"sbt-stryker4s\" % \"$stry\"" "$EXTRAS"
}

@test "an sbt record on another JDK passes --java-home" {
  run jdk_records
  [ "$status" -eq 0 ]
  [ -n "$output" ]
  while IFS= read -r cmd; do
    [[ $cmd != *'sbt '* || $cmd == *'--java-home "$JAVA_HOME"'* ]] || {
      echo "no --java-home: $cmd"
      return 1
    }
  done <<<"$output"
}

@test "each image a profile's docker run record names is in vm/images" {
  missing=0
  while IFS= read -r img; do
    grep -qxF "$img" "$REPO/vm/images" || {
      echo "not in vm/images: $img"
      missing=1
    }
  done < <(grep -ohE '^- `docker run [^`]*`' "$REPO"/profiles/*.md | tr ' `' '\n\n' |
    grep -E '^[a-z0-9][a-z0-9./_-]*:[A-Za-z0-9._-]+$' | sort -u)
  [ "$missing" -eq 0 ]
}

# stryker_section: framer-recon-mutation's Stryker4s section, one paragraph
# a line, so a command split across lines reads whole.
stryker_section() {
  awk '/^## Stryker4s$/ { on = 1; next } on && /^## / { exit } on' "$REPO/agents/framer-recon-mutation.md" |
    awk 'NF { printf "%s ", $0; next } { print "" } END { print "" }'
}

# testFramer-own.224: the mutation agent and the profile add Stryker4s from
# the same untracked file, and run sbt on the SUT's JDK.
@test "the mutation agent adds Stryker4s from the profile's plugin file" {
  grep -F '>> project/framer-plugins.sbt' "$PROFILE" | grep -qF 'sbt-stryker4s'
  run stryker_section
  [[ $output == *'`project/framer-plugins.sbt`'* ]]
  [[ $output != *"Add the plugin to the copy's \`project/plugins.sbt\`"* ]]
}

@test "each sbt call in the mutation agent's Stryker4s section passes --java-home" {
  run stryker_section
  [ -n "$output" ]
  n=0
  while IFS= read -r call; do
    n=$((n + 1))
    [[ $call == *'--java-home "$JAVA_HOME"'* ]] || {
      echo "no --java-home: $call"
      return 1
    }
  done < <(grep -oE "sbt [^'\`;]*--batch" <<<"$output")
  [ "$n" -ge 2 ]
}
