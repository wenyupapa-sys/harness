#!/usr/bin/env bats

load '../helpers'

setup() {
  setup_harness_tmp
  HARNESS_SESSION_ID=$(harness-init)
  export HARNESS_SESSION_ID
  cat > "$HARNESS_HOME/sessions/$HARNESS_SESSION_ID/policy.md" <<'POLICY'
# Session Constitution

## 1. Goal
Build the harness skill v1.

## 2. Context budget
- 75%
POLICY
  # Simulate new contract: SKILL.md writes .session-start AFTER policy.md is written.
  date +%s > "$HARNESS_HOME/sessions/$HARNESS_SESSION_ID/.session-start"
}
teardown() { teardown_harness_tmp; }

@test "prints session id" {
  run harness-status
  [ "$status" -eq 0 ]
  [[ "$output" == *"session: $HARNESS_SESSION_ID"* ]]
}

@test "prints goal first non-empty line under '## 1. Goal'" {
  run harness-status
  [[ "$output" == *"goal: Build the harness skill v1."* ]]
}

@test "prints zero counts on a fresh session" {
  run harness-status
  [[ "$output" == *"milestones: 0"* ]]
  [[ "$output" == *"verifications: 0 pass / 0 fail"* ]]
}

@test "milestone count reflects timeline.jsonl line count" {
  harness-checkpoint "M1"
  harness-checkpoint "M2"
  run harness-status
  [[ "$output" == *"milestones: 2"* ]]
}

@test "verification pass/fail counts are accurate" {
  harness-verify "ok" "true"
  harness-verify "bad" "false" || true
  harness-verify "also ok" "true"
  run harness-status
  [[ "$output" == *"verifications: 2 pass / 1 fail"* ]]
}

@test "drift: no on a fresh session" {
  run harness-status
  [[ "$output" == *"drift: no"* ]]
}

@test "drift: yes when policy.md is touched after session start" {
  sleep 3   # ensure mtime > start_ts + grace
  echo "tampered" >> "$HARNESS_HOME/sessions/$HARNESS_SESSION_ID/policy.md"
  run harness-status
  [[ "$output" == *"drift: yes"* ]]
}

@test "prints '(unset)' when policy.md has no Goal section" {
  : > "$HARNESS_HOME/sessions/$HARNESS_SESSION_ID/policy.md"
  run harness-status
  [[ "$output" == *"goal: (unset)"* ]]
}

@test "prints 'no session' when no sessions exist" {
  unset HARNESS_SESSION_ID
  rm -rf "$HARNESS_HOME/sessions"
  run harness-status
  [ "$status" -eq 0 ]
  [[ "$output" == *"no session"* ]]
}

@test "rubric: PASS=2 FAIL=1 milestones=5 blockers=1 → 66% / 80%" {
  harness-checkpoint "M1"
  harness-checkpoint "M2"
  harness-checkpoint "M3"
  harness-checkpoint "BLOCKER: stuck on something"
  harness-checkpoint "M5"
  harness-verify "v1" "true" >/dev/null
  harness-verify "v2" "true" >/dev/null
  harness-verify "v3" "false" >/dev/null 2>&1 || true

  run harness-status --rubric
  [ "$status" -eq 0 ]
  [[ "$output" == *"verification rigor: 66% (2/3)"* ]]
  [[ "$output" == *"reliability:        80% (4/5)"* ]]
}

@test "rubric: 0 verifications + 0 milestones → (no data) for both" {
  run harness-status --rubric
  [ "$status" -eq 0 ]
  [[ "$output" == *"verification rigor: (no data)"* ]]
  [[ "$output" == *"reliability:        (no data)"* ]]
}

@test "regression: no --rubric flag → output has no rubric block" {
  harness-checkpoint "M1"
  harness-verify "v1" "true" >/dev/null

  run harness-status
  [ "$status" -eq 0 ]
  [[ "$output" != *"rubric"* ]]
  [[ "$output" != *"verification rigor"* ]]
}
