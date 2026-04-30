# Harness Skill — Design Spec

- **Date:** 2026-04-30
- **Status:** APPROVED for implementation (pending user spec review)
- **Skill name:** `harness`
- **Trigger:** `/harness`
- **Form factor:** Claude Code skill = SKILL.md + bash scripts + per-session state directory

---

## 1. Background

The user wants to apply *harness engineering* principles to their Claude Code sessions. "Harness engineering" here means the discipline of building reliable execution scaffolding around LLM agents — context engineering, verification loops, externalized state, session lifecycle. Source material:

- Anthropic — *Effective harnesses for long-running agents*; *Effective context engineering for AI agents*
- Cognition — *Don't Build Multi-Agents*; *SWE-1.5*
- AddyOsmani.com — *Agent Harness Engineering*
- Augment Code — *Harness Engineering for AI Coding Agents*
- 12-factor-agents (methodology)
- Stanford `meta-harness`; `aiming-lab/AutoHarness`; `walkinglabs/learn-harness-engineering`

The user's NotebookLM `Domain Landscape: Harness Engineering for AI Coding Agents (2026)` (id `7b9b1b8f-b788-4721-b806-ce8b6b60b7fd`) collects 36 sources covering this space.

---

## 2. Goal & non-goals

### Goal

Ship a Claude Code skill that, when invoked via `/harness`, establishes a session-scoped Constitution and enforces three disciplines for the rest of the session:

1. **① Session Policy declaration** — explicit goal, context budget, verification standard, escalation rules
2. **③ Verification Loop strict gate** — every factual claim must be backed by an evidence command; failed evidence STOPs progression
3. **④' Silent context budget management** — externalize state at every milestone; at ~75% context, silently flush + invoke `/compact`

### Non-goals (v1)

- Not automatic invocation. v1 only triggers via explicit `/harness`.
- Not auto-detection of "harness-worthy" tasks (Q2 deferred to v1.x).
- Not multi-agent orchestration policy.
- Not progressive disclosure enforcement (item ⑤ from brainstorm).
- Not skill auditor / skill creator (separate skill).
- Not LLM-judge quality scoring of harness adherence (v1.1).
- Not `PreCompact` / `PreToolUse` hooks (v1.1+).
- Not cross-session continuity beyond reading `externalized.md`.
- Not tamper-proofing the verification ledger.

---

## 3. Locked decisions (from the brainstorm)

| # | Decision | Source |
|---|---|---|
| D1 | Trigger model = explicit `/harness`. Ambient/auto modes deferred. | Q2 = C |
| D2 | v1 features = ① + ③ + ④' (gstack-style externalization + native `/compact`) | Q3 |
| D3 | Implementation form = bash scripts + state files (Approach B) | Approach |
| D4 | Borrow patterns, do not fork. Total ~5 scripts, ~400 LoC. | Approach |
| D5 | Primary template source = `walkinglabs/learn-harness-engineering`; SKILL form = superpowers; bash style = gstack; "Constitution" framing = AutoHarness | Sources Q |
| D6 | Constitution prompts have sane defaults — Enter to accept | Q4-a |
| D7 | `harness-verify` exit code passes through evidence-cmd's exit; failed evidence MUST cause STOP | Q4-b |
| D8 | Session id = `<PID>-<unix-ts>`; supports concurrent windows | Architecture |
| D9 | `policy.md` is read-only after Constitution phase. Re-running `/harness` opens a new session. | Invariant |
| D10 | `timeline.jsonl`, `verifications.md` are append-only. `externalized.md` is overwritten. | Invariant |

---

## 4. Architecture

### 4.1 Skill filesystem

```
~/.claude/skills/harness/
├── SKILL.md
├── bin/
│   ├── harness-init
│   ├── harness-checkpoint
│   ├── harness-verify
│   ├── harness-compact-prep
│   └── harness-status
├── templates/
│   └── policy.md.tmpl
├── test/
│   ├── unit/
│   │   ├── harness-init.bats
│   │   ├── harness-checkpoint.bats
│   │   ├── harness-verify.bats
│   │   ├── harness-compact-prep.bats
│   │   └── harness-status.bats
│   └── smoke.sh
├── docs/
│   ├── 2026-04-30-harness-skill-design.md   # this spec
│   └── v1-ship-evidence.md                  # filled at ship time
└── SHIPPED_VERSION
```

### 4.2 Per-session state directory

```
~/.harness/sessions/<session-id>/
├── policy.md          # ① Constitution
├── timeline.jsonl     # append-only milestones
├── verifications.md   # append-only evidence ledger
└── externalized.md    # overwritten compact recovery package
```

`session-id = "<PID>-<unix_timestamp>"`

---

## 5. Component contracts

### 5.1 SKILL.md

YAML frontmatter:

```yaml
---
name: harness
description: |
  Apply harness engineering as an explicit session policy. When invoked via
  /harness, establishes a Constitution (goal / context budget / verification
  standard / escalation rules), then enforces milestone checkpoints, evidence-
  backed verifications, and silent context management for the remainder of
  the session.
allowed-tools: [Bash, Read, Write, AskUserQuestion]
triggers: [/harness, harness mode on, harness session]
---
```

Body sections (~300 lines):

1. **Activation preamble** — bash block runs `harness-init`, exports `HARNESS_SESSION_ID`, prints session id
2. **Constitution elicitation** — 4 `AskUserQuestion` calls each with default; writes `policy.md`
3. **Steady-state operating rules** — the contract Claude follows for the remainder of the session (see §7 data flow)
4. **Failure modes & escalation** — exit-code interpretation table (see §8)
5. **Session end** — final `harness-checkpoint`, summary printout, point user to externalized.md

### 5.2 `bin/harness-init`

| | |
|---|---|
| Inputs | none |
| Side effects | creates `~/.harness/sessions/<id>/` and 4 empty files |
| Stdout | `<session-id>` |
| Stderr | errors only |
| Exit codes | 0 success / 1 IO failure |

### 5.3 `bin/harness-checkpoint`

| | |
|---|---|
| Inputs | `<summary>` `[--token-est N]` `[--source claude\|user\|system]` |
| Reads | `$HARNESS_SESSION_ID` |
| Side effects | append one JSONL line to `timeline.jsonl` |
| Line format | `{"ts":"<ISO-8601>","summary":"<text>","token_est":<int\|null>,"source":"<claude\|user\|system>"}` |
| Exit codes | 0 / 1 session dir not found / 2 malformed args |

### 5.4 `bin/harness-verify`

| | |
|---|---|
| Inputs | `<claim>` `<evidence-cmd>` |
| Reads | `$HARNESS_SESSION_ID` |
| Behavior | (1) **first** validate args; if invalid exit `65` immediately without running cmd; (2) `timeout 30s bash -c "<evidence-cmd>"` capturing stdout/stderr/exit; (3) append markdown section to `verifications.md`; (4) **exit with same code as evidence-cmd** |
| Markdown section | see §6.2 |
| Special exits | `124` timeout (treat as fail), `127` cmd-not-found (treat as fail), `65` malformed args **to this script itself** (EX_DATAERR per `sysexits.h`, deliberately outside the 0..127 range that evidence-cmd's own exit codes typically occupy) |

### 5.5 `bin/harness-compact-prep`

| | |
|---|---|
| Inputs | none |
| Reads | `$HARNESS_SESSION_ID`, `policy.md`, last 20 lines of `timeline.jsonl`, last 3 sections of `verifications.md` |
| Side effects | overwrite `externalized.md` |
| Stdout | path to `externalized.md` |
| Exit codes | 0 / 1 IO failure |

### 5.6 `bin/harness-status`

| | |
|---|---|
| Inputs | none |
| Reads | `$HARNESS_SESSION_ID` (fallback: latest session dir) |
| Stdout | session id; goal (first non-empty line under `## 1. Goal` in `policy.md`); milestone count; verification pass/fail counts; mtime of `externalized.md` and `policy.md`; `drift: yes\|no` (yes when `policy.md` mtime > session start ts) |
| Exit codes | 0 always |

---

## 6. State file schemas

### 6.1 `policy.md` template (Constitution)

```markdown
# Session Constitution
session-id: <id>
created-at: <iso8601>

## 1. Goal
<one paragraph: what this session must achieve>

## 2. Context budget
- Window threshold for silent compaction: <N>%   (default: 75)
- On compaction: flush externalized.md → invoke /compact → re-read externalized.md

## 3. Verification standard
For each milestone, evidence must be one of:
- <e.g., test command exits 0>
- <e.g., file exists with expected content>
- <e.g., HTTP response 200 from <url>>
default: tests pass / lint clean / file exists at expected path

## 4. Escalation rules
STOP and ask user when ANY of these fire (defaults below; user may override at Constitution time):
- 3 consecutive verification failures on the same milestone
- Verification command itself errors (cmd-not-found / syntax error)
- Entering unfamiliar territory (new framework / infra / language)

## 5. Invariants
- One feature in_progress at a time (no parallel half-done work)
- No claim of completion without harness-verify success
- This Constitution is read-only for the rest of the session
```

(Sections borrowed from learn-harness-engineering's `claude-progress.md` and `AGENTS.md`.)

### 6.2 `verifications.md` section format

```markdown
## [PASS|FAIL] <claim>
- ts: <ISO-8601>
- cmd: `<evidence-cmd>`
- exit: <code>
- stdout (first 500 chars):

  ```
  <output>
  ```
```

### 6.3 `timeline.jsonl` line format

```json
{"ts":"2026-04-30T10:15:30Z","summary":"<text>","token_est":12345,"source":"claude"}
```

One line per milestone. `token_est` is Claude's self-estimate from system reminder; `null` if unknown.

### 6.4 `externalized.md` format (overwritten each compact)

```markdown
# Harness Session Recovery
session-id: <id>
generated-at: <iso8601>

## Constitution (read this first)
<verbatim copy of policy.md>

## Recent milestones
<last 20 timeline entries, formatted as bulleted list with ts + summary>

## Recent verifications
<last 3 verifications.md sections, verbatim>

## Open TODOs
<grep "TODO" from timeline summaries — naive but enough for v1>

## Resume protocol
1. Read this entire file before any further tool call.
2. Confirm current goal still matches user intent (ask if unsure).
3. Continue from "Open TODOs" above.
```

---

## 7. Data flow (one session lifecycle)

```
T0  user: /harness
T1  SKILL.md loads → preamble: SESSION_ID=$(bin/harness-init); export HARNESS_SESSION_ID
T2  4× AskUserQuestion (defaults available) → policy.md written, frozen
T3  Skill prints: "Constitution recorded. session=<id>. Operating rules now in effect."
T4..Tn  steady state — Claude follows rules:
        per milestone   → bin/harness-checkpoint "<summary>"
        per claim       → bin/harness-verify "<claim>" "<evidence-cmd>"
                          ↳ failure ⇒ STOP, log blocker checkpoint, ask user
        per ~75% ctx    → bin/harness-compact-prep
                          → silent /compact
                          → first action after: Read externalized.md
Tn+1 user: "done" / "end harness" → final harness-checkpoint, session summary
```

**Invariants** (re-stated):

- I1. `policy.md` is **read-only** after T2.
- I2. `timeline.jsonl` and `verifications.md` are **append-only**.
- I3. `externalized.md` is **overwritten** each compact-prep — no history needed.
- I4. Every claim Claude makes about external state must have a `harness-verify` entry.
- I5. After `/compact`, Claude's first tool call must be `Read externalized.md`.

---

## 8. Error handling

### 8.1 Unified exit-code semantics

| Exit | Meaning | Claude action |
|---|---|---|
| 0 | success | continue |
| 1 | transient IO (disk full / dir missing) | retry once; if still 1, report and STOP |
| 2 | config / args error from non-`harness-verify` script | STOP, ask user |
| 65 | `harness-verify` own arg error (EX_DATAERR) | STOP, ask user — distinct from any evidence-cmd exit |
| 124 | command timeout (30s) | treat as verification fail, STOP |
| 127 | command not found | log to verifications.md, STOP |
| any other (from evidence-cmd) | verification fail | log, STOP, blocker checkpoint |

### 8.2 Specific scenarios

- **`harness-init` IO fail** → clean any half-state directory, abort skill, tell user
- **`$HARNESS_SESSION_ID` missing** (subshell / new tmux) → fall back to most recent dir under `~/.harness/sessions/`, stderr warning `"session env lost, using <id>"`
- **`policy.md` mtime drift** (someone edited it) → `harness-status` reports `POLICY MUTATED at <ts>`; the current session is considered tainted. Claude tells the user, and recovery is to re-invoke `/harness` (which opens a fresh session via `harness-init`). Per D9, in-place mutation is never accepted.
- **Disk full** → all appends return 1; report to user, do NOT proceed silently
- **`/compact` fails after compact-prep** → `externalized.md` remains; Claude can manually `Read` it
- **Multiple windows simultaneous** → `<PID>-<ts>` collisions are vanishingly unlikely; no extra mutex
- **Malformed JSONL line in timeline** (post-crash partial write) → readers `grep -v` malformed lines and continue

### 8.3 Out of v1

- No tamper-proofing of `verifications.md` (chmod / fs hashing)
- No JSONL crash transaction log
- No retry policy beyond "retry once"

---

## 9. Testing strategy

### 9.1 Layer 1 — Unit (bats, ~30s)

One `.bats` file per script. Cover happy path + every documented exit code.

### 9.2 Layer 2 — Smoke (`test/smoke.sh`, ~10s)

```
init
  → write fake policy.md
  → 3× checkpoint
  → 2× verify (1 PASS, 1 FAIL)
  → compact-prep
  → assert externalized.md contains policy header + last 3 verifications
  → cleanup
```

Exit 1 on any assertion failure.

### 9.3 Layer 3 — Manual E2E in Claude Code (~5 min, documented in `docs/v1-ship-evidence.md`)

1. New Claude Code session → `/harness`
2. Complete a small task: e.g., "write 'hello' to `/tmp/foo.txt` and verify with cat"
3. Checklist:
   - [ ] `policy.md` has all 4 sections filled
   - [ ] `timeline.jsonl` ≥ 2 lines
   - [ ] `verifications.md` ≥ 1 section
   - [ ] Force one verification fail; confirm Claude stopped (didn't continue)
   - [ ] `harness-status` prints sane output

### 9.4 v1 ship gate (5/5 must pass)

1. ✅ All bats unit tests pass
2. ✅ `smoke.sh` exits 0
3. ✅ `shellcheck` on all 5 scripts has zero errors
4. ✅ One full Claude Code E2E logged to `docs/v1-ship-evidence.md`
5. ✅ `/harness` loads without error and reaches Constitution prompts

### 9.5 Out of v1 testing

- LLM-judge quality eval ("is the harness skill making Claude better")
- Control-group compare (sessions with vs. without `/harness`)
- Concurrent-session stress

---

## 10. Borrowed patterns (with attribution)

| Source | License | Borrowed |
|---|---|---|
| `walkinglabs/learn-harness-engineering` (templates) | not verified — borrowing structure & field names only | `policy.md` sections; status enum (`not_started / in_progress / blocked / passing`); single-feature-in-progress invariant; `externalized.md` mimicking `session-handoff.md` |
| `aiming-lab/AutoHarness` | MIT | "Constitution" naming and read-only invariant; future tier framing for v1.1 / v2 |
| superpowers (`writing-skills`, `verification-before-completion`, `writing-plans`) | Apache 2.0 | YAML frontmatter format; evidence-before-claim philosophy; plan/policy structure |
| gstack (`bin/gstack-timeline-log`, `~/.gstack/sessions/`) | MIT | bash script style; append-only JSONL; per-session directory layout |
| Anthropic engineering blog | n/a | conceptual framing of session policy + verification + context budget |
| Stanford `meta-harness` | MIT | (intentionally not borrowed — different problem domain) |

No code is copied. Patterns and field names only.

---

## 11. Open questions / deferred decisions

- **DQ1.** How does Claude detect "context ≈ 75%"? v1 = Claude's self-estimate of `(used / total)` where `total` is the session's max context window, derived from system reminder signals. Not authoritative; close-enough for triggering. Switch to a token-counter API if Anthropic ships one.
- **DQ2.** Should `harness-verify` accept multiple alternative evidence commands (logical OR)? v1 = no, single command. Reconsider after dogfood.
- **DQ3.** Can the user amend Constitution mid-session? v1 = no, must re-run `/harness`. Reconsider after dogfood.
- **DQ4.** Should `externalized.md` include a NotebookLM URL for "more context"? v1 = no.
- **DQ5.** What counts as a "milestone"? v1 = Claude's judgment, with the heuristic "any closed sub-task that warrants a checkpoint entry". Not every tool call.

---

## 12. Glossary

- **Harness** — execution scaffolding around an LLM that manages context, tools, verification, lifecycle. (Anthropic)
- **Constitution** — the read-only Session Policy file (`policy.md`) that anchors every subsequent step. (term per AutoHarness)
- **Milestone** — a closed sub-task warranting a checkpoint entry. Coarse-grained.
- **Evidence** — an executable command whose exit code substantiates a factual claim.
- **Externalization** — writing important state to disk so it survives `/compact`. (term per gstack)
- **Drift** — post-init mutation of the Constitution. Surfaced by `harness-status`.

---

## 13. Versioning roadmap

- **v1.0** — this spec. Ships when 5/5 gate items pass.
- **v1.1** — add `evaluator-rubric.md` (6-dim quality scoring at session end, pattern from learn-harness-engineering); cross-session `harness-restore <id>`.
- **v2.0** — add `PreCompact` hook + auto-detect triggers (Q2 option B); drops "explicit only" constraint.

---

## 14. Implementation order (preview for `writing-plans`)

This is a preview — full plan goes in `writing-plans` skill output.

1. Skeleton: dirs + empty files
2. `harness-init` (smallest, foundational)
3. `harness-checkpoint` (depends on init)
4. `harness-verify` (depends on checkpoint)
5. `harness-compact-prep` (depends on all above)
6. `harness-status` (independent)
7. `templates/policy.md.tmpl`
8. `SKILL.md` (ties everything together)
9. Unit tests (per-script `.bats`)
10. `smoke.sh`
11. Manual E2E + write `v1-ship-evidence.md`
12. `shellcheck` pass
13. v1 ship-gate review
