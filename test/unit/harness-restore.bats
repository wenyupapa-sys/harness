#!/usr/bin/env bats

load '../helpers'

setup() { setup_harness_tmp; }
teardown() { teardown_harness_tmp; }

# Helper to create a fully populated old session for restore tests
create_old_session() {
  local OLD_ID
  OLD_ID=$(harness-init)
  cat > "$HARNESS_HOME/sessions/$OLD_ID/policy.md" <<POLICY
# Session Constitution
session-id: $OLD_ID
created-at: 2026-04-30T10:00:00Z

## 1. Goal
Old session goal — refactor X into Y.

## 2. Context budget
- Window threshold for silent compaction: 75%

## 3. Verification standard
- tests pass

## 4. Escalation rules
- 3 fails

## 5. Invariants
- one in_progress
POLICY
  date +%s > "$HARNESS_HOME/sessions/$OLD_ID/.session-start"

  HARNESS_SESSION_ID="$OLD_ID" harness-checkpoint "M1: did first thing" >/dev/null
  HARNESS_SESSION_ID="$OLD_ID" harness-checkpoint "M2: did second thing" >/dev/null
  HARNESS_SESSION_ID="$OLD_ID" harness-verify "thing1" "true" >/dev/null
  HARNESS_SESSION_ID="$OLD_ID" harness-verify "thing2" "false" >/dev/null 2>&1 || true
  HARNESS_SESSION_ID="$OLD_ID" harness-compact-prep >/dev/null

  printf '%s' "$OLD_ID"
}

@test "happy path: new dir has 4 files; policy.md has restored-from + old Goal verbatim" {
  OLD_ID=$(create_old_session)
  run harness-restore "$OLD_ID"
  [ "$status" -eq 0 ]
  NEW_ID="$output"
  [ -d "$HARNESS_HOME/sessions/$NEW_ID" ]
  for f in policy.md timeline.jsonl verifications.md externalized.md; do
    [ -f "$HARNESS_HOME/sessions/$NEW_ID/$f" ]
  done
  local p
  p=$(cat "$HARNESS_HOME/sessions/$NEW_ID/policy.md")
  [[ "$p" == *"restored-from: $OLD_ID"* ]]
  [[ "$p" == *"Old session goal — refactor X into Y."* ]]
  [[ "$p" == *"session-id: $NEW_ID"* ]]
}

@test "new session-id is different from old; .session-start has current ts" {
  OLD_ID=$(create_old_session)
  local before
  before=$(date +%s)
  NEW_ID=$(harness-restore "$OLD_ID")
  [ "$NEW_ID" != "$OLD_ID" ]
  [ -f "$HARNESS_HOME/sessions/$NEW_ID/.session-start" ]
  local stamp
  stamp=$(cat "$HARNESS_HOME/sessions/$NEW_ID/.session-start")
  [[ "$stamp" =~ ^[0-9]+$ ]]
  [ "$stamp" -ge "$before" ]
}

@test "starter pack: externalized.md contains old Constitution + recent milestones + recent verifications" {
  OLD_ID=$(create_old_session)
  NEW_ID=$(harness-restore "$OLD_ID")
  local ext
  ext=$(cat "$HARNESS_HOME/sessions/$NEW_ID/externalized.md")
  [[ "$ext" == *"Old session goal"* ]]
  [[ "$ext" == *"M1: did first thing"* ]]
  [[ "$ext" == *"thing1"* ]]
}

@test "new ledgers (timeline + verifications) are zero-byte" {
  OLD_ID=$(create_old_session)
  NEW_ID=$(harness-restore "$OLD_ID")
  [ ! -s "$HARNESS_HOME/sessions/$NEW_ID/timeline.jsonl" ]
  [ ! -s "$HARNESS_HOME/sessions/$NEW_ID/verifications.md" ]
}

@test "exit 64 when old session does not exist" {
  run harness-restore nonexistent-session-99999
  [ "$status" -eq 64 ]
}

@test "exit 65 on arg validation: no arg, too many args" {
  run harness-restore
  [ "$status" -eq 65 ]

  run harness-restore foo bar
  [ "$status" -eq 65 ]
}
