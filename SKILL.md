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

**Then lock the Constitution** by recording the timestamp:

```bash
date +%s > ~/.harness/sessions/$SESSION_ID/.session-start
```

This `.session-start` file is what `harness-status` uses to detect drift. Writing it AFTER `policy.md` ensures the natural delay between init and Constitution write doesn't get falsely flagged.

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
