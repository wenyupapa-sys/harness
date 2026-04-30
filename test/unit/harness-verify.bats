#!/usr/bin/env bats

load '../helpers'

setup() {
  setup_harness_tmp
  HARNESS_SESSION_ID=$(harness-init)
  export HARNESS_SESSION_ID
}
teardown() { teardown_harness_tmp; }

session_dir() { echo "$HARNESS_HOME/sessions/$HARNESS_SESSION_ID"; }

@test "PASS: cmd exits 0 → script exits 0, ledger gets PASS section" {
  run harness-verify "file exists" "test -d $HARNESS_HOME"
  [ "$status" -eq 0 ]
  local v
  v=$(cat "$(session_dir)/verifications.md")
  [[ "$v" == *"## [PASS] file exists"* ]]
  [[ "$v" == *"- exit: 0"* ]]
}

@test "FAIL: cmd exits 1 → script exits 1, ledger gets FAIL section" {
  run harness-verify "thing works" "false"
  [ "$status" -eq 1 ]
  local v
  v=$(cat "$(session_dir)/verifications.md")
  [[ "$v" == *"## [FAIL] thing works"* ]]
  [[ "$v" == *"- exit: 1"* ]]
}

@test "transparent: cmd exits 7 → script exits 7" {
  run harness-verify "custom exit" "exit 7"
  [ "$status" -eq 7 ]
  [[ "$(cat "$(session_dir)/verifications.md")" == *"- exit: 7"* ]]
}

@test "stdout is captured into the ledger (truncated to 500 chars)" {
  run harness-verify "echo test" 'printf hello-world'
  [ "$status" -eq 0 ]
  [[ "$(cat "$(session_dir)/verifications.md")" == *"hello-world"* ]]
}

@test "exit 65 (EX_DATAERR) when no args" {
  run harness-verify
  [ "$status" -eq 65 ]
}

@test "exit 65 when only one arg" {
  run harness-verify "claim only"
  [ "$status" -eq 65 ]
}

@test "exit 65 when too many args" {
  run harness-verify a b c
  [ "$status" -eq 65 ]
}

@test "exit 127 when evidence cmd is not found" {
  run harness-verify "cmd missing" "definitely-not-a-real-cmd-xyz"
  [ "$status" -eq 127 ]
  [[ "$(cat "$(session_dir)/verifications.md")" == *"## [FAIL] cmd missing"* ]]
}

@test "exit 124 when evidence cmd times out (uses 1s test override)" {
  HARNESS_VERIFY_TIMEOUT=1 run harness-verify "slow cmd" "sleep 5"
  [ "$status" -eq 124 ]
  [[ "$(cat "$(session_dir)/verifications.md")" == *"## [FAIL] slow cmd"* ]]
}

@test "ledger appends across multiple invocations" {
  harness-verify "first" "true"
  harness-verify "second" "false" || true
  local v
  v=$(cat "$(session_dir)/verifications.md")
  [[ "$v" == *"## [PASS] first"* ]]
  [[ "$v" == *"## [FAIL] second"* ]]
}
