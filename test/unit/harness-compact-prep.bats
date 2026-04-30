#!/usr/bin/env bats

load '../helpers'

setup() {
  setup_harness_tmp
  HARNESS_SESSION_ID=$(harness-init)
  export HARNESS_SESSION_ID
  cat > "$HARNESS_HOME/sessions/$HARNESS_SESSION_ID/policy.md" <<'POLICY'
# Session Constitution
session-id: dummy

## 1. Goal
Refactor monolith into pkg modules.

## 2. Context budget
- Window threshold for silent compaction: 75%
POLICY
}
teardown() { teardown_harness_tmp; }

session_dir() { echo "$HARNESS_HOME/sessions/$HARNESS_SESSION_ID"; }

@test "creates externalized.md and prints its path" {
  run harness-compact-prep
  [ "$status" -eq 0 ]
  [ -f "$(session_dir)/externalized.md" ]
  [[ "$output" == *"externalized.md" ]]
}

@test "externalized.md contains the Constitution verbatim" {
  harness-checkpoint "M1"
  run harness-compact-prep
  local out
  out=$(cat "$(session_dir)/externalized.md")
  [[ "$out" == *"# Session Constitution"* ]]
  [[ "$out" == *"Refactor monolith into pkg modules."* ]]
}

@test "externalized.md surfaces the last milestones" {
  for i in 1 2 3; do harness-checkpoint "M$i: did thing $i"; done
  run harness-compact-prep
  local out
  out=$(cat "$(session_dir)/externalized.md")
  [[ "$out" == *"M1: did thing 1"* ]]
  [[ "$out" == *"M3: did thing 3"* ]]
}

@test "externalized.md includes only the last 3 verifications" {
  harness-verify "v1" "true"
  harness-verify "v2" "true"
  harness-verify "v3" "true"
  harness-verify "v4" "true"
  run harness-compact-prep
  local out
  out=$(cat "$(session_dir)/externalized.md")
  [[ "$out" != *"## [PASS] v1"* ]]
  [[ "$out" == *"## [PASS] v2"* ]]
  [[ "$out" == *"## [PASS] v3"* ]]
  [[ "$out" == *"## [PASS] v4"* ]]
}

@test "externalized.md is overwritten (not appended) on each run" {
  harness-checkpoint "first"
  harness-compact-prep
  local size1
  size1=$(wc -c < "$(session_dir)/externalized.md")
  harness-compact-prep   # second call, no new state
  local size2
  size2=$(wc -c < "$(session_dir)/externalized.md")
  # size shouldn't ~double
  [ "$size2" -lt $((size1 * 3 / 2)) ]
}

@test "exit 1 when no session dir is found" {
  unset HARNESS_SESSION_ID
  rm -rf "$HARNESS_HOME/sessions"
  run harness-compact-prep
  [ "$status" -eq 1 ]
}

@test "Resume protocol section is present" {
  run harness-compact-prep
  [[ "$(cat "$(session_dir)/externalized.md")" == *"## Resume protocol"* ]]
}
