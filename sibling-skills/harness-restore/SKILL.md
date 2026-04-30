---
name: harness-restore
description: |
  Resume a previous /harness session by forking. Copies the old Constitution
  verbatim, generates a fresh recovery package as starter context, and starts
  a new session that references the old. Per v1.0.1 D9 invariant, the
  Constitution stays read-only — to change Goal/Budget/Verification/Escalation,
  run /harness for a fresh session instead.
allowed-tools: [Bash, Read, Glob, AskUserQuestion]
triggers:
  - /harness-restore
  - resume harness session
  - restore harness from
---

# Harness Restore — Fork from a Previous Session

You are operating in **harness-restore mode**. This skill reuses an existing
v1.0.1 `/harness` session by forking a new one from it. All v1.0.1 contracts
(Constitution / Verification / silent compaction) apply unchanged to the new
session.

## Pre-condition guard

If the env var `HARNESS_SESSION_ID` is already set in this Claude Code window,
this session has already had `/harness` invoked. Restore must run in a fresh
window. Tell the user:

> "This session already has Constitution set. Restore must run in a fresh
> Claude Code window. Stop here."

Detect with:

```bash
[[ -n "${HARNESS_SESSION_ID:-}" ]] && echo "EXISTS: $HARNESS_SESSION_ID" || echo "OK"
```

If "EXISTS", STOP and do not run any later step.

## Step 1: Resolve `<old-id>`

Parse the user's input. Three cases:

1. **Explicit id** (e.g. `/harness-restore 12345-1714471234`) — use it directly.

2. **`--latest` flag** — pick the most recently modified session:
   ```bash
   ls -1dt ~/.harness/sessions/*/ 2>/dev/null | head -1 | sed 's:/*$::' | xargs basename
   ```

3. **No arg** — list top 5 most recent and ask user to pick:
   ```bash
   ls -1dt ~/.harness/sessions/*/ 2>/dev/null | head -5 | sed 's:/*$::' | xargs -n1 basename
   ```
   Present each id to the user via `AskUserQuestion`. Include a "Cancel" option.
   If the user picks Cancel → exit gracefully without running step 2.

## Step 2: Run `harness-restore`

```bash
NEW_ID=$(~/.claude/skills/harness/bin/harness-restore <old-id>)
```

Capture stdout as `$NEW_ID`. Check exit code:

| Exit | Meaning | What you do |
|------|---------|-------------|
| 0    | success | continue with `$NEW_ID` |
| 64   | old session not found | tell user, STOP |
| 65   | args invalid | should not happen since step 1 validated; tell user, STOP |
| 1    | IO failure | show stderr, STOP |

## Step 3: Set the env var

For all subsequent tool calls in this Claude Code session:

```bash
export HARNESS_SESSION_ID="$NEW_ID"
```

This is the same env var v1.0.1 uses; downstream scripts (harness-checkpoint,
harness-verify, harness-compact-prep, harness-status) will all use the new id.

## Step 4: Load the starter pack into context

Run:

```
Read ~/.harness/sessions/<NEW_ID>/externalized.md
```

This is the SAME Read instruction Claude already follows after `/compact`
(v1.0.1 Rule 3). The starter pack contains the full old Constitution + last
3 verifications + last 20 milestones, formatted exactly like a post-compact
recovery package.

## Step 5: Inform the user

Print:

```
Restored from <old-id> as session <new-id>.
Original Constitution preserved (read-only per v1.0.1 D9).
Starter context loaded from externalized.md.
To change Constitution, end this session and run /harness fresh.
```

Then operate under v1.0.1 contracts identically — every milestone calls
`harness-checkpoint`, every claim calls `harness-verify`, ~75% context
triggers `harness-compact-prep` + silent `/compact`.

## What this skill does NOT do (per spec §2 non-goals)

- It does NOT amend the old Constitution (Goal/Budget/Verification/Escalation
  are copied verbatim). User wanting to change rules must run `/harness` fresh.
- It does NOT migrate sessions across machines or users.
- It does NOT chain forks (single-hop `restored-from` only; no
  `restored-from-restored-from-...` lineage).
- It does NOT warn on git-branch mismatch (gstack does this; deferred to v1.2).
