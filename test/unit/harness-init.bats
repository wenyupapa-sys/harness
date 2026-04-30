#!/usr/bin/env bats

load '../helpers'

setup() { setup_harness_tmp; }
teardown() { teardown_harness_tmp; }

@test "harness-init creates session dir and prints session-id" {
  run harness-init
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^[0-9]+-[0-9]+$ ]]
  [ -d "$HARNESS_HOME/sessions/$output" ]
}

@test "harness-init creates the 4 expected empty files" {
  run harness-init
  [ "$status" -eq 0 ]
  local id="$output"
  for f in policy.md timeline.jsonl verifications.md externalized.md; do
    [ -f "$HARNESS_HOME/sessions/$id/$f" ]
    [ ! -s "$HARNESS_HOME/sessions/$id/$f" ]   # zero size
  done
}

@test "harness-init writes a .session-start marker" {
  run harness-init
  [ "$status" -eq 0 ]
  [ -f "$HARNESS_HOME/sessions/$output/.session-start" ]
  # marker should be a unix timestamp
  local val
  val=$(cat "$HARNESS_HOME/sessions/$output/.session-start")
  [[ "$val" =~ ^[0-9]+$ ]]
}

@test "harness-init exits 1 when sessions dir is unwritable" {
  chmod 000 "$HARNESS_HOME"
  run harness-init
  chmod 755 "$HARNESS_HOME"   # restore so teardown can clean
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"cannot create"* || "$output" == *"cannot create"* ]]
}
