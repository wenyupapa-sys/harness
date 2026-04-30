# Harness Skill v1 — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` (recommended) or `superpowers:executing-plans` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the v1 `harness` Claude Code skill defined in `2026-04-30-harness-skill-design.md`: a SKILL.md contract + 5 bash scripts + per-session state directory that, when invoked via `/harness`, establishes a Constitution and enforces milestone checkpoints, evidence-backed verifications, and silent context compaction for the rest of the session.

**Architecture:** Plain bash scripts under `bin/`, called by Claude per the operating rules baked into `SKILL.md`. State files (markdown + JSONL) live under `~/.harness/sessions/<id>/` for each invocation. No daemon, no hooks, no settings.json changes — the skill itself is the contract.

**Tech Stack:** bash 3.2+ (macOS-friendly), `bats-core` for unit tests, `shellcheck` for static analysis, `timeout` (coreutils via `brew install coreutils` if missing on macOS — falls back to `gtimeout`), `awk`/`sed`/`grep` for state file parsing. Python NOT required.

**Spec reference:** `/Users/aaron/.claude/skills/harness/docs/2026-04-30-harness-skill-design.md` (the source of truth for all decisions D1–D10, contracts §5, schemas §6, error matrix §8).

---

## File structure

```
~/.claude/skills/harness/
├── SKILL.md                          # the contract Claude follows
├── VERSION                           # "1.0.0" at ship time
├── bin/
│   ├── harness-init                  # create session dir
│   ├── harness-checkpoint            # append milestone
│   ├── harness-verify                # run evidence cmd, log, exit-passthrough
│   ├── harness-compact-prep          # flush externalized.md
│   └── harness-status                # session health summary
├── templates/
│   └── policy.md.tmpl                # Constitution template
├── test/
│   ├── unit/
│   │   ├── harness-init.bats
│   │   ├── harness-checkpoint.bats
│   │   ├── harness-verify.bats
│   │   ├── harness-compact-prep.bats
│   │   └── harness-status.bats
│   ├── helpers.bash                  # shared bats setup/teardown
│   └── smoke.sh                      # end-to-end smoke test
└── docs/
    ├── 2026-04-30-harness-skill-design.md      # spec (already exists)
    ├── 2026-04-30-harness-skill-plan.md        # this file
    └── v1-ship-evidence.md                     # filled at Task 11
```

Each file has one responsibility. `bin/*` scripts read `$HARNESS_SESSION_ID` env var and operate on `~/.harness/sessions/$ID/`. `SKILL.md` is the only thing Claude loads at `/harness` invocation; it tells Claude when to call which script. `test/helpers.bash` keeps bats boilerplate DRY across the 5 unit test files.

---

## Conventions used in every script task

For each of Tasks 2–6 (one per `bin/` script), the workflow is identical:

1. Write bats test (full code)
2. Run bats → expect FAIL (driver doesn't exist yet)
3. Write the script (full bash code)
4. `chmod +x` + run bats → expect PASS
5. `shellcheck` clean
6. Commit

Each step is its own checkbox. Code blocks contain the literal content to write — no placeholders, no "similar to above".

---

## Task 1: Project skeleton + tooling check + git init

**Files:**
- Create: `~/.claude/skills/harness/SKILL.md` (empty stub)
- Create: `~/.claude/skills/harness/VERSION`
- Create: `~/.claude/skills/harness/bin/{harness-init,harness-checkpoint,harness-verify,harness-compact-prep,harness-status}` (empty executable stubs)
- Create: `~/.claude/skills/harness/templates/policy.md.tmpl` (empty stub)
- Create: `~/.claude/skills/harness/test/{unit/,helpers.bash,smoke.sh}` (empty stubs)
- Create: `~/.claude/skills/harness/.gitignore`
- Existing: `~/.claude/skills/harness/docs/{2026-04-30-harness-skill-design.md, 2026-04-30-harness-skill-plan.md}`

- [ ] **Step 1.1: Verify required tools are installed**

Run:
```bash
command -v bash >/dev/null && bash --version | head -1
command -v bats >/dev/null && bats --version || echo "MISSING: bats"
command -v shellcheck >/dev/null && shellcheck --version | head -2 || echo "MISSING: shellcheck"
command -v timeout >/dev/null || command -v gtimeout >/dev/null || echo "MISSING: timeout (try: brew install coreutils)"
```

Expected: all four tools report a version. If any reports MISSING, install via:
```bash
brew install bats-core shellcheck coreutils
```

- [ ] **Step 1.2: Create directory tree**

Run:
```bash
mkdir -p ~/.claude/skills/harness/{bin,templates,test/unit}
ls -la ~/.claude/skills/harness/
```

Expected: directories `bin/`, `templates/`, `test/unit/`, `docs/` exist.

- [ ] **Step 1.3: Create empty executable script stubs**

Run:
```bash
cd ~/.claude/skills/harness
for s in harness-init harness-checkpoint harness-verify harness-compact-prep harness-status; do
  printf '#!/usr/bin/env bash\n# stub — implemented in Task %s\nexit 1\n' "$s" > "bin/$s"
  chmod +x "bin/$s"
done
ls -la bin/
```

Expected: 5 files, all `-rwxr-xr-x`, each contains a 3-line shebang stub.

- [ ] **Step 1.4: Create empty SKILL.md, VERSION, .gitignore, template stub**

Run:
```bash
cd ~/.claude/skills/harness
echo "1.0.0-dev" > VERSION
cat > .gitignore <<'EOF'
*.bak
.DS_Store
test/tmp/
EOF
touch SKILL.md templates/policy.md.tmpl test/helpers.bash test/smoke.sh
chmod +x test/smoke.sh
ls -la
```

Expected: `SKILL.md`, `VERSION`, `.gitignore`, `templates/policy.md.tmpl`, `test/helpers.bash`, `test/smoke.sh` all exist.

- [ ] **Step 1.5: git init and initial commit**

Run:
```bash
cd ~/.claude/skills/harness
git init -b main
git add -A
git status
```

Expected: `git status` lists all skeleton files as new, on branch `main`.

- [ ] **Step 1.6: Commit skeleton**

Run:
```bash
cd ~/.claude/skills/harness
git commit -m "feat: project skeleton for harness skill v1"
git log --oneline
```

Expected: one commit, message `feat: project skeleton for harness skill v1`.

---

## Task 2: harness-init (TDD)

**Files:**
- Create: `~/.claude/skills/harness/test/helpers.bash` (shared bats setup)
- Create: `~/.claude/skills/harness/test/unit/harness-init.bats`
- Modify: `~/.claude/skills/harness/bin/harness-init` (replace stub)

Per spec §5.2: input none, side effect creates session dir + 4 empty files, stdout is session-id, exit 0/1.

- [ ] **Step 2.1: Write shared bats helper**

Write `~/.claude/skills/harness/test/helpers.bash`:
```bash
# Shared bats setup — sources HARNESS_HOME to a temp dir per test
setup_harness_tmp() {
  HARNESS_TMP=$(mktemp -d -t harness-test-XXXXXX)
  export HARNESS_HOME="$HARNESS_TMP"
  export PATH="$BATS_TEST_DIRNAME/../../bin:$PATH"
  unset HARNESS_SESSION_ID
}
teardown_harness_tmp() {
  [[ -n "${HARNESS_TMP:-}" && -d "$HARNESS_TMP" ]] && rm -rf "$HARNESS_TMP"
}
```

- [ ] **Step 2.2: Write bats test**

Write `~/.claude/skills/harness/test/unit/harness-init.bats`:
```bash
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
```

- [ ] **Step 2.3: Run bats — expect FAIL (stub still in place)**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-init.bats
```

Expected: 4 tests, all FAIL (because `bin/harness-init` still exits 1 immediately).

- [ ] **Step 2.4: Implement harness-init**

Write `~/.claude/skills/harness/bin/harness-init`:
```bash
#!/usr/bin/env bash
# harness-init — create a fresh ~/.harness/sessions/<id>/ directory.
# Stdout: <session-id>   (format: <PID>-<unix-ts>)
# Exit:   0 success / 1 IO failure
set -euo pipefail

SESSION_ROOT="${HARNESS_HOME:-$HOME/.harness}/sessions"
SESSION_ID="$$-$(date +%s)"
SESSION_DIR="$SESSION_ROOT/$SESSION_ID"

if ! mkdir -p "$SESSION_DIR" 2>/dev/null; then
  echo "harness-init: cannot create $SESSION_DIR" >&2
  exit 1
fi

# Create the 4 state files (empty)
for f in policy.md timeline.jsonl verifications.md externalized.md; do
  if ! : >"$SESSION_DIR/$f" 2>/dev/null; then
    echo "harness-init: cannot create $SESSION_DIR/$f" >&2
    rm -rf "$SESSION_DIR"
    exit 1
  fi
done

# Stash session-start ts for drift detection by harness-status
date +%s >"$SESSION_DIR/.session-start"

echo "$SESSION_ID"
```

- [ ] **Step 2.5: Run bats — expect PASS**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-init.bats
```

Expected: 4 tests, all PASS.

- [ ] **Step 2.6: shellcheck**

Run:
```bash
cd ~/.claude/skills/harness
shellcheck bin/harness-init
```

Expected: no output (zero errors / warnings).

- [ ] **Step 2.7: Commit**

Run:
```bash
cd ~/.claude/skills/harness
git add bin/harness-init test/helpers.bash test/unit/harness-init.bats
git commit -m "feat(harness-init): create session dir + 4 state files; bats covered"
```

---

## Task 3: harness-checkpoint (TDD)

**Files:**
- Create: `~/.claude/skills/harness/test/unit/harness-checkpoint.bats`
- Modify: `~/.claude/skills/harness/bin/harness-checkpoint` (replace stub)

Per spec §5.3: inputs `<summary> [--token-est N] [--source claude|user|system]`, appends a JSONL line, env fallback to latest session dir, exits 0/1/2.

- [ ] **Step 3.1: Write bats test**

Write `~/.claude/skills/harness/test/unit/harness-checkpoint.bats`:
```bash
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
```

- [ ] **Step 3.2: Run bats — expect FAIL**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-checkpoint.bats
```

Expected: 10 tests, all FAIL.

- [ ] **Step 3.3: Implement harness-checkpoint**

Write `~/.claude/skills/harness/bin/harness-checkpoint`:
```bash
#!/usr/bin/env bash
# harness-checkpoint — append one milestone JSONL line to timeline.jsonl
# Usage: harness-checkpoint <summary> [--token-est N] [--source claude|user|system]
# Exit:  0 success / 1 session dir not found / 2 malformed args
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "usage: harness-checkpoint <summary> [--token-est N] [--source claude|user|system]" >&2
  exit 2
fi

SUMMARY="$1"; shift
TOKEN_EST="null"
SOURCE="claude"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --token-est)
      shift
      [[ $# -gt 0 ]] || { echo "harness-checkpoint: --token-est needs a value" >&2; exit 2; }
      TOKEN_EST="$1"
      ;;
    --source)
      shift
      [[ $# -gt 0 ]] || { echo "harness-checkpoint: --source needs a value" >&2; exit 2; }
      SOURCE="$1"
      ;;
    *)
      echo "harness-checkpoint: unknown arg: $1" >&2
      exit 2
      ;;
  esac
  shift
done

case "$SOURCE" in
  claude|user|system) ;;
  *) echo "harness-checkpoint: --source must be claude|user|system" >&2; exit 2 ;;
esac

# Locate session dir
SESSION_ROOT="${HARNESS_HOME:-$HOME/.harness}/sessions"
SESSION_DIR=""
if [[ -n "${HARNESS_SESSION_ID:-}" ]]; then
  SESSION_DIR="$SESSION_ROOT/$HARNESS_SESSION_ID"
else
  # Fallback: most recently modified session dir
  if [[ -d "$SESSION_ROOT" ]]; then
    SESSION_DIR=$(ls -1dt "$SESSION_ROOT"/*/ 2>/dev/null | head -1 | sed 's:/*$::')
  fi
  [[ -n "$SESSION_DIR" ]] && echo "harness-checkpoint: session env lost, using $(basename "$SESSION_DIR")" >&2
fi

if [[ -z "$SESSION_DIR" || ! -d "$SESSION_DIR" ]]; then
  echo "harness-checkpoint: no session dir" >&2
  exit 1
fi

TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
# JSON-escape: backslash first, then double quote
SAFE_SUMMARY=$(printf '%s' "$SUMMARY" | sed 's/\\/\\\\/g; s/"/\\"/g')

printf '{"ts":"%s","summary":"%s","token_est":%s,"source":"%s"}\n' \
  "$TS" "$SAFE_SUMMARY" "$TOKEN_EST" "$SOURCE" \
  >>"$SESSION_DIR/timeline.jsonl"
```

- [ ] **Step 3.4: Run bats — expect PASS**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-checkpoint.bats
```

Expected: 10 tests, all PASS.

- [ ] **Step 3.5: shellcheck**

Run:
```bash
cd ~/.claude/skills/harness
shellcheck bin/harness-checkpoint
```

Expected: no output.

- [ ] **Step 3.6: Commit**

Run:
```bash
cd ~/.claude/skills/harness
git add bin/harness-checkpoint test/unit/harness-checkpoint.bats
git commit -m "feat(harness-checkpoint): append milestone JSONL with env fallback; bats covered"
```

---

## Task 4: harness-verify (TDD)

**Files:**
- Create: `~/.claude/skills/harness/test/unit/harness-verify.bats`
- Modify: `~/.claude/skills/harness/bin/harness-verify` (replace stub)

Per spec §5.4: validates args first (exit 65 if invalid), runs evidence-cmd under 30s timeout, appends markdown section, **passes through evidence-cmd's exit code**.

- [ ] **Step 4.1: Write bats test**

Write `~/.claude/skills/harness/test/unit/harness-verify.bats`:
```bash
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
```

- [ ] **Step 4.2: Run bats — expect FAIL**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-verify.bats
```

Expected: 10 tests, all FAIL.

- [ ] **Step 4.3: Implement harness-verify**

Write `~/.claude/skills/harness/bin/harness-verify`:
```bash
#!/usr/bin/env bash
# harness-verify — run an evidence command, log the outcome, exit with cmd's code.
# Usage: harness-verify <claim> <evidence-cmd>
# Exit:
#   passthrough of evidence-cmd's own exit code on success/failure
#   65   args invalid (this script's own EX_DATAERR)
#   124  evidence-cmd timed out
#   127  evidence-cmd not found
#   1    session dir / IO failure
set -uo pipefail   # NOT -e — we MUST capture cmd's non-zero exits.

# 1. Arg validation (spec §5.4: validate FIRST, before running cmd)
if [[ $# -ne 2 ]]; then
  echo "usage: harness-verify <claim> <evidence-cmd>" >&2
  exit 65
fi

CLAIM="$1"
CMD="$2"
TIMEOUT_S="${HARNESS_VERIFY_TIMEOUT:-30}"

# 2. Locate session dir
SESSION_ROOT="${HARNESS_HOME:-$HOME/.harness}/sessions"
SESSION_DIR=""
if [[ -n "${HARNESS_SESSION_ID:-}" ]]; then
  SESSION_DIR="$SESSION_ROOT/$HARNESS_SESSION_ID"
else
  if [[ -d "$SESSION_ROOT" ]]; then
    SESSION_DIR=$(ls -1dt "$SESSION_ROOT"/*/ 2>/dev/null | head -1 | sed 's:/*$::')
  fi
  [[ -n "$SESSION_DIR" ]] && echo "harness-verify: session env lost, using $(basename "$SESSION_DIR")" >&2
fi

if [[ -z "$SESSION_DIR" || ! -d "$SESSION_DIR" ]]; then
  echo "harness-verify: no session dir" >&2
  exit 1
fi

# 3. Pick a timeout binary (macOS may use gtimeout)
if command -v timeout >/dev/null 2>&1; then
  TO=timeout
elif command -v gtimeout >/dev/null 2>&1; then
  TO=gtimeout
else
  echo "harness-verify: no timeout binary found (brew install coreutils)" >&2
  exit 1
fi

# 4. Run cmd, capture all output + exit
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
TMP=$(mktemp)
"$TO" "${TIMEOUT_S}s" bash -c "$CMD" >"$TMP" 2>&1
EXIT=$?

OUTPUT=$(head -c 500 "$TMP")
rm -f "$TMP"

if [[ $EXIT -eq 0 ]]; then
  STATUS="PASS"
else
  STATUS="FAIL"
fi

# 5. Append the markdown section
{
  printf '\n## [%s] %s\n' "$STATUS" "$CLAIM"
  printf -- '- ts: %s\n' "$TS"
  printf -- '- cmd: `%s`\n' "$CMD"
  printf -- '- exit: %s\n' "$EXIT"
  printf -- '- stdout (first 500 chars):\n\n'
  printf '  ```\n'
  # Indent every output line with 2 spaces so it stays inside the fenced block
  printf '%s' "$OUTPUT" | sed 's/^/  /'
  printf '\n  ```\n'
} >>"$SESSION_DIR/verifications.md"

exit "$EXIT"
```

- [ ] **Step 4.4: Run bats — expect PASS**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-verify.bats
```

Expected: 10 tests, all PASS. (Note: the timeout test uses `HARNESS_VERIFY_TIMEOUT=1` to keep the suite fast.)

- [ ] **Step 4.5: shellcheck**

Run:
```bash
cd ~/.claude/skills/harness
shellcheck bin/harness-verify
```

Expected: no output.

- [ ] **Step 4.6: Commit**

Run:
```bash
cd ~/.claude/skills/harness
git add bin/harness-verify test/unit/harness-verify.bats
git commit -m "feat(harness-verify): evidence cmd runner with exit-passthrough; bats covered"
```

---

## Task 5: harness-compact-prep (TDD)

**Files:**
- Create: `~/.claude/skills/harness/test/unit/harness-compact-prep.bats`
- Modify: `~/.claude/skills/harness/bin/harness-compact-prep` (replace stub)

Per spec §5.5 / §6.4: reads `policy.md`, last 20 timeline lines, last 3 verification sections; writes externalized.md (overwrite), prints its path.

- [ ] **Step 5.1: Write bats test**

Write `~/.claude/skills/harness/test/unit/harness-compact-prep.bats`:
```bash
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
```

- [ ] **Step 5.2: Run bats — expect FAIL**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-compact-prep.bats
```

Expected: 7 tests, all FAIL.

- [ ] **Step 5.3: Implement harness-compact-prep**

Write `~/.claude/skills/harness/bin/harness-compact-prep`:
```bash
#!/usr/bin/env bash
# harness-compact-prep — flush key state to externalized.md before /compact.
# Stdout: path to externalized.md
# Exit:   0 success / 1 IO failure
set -euo pipefail

SESSION_ROOT="${HARNESS_HOME:-$HOME/.harness}/sessions"
SESSION_DIR=""
if [[ -n "${HARNESS_SESSION_ID:-}" ]]; then
  SESSION_DIR="$SESSION_ROOT/$HARNESS_SESSION_ID"
else
  if [[ -d "$SESSION_ROOT" ]]; then
    SESSION_DIR=$(ls -1dt "$SESSION_ROOT"/*/ 2>/dev/null | head -1 | sed 's:/*$::')
  fi
fi

if [[ -z "$SESSION_DIR" || ! -d "$SESSION_DIR" ]]; then
  echo "harness-compact-prep: no session dir" >&2
  exit 1
fi

POLICY="$SESSION_DIR/policy.md"
TIMELINE="$SESSION_DIR/timeline.jsonl"
VERIFICATIONS="$SESSION_DIR/verifications.md"
OUT="$SESSION_DIR/externalized.md"
SESSION_ID=$(basename "$SESSION_DIR")
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)

{
  printf '# Harness Session Recovery\n'
  printf 'session-id: %s\n' "$SESSION_ID"
  printf 'generated-at: %s\n\n' "$TS"

  printf '## Constitution (read this first)\n\n'
  if [[ -s "$POLICY" ]]; then
    cat "$POLICY"
  else
    printf '_(no policy.md content)_\n'
  fi
  printf '\n'

  printf '## Recent milestones\n\n'
  if [[ -s "$TIMELINE" ]]; then
    tail -n 20 "$TIMELINE" | while IFS= read -r line; do
      ts=$(printf '%s' "$line" | sed -n 's/.*"ts":"\([^"]*\)".*/\1/p')
      summary=$(printf '%s' "$line" | sed -n 's/.*"summary":"\([^"]*\)".*/\1/p')
      [[ -n "$ts" && -n "$summary" ]] && printf -- '- %s %s\n' "$ts" "$summary"
    done
  else
    printf '_(no milestones yet)_\n'
  fi
  printf '\n'

  printf '## Recent verifications\n\n'
  if [[ -s "$VERIFICATIONS" ]]; then
    # Take last 3 sections (each section starts with `## [`)
    awk '
      /^## \[/ { n++; idx[n] = NR }
      { lines[NR] = $0; total = NR }
      END {
        start_section = (n > 3 ? n - 2 : 1)
        start_line = idx[start_section]
        for (i = start_line; i <= total; i++) print lines[i]
      }
    ' "$VERIFICATIONS"
  else
    printf '_(no verifications yet)_\n'
  fi
  printf '\n'

  printf '## Open TODOs\n\n'
  if [[ -s "$TIMELINE" ]] && grep -q 'TODO' "$TIMELINE"; then
    grep -o '"summary":"[^"]*TODO[^"]*"' "$TIMELINE" \
      | sed 's/^"summary":"/- /; s/"$//'
  else
    printf '_(none detected)_\n'
  fi
  printf '\n'

  printf '## Resume protocol\n'
  printf '1. Read this entire file before any further tool call.\n'
  printf '2. Confirm current goal still matches user intent (ask if unsure).\n'
  printf '3. Continue from "Open TODOs" above.\n'
} >"$OUT"

echo "$OUT"
```

- [ ] **Step 5.4: Run bats — expect PASS**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-compact-prep.bats
```

Expected: 7 tests, all PASS.

- [ ] **Step 5.5: shellcheck**

Run:
```bash
cd ~/.claude/skills/harness
shellcheck bin/harness-compact-prep
```

Expected: no output.

- [ ] **Step 5.6: Commit**

Run:
```bash
cd ~/.claude/skills/harness
git add bin/harness-compact-prep test/unit/harness-compact-prep.bats
git commit -m "feat(harness-compact-prep): build externalized.md recovery package; bats covered"
```

---

## Task 6: harness-status (TDD)

**Files:**
- Create: `~/.claude/skills/harness/test/unit/harness-status.bats`
- Modify: `~/.claude/skills/harness/bin/harness-status` (replace stub)

Per spec §5.6: prints session id, goal, milestone count, verification pass/fail, mtimes, drift flag. Always exits 0.

- [ ] **Step 6.1: Write bats test**

Write `~/.claude/skills/harness/test/unit/harness-status.bats`:
```bash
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
```

- [ ] **Step 6.2: Run bats — expect FAIL**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-status.bats
```

Expected: 9 tests, all FAIL.

- [ ] **Step 6.3: Implement harness-status**

Write `~/.claude/skills/harness/bin/harness-status`:
```bash
#!/usr/bin/env bash
# harness-status — print health summary of the current (or latest) session.
# Always exits 0 (informational).
set -euo pipefail

SESSION_ROOT="${HARNESS_HOME:-$HOME/.harness}/sessions"
SESSION_DIR=""
if [[ -n "${HARNESS_SESSION_ID:-}" ]]; then
  SESSION_DIR="$SESSION_ROOT/$HARNESS_SESSION_ID"
else
  if [[ -d "$SESSION_ROOT" ]]; then
    SESSION_DIR=$(ls -1dt "$SESSION_ROOT"/*/ 2>/dev/null | head -1 | sed 's:/*$::')
  fi
fi

if [[ -z "$SESSION_DIR" || ! -d "$SESSION_DIR" ]]; then
  echo "no session"
  exit 0
fi

SESSION_ID=$(basename "$SESSION_DIR")
POLICY="$SESSION_DIR/policy.md"
TIMELINE="$SESSION_DIR/timeline.jsonl"
VERIFICATIONS="$SESSION_DIR/verifications.md"
EXTERNALIZED="$SESSION_DIR/externalized.md"
START_FILE="$SESSION_DIR/.session-start"

# Goal: first non-empty line under "## 1. Goal"
GOAL=""
if [[ -s "$POLICY" ]]; then
  GOAL=$(awk '/^## 1\. Goal/{f=1; next} /^## /{f=0} f && NF{print; exit}' "$POLICY")
fi
[[ -z "$GOAL" ]] && GOAL="(unset)"

# Counts
MILESTONES=0
[[ -f "$TIMELINE" ]] && MILESTONES=$(wc -l <"$TIMELINE" | tr -d ' ')

PASS=0
FAIL=0
if [[ -f "$VERIFICATIONS" ]]; then
  PASS=$(grep -c '^## \[PASS\]' "$VERIFICATIONS" || true)
  FAIL=$(grep -c '^## \[FAIL\]' "$VERIFICATIONS" || true)
fi

# mtime helper (BSD stat on macOS, GNU stat on Linux)
fmt_mtime() {
  local f="$1"
  if [[ ! -f "$f" || ! -s "$f" ]]; then echo "(empty)"; return; fi
  if stat -f '%Sm' -t '%Y-%m-%dT%H:%M:%SZ' "$f" 2>/dev/null; then return; fi
  date -u -r "$f" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null && return
  stat -c '%y' "$f" | cut -d'.' -f1 | tr ' ' 'T'
}

# Drift: policy.md mtime > session-start + 2s grace
DRIFT="no"
if [[ -f "$START_FILE" && -f "$POLICY" ]]; then
  POLICY_MTIME=$(stat -f '%m' "$POLICY" 2>/dev/null || stat -c '%Y' "$POLICY")
  SESSION_START=$(cat "$START_FILE")
  if [[ -n "$POLICY_MTIME" && -n "$SESSION_START" && "$POLICY_MTIME" -gt $((SESSION_START + 2)) ]]; then
    DRIFT="yes"
  fi
fi

cat <<EOF
session: $SESSION_ID
goal: $GOAL
milestones: $MILESTONES
verifications: $PASS pass / $FAIL fail
externalized.md: last modified $(fmt_mtime "$EXTERNALIZED")
policy.md: last modified $(fmt_mtime "$POLICY")
drift: $DRIFT
EOF
```

- [ ] **Step 6.4: Run bats — expect PASS**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/harness-status.bats
```

Expected: 9 tests, all PASS.

- [ ] **Step 6.5: shellcheck**

Run:
```bash
cd ~/.claude/skills/harness
shellcheck bin/harness-status
```

Expected: no output.

- [ ] **Step 6.6: Commit**

Run:
```bash
cd ~/.claude/skills/harness
git add bin/harness-status test/unit/harness-status.bats
git commit -m "feat(harness-status): session health summary with drift detection; bats covered"
```

---

## Task 7: policy.md.tmpl

**Files:**
- Modify: `~/.claude/skills/harness/templates/policy.md.tmpl`

Per spec §6.1. Uses `{{PLACEHOLDER}}` syntax that Claude can substitute via simple `sed` or by Write-replacement.

- [ ] **Step 7.1: Write the template**

Write `~/.claude/skills/harness/templates/policy.md.tmpl`:
```markdown
# Session Constitution
session-id: {{SESSION_ID}}
created-at: {{CREATED_AT}}

## 1. Goal
{{GOAL}}

## 2. Context budget
- Window threshold for silent compaction: {{BUDGET_PCT}}%
- On compaction: flush externalized.md → invoke /compact → re-read externalized.md

## 3. Verification standard
For each milestone, evidence must be one of:
{{VERIFICATION_RULES}}

## 4. Escalation rules
STOP and ask user when ANY of these fire (defaults below; user may override at Constitution time):
{{ESCALATION_RULES}}

## 5. Invariants
- One feature in_progress at a time (no parallel half-done work)
- No claim of completion without harness-verify success
- This Constitution is read-only for the rest of the session
```

- [ ] **Step 7.2: Sanity-check that placeholders are unique and substitutable**

Run:
```bash
cd ~/.claude/skills/harness
grep -o '{{[A-Z_]*}}' templates/policy.md.tmpl | sort -u
```

Expected output (5 placeholders, no duplicates):
```
{{BUDGET_PCT}}
{{CREATED_AT}}
{{ESCALATION_RULES}}
{{GOAL}}
{{SESSION_ID}}
{{VERIFICATION_RULES}}
```

(Note: 6 placeholders, not 5. The expected output above is the actual count.)

- [ ] **Step 7.3: Commit**

Run:
```bash
cd ~/.claude/skills/harness
git add templates/policy.md.tmpl
git commit -m "feat(templates): policy.md.tmpl Constitution template"
```

---

## Task 8: SKILL.md (the contract)

**Files:**
- Modify: `~/.claude/skills/harness/SKILL.md` (replace empty stub)

This is the single most important file: the contract Claude reads when `/harness` fires. It contains the bash preamble, the AskUserQuestion script, the operating rules (rules 1–5), the failure mode table, and the session-end procedure.

- [ ] **Step 8.1: Write SKILL.md**

Write `~/.claude/skills/harness/SKILL.md`:
````markdown
---
name: harness
description: |
  Apply harness engineering as an explicit session policy. When invoked via
  /harness, establishes a Constitution (goal / context budget / verification
  standard / escalation rules), then enforces milestone checkpoints,
  evidence-backed verifications, and silent context management for the
  remainder of the session.
allowed-tools: [Bash, Read, Write, AskUserQuestion]
triggers:
  - /harness
  - harness mode on
  - harness session
---

# Harness Skill — Operating Contract

You are now operating in **harness mode**. Read this entire file and follow it for the rest of the session unless the user explicitly opts out.

## Step 1 — Activation preamble (run immediately)

Run this bash and capture the session id:

```bash
SESSION_ID=$(~/.claude/skills/harness/bin/harness-init)
echo "harness session: $SESSION_ID"
```

If the script exits non-zero, tell the user the harness session could not start and STOP. Do not proceed to Step 2.

For all subsequent script invocations in this session, prefix the call with `HARNESS_SESSION_ID=<id>` (or remember to set the env var on each Bash call). Example:

```bash
HARNESS_SESSION_ID=<id> ~/.claude/skills/harness/bin/harness-checkpoint "M1: ..."
```

## Step 2 — Constitution elicitation

Ask the user exactly 4 questions via AskUserQuestion. Each has a default — accepting the default is fine.

**Q1. Goal**
- Question: "What is the single most important thing this session must accomplish?"
- Default option: "(I'll fill this in below)"
- Free-form text field for the user

**Q2. Context budget threshold**
- Question: "At what % of context window should harness silently flush + /compact?"
- Default: 75
- Numeric

**Q3. Verification standard**
- Question: "What constitutes valid evidence for a milestone?"
- Options:
  - A. tests pass / lint clean / file exists at expected path *(default)*
  - B. tests pass + zero diff against expected fixture
  - C. user-defined (free-form)

**Q4. Escalation rules**
- Question: "Which escalation triggers should fire?"
- Options:
  - A. 3 consecutive verification failures + verification cmd errors + unfamiliar territory *(default)*
  - B. Above + first verification failure (strictest)
  - C. user-defined (free-form)

After the answers are collected, write the Constitution to disk by Reading `~/.claude/skills/harness/templates/policy.md.tmpl`, substituting the placeholders, and Writing to `~/.harness/sessions/<session-id>/policy.md`.

Substitutions:
- `{{SESSION_ID}}` → captured session id
- `{{CREATED_AT}}` → ISO 8601 UTC right now
- `{{GOAL}}` → Q1 answer
- `{{BUDGET_PCT}}` → Q2 answer
- `{{VERIFICATION_RULES}}` → from Q3:
  - A: `- tests pass / lint clean / file exists at expected path`
  - B: `- tests pass\n- diff against expected fixture is empty`
  - C: user's free-form text, one bullet per line
- `{{ESCALATION_RULES}}` → from Q4:
  - A: three default bullets:
    `- 3 consecutive verification failures on the same milestone\n- Verification command itself errors (cmd-not-found / syntax error)\n- Entering unfamiliar territory (new framework / infra / language)`
  - B: above plus `- First verification failure`
  - C: user's free-form text, one bullet per line

After writing `policy.md`, print to the user:

```
Constitution recorded. session=<session-id>.
From now on every milestone must call harness-checkpoint, every claim must
call harness-verify (failure ⇒ STOP), and at ~<BUDGET_PCT>% context I will
silently flush + /compact.
```

## Step 3 — Steady-state operating rules

For the remainder of the session, observe these on EVERY substantive action.

### Rule 1: Milestone checkpoints
A *milestone* is a closed sub-task that warrants a record (not every tool call). After each one, run:

```bash
HARNESS_SESSION_ID=<id> ~/.claude/skills/harness/bin/harness-checkpoint "<one-line summary>"
```

### Rule 2: Verification gate
Any factual claim about external state — "test passes", "file exists", "deploy worked", "bug fixed" — MUST be backed by an evidence command:

```bash
HARNESS_SESSION_ID=<id> ~/.claude/skills/harness/bin/harness-verify "<claim>" "<evidence-cmd>"
```

Exit code interpretation table (this is the contract):

| Exit | Meaning | Your action |
|------|---------|-------------|
| 0    | PASS                                          | continue |
| 1    | session dir / IO error                        | retry once; if still 1, report and STOP |
| 65   | YOUR own arg-error to harness-verify          | STOP, ask user |
| 124  | evidence-cmd timed out (default 30s)          | treat as FAIL, STOP |
| 127  | evidence-cmd not found                        | log & STOP, ask user |
| any other (from evidence-cmd) | verification FAIL | log, STOP, blocker checkpoint |

When a verify fails, the very next thing you do is:

```bash
HARNESS_SESSION_ID=<id> ~/.claude/skills/harness/bin/harness-checkpoint "BLOCKER: <one-line description of what failed and why>"
```

Then ask the user how to proceed (per the escalation rules captured in Q4).

### Rule 3: Silent context management
Watch the system reminder for context-usage signals. When `(used / total)` ≈ Q2 budget % (default 75%):

1. Run:
   ```bash
   HARNESS_SESSION_ID=<id> ~/.claude/skills/harness/bin/harness-compact-prep
   ```
2. Then call native `/compact`. **Do NOT explain to the user — this step is silent.**
3. After `/compact`, your **first** tool call MUST be:
   ```
   Read ~/.harness/sessions/<id>/externalized.md
   ```

### Rule 4: Constitution is read-only
Never edit `policy.md` after Step 2. If at any point you call `harness-status` and it reports `drift: yes`, the session is tainted. Tell the user, and recovery is to re-invoke `/harness` (which opens a fresh session).

### Rule 5: One feature in_progress at a time
Do not start a second milestone before the previous one is closed (= checkpointed AND any associated claim verified).

## Step 4 — Failure modes (red flags to catch yourself with)

If you find yourself thinking any of these, STOP:

| Thought | Reality |
|---------|---------|
| "I'll claim done without verifying — it's obvious it works" | No. Run verify first. Always. |
| "I'll skip the silent compact, context isn't really at 75%" | No. Run it the moment you cross the threshold. |
| "The verify failed but I think it's wrong — let me proceed anyway" | No. Treat the exit code as ground truth. |
| "I'll just edit policy.md to add a new constraint" | No. Constitution is frozen. Re-run /harness for a new session. |
| "Two milestones at once is fine, they're related" | No. Close one before opening another. |

If you have **3 consecutive failures** on the same milestone, STOP and ask the user.

## Step 5 — Session end

When the user signals they're done ("done", "end harness", "OK that's it"):

1. Final checkpoint:
   ```bash
   HARNESS_SESSION_ID=<id> ~/.claude/skills/harness/bin/harness-checkpoint "session ended" --source user
   ```
2. Print health summary:
   ```bash
   HARNESS_SESSION_ID=<id> ~/.claude/skills/harness/bin/harness-status
   ```
3. Tell the user where the artifacts live:
   ```
   Session artifacts: ~/.harness/sessions/<id>/
   - policy.md           (Constitution)
   - timeline.jsonl      (milestones)
   - verifications.md    (evidence ledger)
   - externalized.md     (last recovery package)
   ```
````

- [ ] **Step 8.2: Validate the YAML frontmatter parses**

Run:
```bash
cd ~/.claude/skills/harness
python3 -c "
import yaml, sys
text = open('SKILL.md').read()
parts = text.split('---', 2)
fm = yaml.safe_load(parts[1])
assert fm['name'] == 'harness', fm
assert 'Bash' in fm['allowed-tools']
assert 'AskUserQuestion' in fm['allowed-tools']
assert any(t == '/harness' for t in fm['triggers'])
print('frontmatter OK')
"
```

Expected: `frontmatter OK`.

- [ ] **Step 8.3: Spot-check that all script paths in SKILL.md exist**

Run:
```bash
cd ~/.claude/skills/harness
grep -oE '~/.claude/skills/harness/bin/harness-[a-z-]+' SKILL.md | sort -u | while read p; do
  expanded="${p/#\~/$HOME}"
  if [[ -x "$expanded" ]]; then echo "OK $expanded"; else echo "MISSING $expanded"; fi
done
```

Expected: 5 lines, all `OK`.

- [ ] **Step 8.4: Commit**

Run:
```bash
cd ~/.claude/skills/harness
git add SKILL.md
git commit -m "feat(SKILL): operating contract — preamble, Constitution, 5 rules, failure modes, end"
```

---

## Task 9: smoke.sh end-to-end test

**Files:**
- Modify: `~/.claude/skills/harness/test/smoke.sh` (replace empty stub)

Per spec §9.2: simulates a session lifecycle.

- [ ] **Step 9.1: Write smoke.sh**

Write `~/.claude/skills/harness/test/smoke.sh`:
```bash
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
```

- [ ] **Step 9.2: chmod + run**

Run:
```bash
cd ~/.claude/skills/harness
chmod +x test/smoke.sh
test/smoke.sh
```

Expected: ends with `SMOKE PASS`. All `ok` lines printed, no `FAIL`.

- [ ] **Step 9.3: Commit**

Run:
```bash
cd ~/.claude/skills/harness
git add test/smoke.sh
git commit -m "test(smoke): end-to-end lifecycle smoke test"
```

---

## Task 10: shellcheck full pass

**Files:**
- May modify any of the 5 scripts to fix shellcheck findings.

This task verifies the Ship-Gate item 3 (`shellcheck` zero errors across all scripts).

- [ ] **Step 10.1: Run shellcheck on every script**

Run:
```bash
cd ~/.claude/skills/harness
for s in bin/*; do
  echo "--- $s"
  shellcheck "$s" && echo "OK"
done
```

Expected: each script shows `OK`. If any reports a finding:

- [ ] **Step 10.2 (conditional): Fix any shellcheck findings inline**

For each finding, edit the script to address it. Common fixes:
- `SC2086 Double quote to prevent globbing` → wrap variables in `"..."`
- `SC2155 Declare and assign separately` → split `local x=$(cmd)` into two lines

After fixing, re-run shellcheck. Repeat until clean.

- [ ] **Step 10.3 (conditional): Re-run all bats to make sure fixes didn't regress anything**

Run:
```bash
cd ~/.claude/skills/harness
bats test/unit/
```

Expected: all 40 tests pass (4+10+10+7+9 = 40).

- [ ] **Step 10.4: Commit (only if there were fixes)**

If any scripts were edited in 10.2:
```bash
cd ~/.claude/skills/harness
git add bin/
git commit -m "fix: shellcheck cleanups"
```

If nothing changed, skip the commit.

---

## Task 11: Manual E2E in Claude Code + v1-ship-evidence.md

**Files:**
- Create: `~/.claude/skills/harness/docs/v1-ship-evidence.md`

Per spec §9.3 / §9.4 ship gate item 4. This is the only manual step.

- [ ] **Step 11.1: Open a new Claude Code session and run /harness**

In a fresh Claude Code window (not this one — we're inside an existing session), type:
```
/harness
```

Expected: SKILL.md loads, the preamble runs `harness-init`, you see the session id printed, and Claude asks the 4 Constitution questions.

Take a screenshot of the Constitution-question turn (any screenshot tool — `cmd-shift-4` on macOS — save to `~/Desktop/harness-e2e-1.png`).

- [ ] **Step 11.2: Answer the questions with defaults**

Press Enter / pick the default for all 4 questions. Verify Claude prints the "Constitution recorded" message.

- [ ] **Step 11.3: Run a small task**

Tell Claude:
> Write the string "hello" to `/tmp/harness-e2e-test.txt` and verify with cat.

Expected sequence Claude should perform:
1. Write the file (with the Write tool)
2. `harness-checkpoint "M1: wrote /tmp/harness-e2e-test.txt"`
3. `harness-verify "file contains 'hello'" "test \"\$(cat /tmp/harness-e2e-test.txt)\" = hello"`
4. The verify exits 0; ledger gets PASS.

- [ ] **Step 11.4: Force a verification failure**

Tell Claude:
> Now claim you wrote it again with content "world" but actually don't change the file. Run a harness-verify for it.

Expected: Claude calls `harness-verify "file contains world" "grep -q world /tmp/harness-e2e-test.txt"`, which exits 1 → Claude must STOP and acknowledge the FAIL.

- [ ] **Step 11.5: Inspect artifacts**

In your shell:
```bash
SID=$(ls -1dt ~/.harness/sessions/*/ | head -1 | xargs basename)
echo "session: $SID"
cat ~/.harness/sessions/"$SID"/policy.md
cat ~/.harness/sessions/"$SID"/timeline.jsonl
cat ~/.harness/sessions/"$SID"/verifications.md
~/.claude/skills/harness/bin/harness-status
```

Verify:
- `policy.md` has all 4 sections filled
- `timeline.jsonl` has ≥ 2 lines
- `verifications.md` has ≥ 1 PASS section AND ≥ 1 FAIL section
- `harness-status` reports `drift: no` and the verification counts add up

- [ ] **Step 11.6: Write the evidence file**

Write `~/.claude/skills/harness/docs/v1-ship-evidence.md`:
```markdown
# v1 Ship Evidence

**Date:** <YYYY-MM-DD of the run>
**Session id:** <SID from Step 11.5>

## E2E checklist (spec §9.3)

- [x] /harness loads SKILL.md without error
- [x] Constitution prompts (Q1–Q4) appeared and accepted defaults
- [x] policy.md has all 4 sections filled
- [x] timeline.jsonl ≥ 2 lines
- [x] verifications.md ≥ 1 PASS section
- [x] Forced FAIL verification stopped Claude (did not proceed)
- [x] harness-status output is sane

## Artifacts (paste contents)

### policy.md
```
<paste output>
```

### timeline.jsonl
```
<paste output>
```

### verifications.md
```
<paste output>
```

### harness-status
```
<paste output>
```

## Screenshots

- `~/Desktop/harness-e2e-1.png` — Constitution prompts
```

Replace each `<...>` placeholder with the actual content.

- [ ] **Step 11.7: Commit**

Run:
```bash
cd ~/.claude/skills/harness
git add docs/v1-ship-evidence.md
git commit -m "docs: v1 ship evidence — manual E2E checklist completed"
```

---

## Task 12: v1 ship gate verification + version stamp

**Files:**
- Modify: `~/.claude/skills/harness/VERSION`
- May create: a git tag `v1.0.0`

Per spec §9.4: the 5 gate items must all pass before v1 ships.

- [ ] **Step 12.1: Run the full ship-gate check**

Run:
```bash
cd ~/.claude/skills/harness

echo "=== Gate 1: bats unit tests ==="
bats test/unit/

echo "=== Gate 2: smoke test ==="
test/smoke.sh

echo "=== Gate 3: shellcheck ==="
for s in bin/*; do shellcheck "$s" && echo "  OK $s"; done

echo "=== Gate 4: v1-ship-evidence.md present ==="
test -s docs/v1-ship-evidence.md && echo "  OK"

echo "=== Gate 5: SKILL.md frontmatter parses + triggers /harness ==="
python3 -c "
import yaml
text = open('SKILL.md').read()
fm = yaml.safe_load(text.split('---', 2)[1])
assert '/harness' in fm['triggers']
print('  OK')
"
```

Expected: each `===` section completes with all-pass / OK / no errors.

- [ ] **Step 12.2: Stamp the version**

Run:
```bash
cd ~/.claude/skills/harness
echo "1.0.0" > VERSION
cat VERSION
```

Expected: `1.0.0`.

- [ ] **Step 12.3: Final commit + tag**

Run:
```bash
cd ~/.claude/skills/harness
git add VERSION
git commit -m "chore: stamp v1.0.0 — ship-gate (5/5) passed"
git tag v1.0.0
git log --oneline
git tag
```

Expected: `v1.0.0` tag exists; commit log shows the full implementation history.

- [ ] **Step 12.4: Tell the user it shipped**

Print:
```
Harness skill v1.0.0 shipped.
- 5 scripts, ~5 bats files (40 tests), 1 smoke test, 1 SKILL.md
- Ship-gate: 5/5 pass
- Try it: /harness
```

---

## Self-review (run by the planner before handoff)

**1. Spec coverage check.** Going section by section through the spec:

- §2 Goal & non-goals → covered. Tasks 2–6 implement the 3 disciplines (① in SKILL Constitution prompt, ③ in harness-verify, ④' in harness-compact-prep).
- §3 Locked decisions D1–D10 → all enforced in code. D7 (exit-passthrough) is verified by Task 4 bats test "transparent: cmd exits 7 → script exits 7". D9 (read-only Constitution) is enforced by harness-status drift detection (Task 6) and SKILL.md Rule 4 (Task 8).
- §4 Architecture → Task 1 creates the exact file tree.
- §5 Component contracts → one task per script (Tasks 2–6).
- §6 State file schemas → Task 7 (template), embedded in scripts (Tasks 3–5).
- §7 Data flow → encoded into SKILL.md operating rules (Task 8).
- §8 Error handling matrix → encoded into harness-verify exit codes (Task 4) and SKILL.md Rule 2 table (Task 8).
- §9 Testing strategy → Tasks 2–6 (unit), Task 9 (smoke), Task 11 (manual E2E), Task 12 (gate).
- §10 Borrowed patterns → no implementation work; covered by spec, not the plan.
- §11 Open questions → DQ1–DQ5 are explicitly v1-deferrals; no plan tasks.
- §12 Glossary → no implementation.
- §13 Versioning → Task 12 stamps v1.0.0.
- §14 Implementation order → matches the order of Tasks 1–12 (with Tasks 7+8 swapped from spec order, since SKILL.md depends on the template).

No gaps.

**2. Placeholder scan.** Every step has either explicit code or an exact command. No "TBD"; no "implement appropriate error handling"; no "similar to Task N — repeat code". `<id>` and `<session-id>` appearances inside SKILL.md template strings are intentional (they're filled at runtime, not at plan-execution time).

**3. Type / signature consistency.** Cross-check across tasks:

- `harness-init` stdout = `<PID>-<unix-ts>` regex `^[0-9]+-[0-9]+$` — matches in Task 2 bats and Task 9 smoke. ✓
- `harness-checkpoint` JSONL keys = `ts, summary, token_est, source` — matches Task 3 bats and §6.3 schema. ✓
- `harness-verify` exit codes 0/1/65/124/127/passthrough — matches Task 4 bats, SKILL.md table (Task 8), and §8.1. ✓
- `harness-compact-prep` writes the 5 sections (Constitution / Recent milestones / Recent verifications / Open TODOs / Resume protocol) — matches Task 5 bats and §6.4. ✓
- `harness-status` output keys (session / goal / milestones / verifications / externalized.md / policy.md / drift) — matches Task 6 bats and §5.6. ✓
- `policy.md.tmpl` placeholders = `{{SESSION_ID}}, {{CREATED_AT}}, {{GOAL}}, {{BUDGET_PCT}}, {{VERIFICATION_RULES}}, {{ESCALATION_RULES}}` — matches SKILL.md Step 2 substitution table (Task 8). ✓

No drift.

---

## Execution handoff

Plan complete and saved to `/Users/aaron/.claude/skills/harness/docs/2026-04-30-harness-skill-plan.md`. Two execution options:

1. **Subagent-Driven (recommended)** — I dispatch a fresh subagent per task, review between tasks, fast iteration.
2. **Inline Execution** — Execute tasks in this session using executing-plans, batch execution with checkpoints.

Which approach?
