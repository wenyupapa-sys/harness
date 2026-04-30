#!/usr/bin/env bash
# End-to-end smoke test: simulates a session lifecycle and asserts artifacts.
set -uo pipefail

SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$SKILL_DIR/bin"

# Isolated test home
SMOKE_HOME=$(mktemp -d -t harness-smoke-XXXXXX)
trap 'rm -rf "$SMOKE_HOME"' EXIT

export HARNESS_HOME="$SMOKE_HOME"
export PATH="$BIN:$PATH"

fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }
pass() { echo "  ok  $*"; }

echo "smoke: starting in $SMOKE_HOME"

# 1. init
SESSION_ID=$(harness-init) || fail "harness-init exit non-zero"
[[ "$SESSION_ID" =~ ^[0-9]+-[0-9]+$ ]] || fail "session-id format wrong: $SESSION_ID"
export HARNESS_SESSION_ID="$SESSION_ID"
pass "harness-init produced session $SESSION_ID"

SDIR="$SMOKE_HOME/sessions/$SESSION_ID"
[[ -d "$SDIR" ]] || fail "session dir missing"

# 2. write a fake policy.md (skipping the AskUserQuestion path)
cat > "$SDIR/policy.md" <<'POLICY'
# Session Constitution

## 1. Goal
Smoke test the harness skill scripts end-to-end.

## 2. Context budget
- Window threshold for silent compaction: 75%
POLICY
pass "policy.md written"

# 3. three checkpoints
harness-checkpoint "M1: did first thing" || fail "checkpoint 1 failed"
harness-checkpoint "M2: did second thing" || fail "checkpoint 2 failed"
harness-checkpoint "M3: did third thing" || fail "checkpoint 3 failed"
[[ $(wc -l <"$SDIR/timeline.jsonl") -eq 3 ]] || fail "expected 3 timeline lines"
pass "3 checkpoints recorded"

# 4. two verifications: one PASS, one FAIL
harness-verify "first thing exists" "test -d $SMOKE_HOME"
[[ $? -eq 0 ]] || fail "PASS verify exited non-zero"
harness-verify "impossible claim" "false" || true
# Above gives exit 1, but `|| true` keeps the script alive for the assertion
grep -q '## \[PASS\] first thing exists' "$SDIR/verifications.md" || fail "PASS section missing"
grep -q '## \[FAIL\] impossible claim' "$SDIR/verifications.md" || fail "FAIL section missing"
pass "PASS + FAIL verifications recorded"

# 5. compact-prep
OUT=$(harness-compact-prep) || fail "compact-prep failed"
[[ -f "$OUT" ]] || fail "compact-prep did not produce externalized.md"
EXT_CONTENT=$(cat "$OUT")
[[ "$EXT_CONTENT" == *"# Session Constitution"* ]] || fail "externalized.md missing Constitution"
[[ "$EXT_CONTENT" == *"M1: did first thing"* ]] || fail "externalized.md missing M1"
[[ "$EXT_CONTENT" == *"M3: did third thing"* ]] || fail "externalized.md missing M3"
[[ "$EXT_CONTENT" == *"impossible claim"* ]] || fail "externalized.md missing FAIL section"
[[ "$EXT_CONTENT" == *"## Resume protocol"* ]] || fail "externalized.md missing Resume protocol"
pass "externalized.md content correct"

# 6. status
STATUS_OUT=$(harness-status)
[[ "$STATUS_OUT" == *"session: $SESSION_ID"* ]] || fail "status missing session id"
[[ "$STATUS_OUT" == *"goal: Smoke test the harness skill scripts end-to-end."* ]] || fail "status missing goal"
[[ "$STATUS_OUT" == *"milestones: 3"* ]] || fail "status milestones wrong"
[[ "$STATUS_OUT" == *"verifications: 1 pass / 1 fail"* ]] || fail "status verification counts wrong"
[[ "$STATUS_OUT" == *"drift: no"* ]] || fail "status drift wrong"
pass "harness-status correct"

echo "SMOKE PASS"
