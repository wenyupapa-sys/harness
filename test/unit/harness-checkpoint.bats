#!/usr/bin/env bats

load '../helpers'

setup() {
  setup_harness_tmp
  HARNESS_SESSION_ID=$(harness-init)
  export HARNESS_SESSION_ID
}
teardown() { teardown_harness_tmp; }

session_dir() { echo "$HARNESS_HOME/sessions/$HARNESS_SESSION_ID"; }

@test "happy path: appends a single JSONL line" {
  run harness-checkpoint "M1: did the thing"
  [ "$status" -eq 0 ]
  [ -s "$(session_dir)/timeline.jsonl" ]
  local n
  n=$(wc -l < "$(session_dir)/timeline.jsonl" | tr -d ' ')
  [ "$n" -eq 1 ]
}

@test "JSONL line contains expected fields" {
  run harness-checkpoint "M1: did the thing"
  [ "$status" -eq 0 ]
  local line
  line=$(cat "$(session_dir)/timeline.jsonl")
  [[ "$line" == *'"summary":"M1: did the thing"'* ]]
  [[ "$line" == *'"token_est":null'* ]]
  [[ "$line" == *'"source":"claude"'* ]]
  [[ "$line" =~ \"ts\":\"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\" ]]
}

@test "--token-est sets numeric field" {
  run harness-checkpoint "M2" --token-est 12345
  [ "$status" -eq 0 ]
  [[ "$(cat "$(session_dir)/timeline.jsonl")" == *'"token_est":12345'* ]]
}

@test "--source user is honored" {
  run harness-checkpoint "ended" --source user
  [ "$status" -eq 0 ]
  [[ "$(cat "$(session_dir)/timeline.jsonl")" == *'"source":"user"'* ]]
}

@test "rejects invalid --source value with exit 2" {
  run harness-checkpoint "M1" --source bogus
  [ "$status" -eq 2 ]
}

@test "rejects unknown flag with exit 2" {
  run harness-checkpoint "M1" --pizza
  [ "$status" -eq 2 ]
}

@test "rejects missing summary with exit 2" {
  run harness-checkpoint
  [ "$status" -eq 2 ]
}

@test "exit 1 when session dir is missing and no fallback exists" {
  unset HARNESS_SESSION_ID
  rm -rf "$HARNESS_HOME/sessions"
  run harness-checkpoint "M1"
  [ "$status" -eq 1 ]
}

@test "fallback: uses latest session when env var is unset" {
  local existing="$HARNESS_SESSION_ID"
  unset HARNESS_SESSION_ID
  run harness-checkpoint "M1"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"session env lost"* || "$output" == *"session env lost"* ]]
  [ -s "$HARNESS_HOME/sessions/$existing/timeline.jsonl" ]
}

@test "embedded quotes in summary are escaped" {
  run harness-checkpoint 'said "hello"'
  [ "$status" -eq 0 ]
  [[ "$(cat "$(session_dir)/timeline.jsonl")" == *'said \"hello\"'* ]]
}
