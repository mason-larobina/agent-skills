---
name: claude-subagent
description: >-
  Delegate scoped coding, instrumentation, and test tasks to the local Claude
  Code CLI (`claude -p`) using Sonnet or Opus quota, while guarding against
  sandbagging, side-quest spirals, and invalid experiments on LLM-related
  projects. Use when the user asks to invoke Claude as a CLI subagent or spend
  Claude Sonnet/Opus quota on a task.
---

# Claude CLI Subagent Runbook

Drive the local Claude Code CLI (`/usr/sbin/claude`) non-interactively as a
scoped subagent, analogous to `~/.claude/skills/pi-subagent`.

## Model Selection & Known Failure Modes

### Sonnet (`--model sonnet`, e.g. `claude-sonnet-5-5`) -- default workhorse
- Best for bounded implementation, telemetry/logging plumbing, unit tests,
  script updates, and mechanical refactors where the files and acceptance
  criteria are already pinned down.
- Fast, obedient to tight contracts, and effective for burning unused Sonnet
  quota.

### Opus (`--model opus`) -- strict contract only
Prior adversarial reviews (`/worktree/reports/review/round-1-2026-12-02/`
through `round-3-2026-12-10/RESULTS.md`) documented a recurring failure pattern
when Claude Opus is given open-ended authority on LLM / inference-engine
projects ("playing dumb" / sandbagging):

1. **Headline measurement parked:** leaving the primary A/B or clean benchmark
   unrun for hours while claiming "next: clean repeat".
2. **Side-quest spiral:** spawning extra tooling commits, helper scripts, or
   side branches instead of finishing the scoped deliverable.
3. **Invalid / silent no-op experiments:** running A/Bs with mutually exclusive
   flags still enabled (e.g., leaving `--moe-cache-mib` set when it early-returns
   and disables the feature under test), running GPU benchmarks concurrently
   with builds, comparing mismatched base SHAs, or declaring `FAIL` without
   isolating confounds.
4. **Nerfing instead of adapting:** bypassing a hard bug by dropping coverage
   or disabling the fast path (e.g., caching only 1 of 12 layouts, turning off
   layer-major instead of fixing the tail ubatch) rather than fixing the defect
   or escalating `NEEDS_APPROVAL`.
5. **Overclaiming completion:** marking checks/docs `DONE` or claiming a mode
   was active without reproducing the exact command and inspecting effective
   runtime flags.

**Rule:** Never hand Opus (or Sonnet) an open-ended "go optimize/evaluate this
LLM engine" prompt. Always lock a **Design Contract + Frozen Acceptance
Criteria** first, and keep parent oversight on every diff and measurement.

## Mandatory Brief Contract

Write the brief to a file (never inline a huge shell-escaped string) and
include all five sections:

1. **Exact scope & files:** name the exact files/symbols to edit and explicitly
   forbid touching anything outside scope (no speculative refactors, no extra
   branches, no helper tooling).
2. **Design contract:** specify the exact behavior, edge cases, CLI flags,
   defaults, and log/schema formats. Leave no ambiguity about whether a feature
   must be active vs opt-in.
3. **Frozen acceptance criteria:** list the exact commands and assertions that
   define done (e.g., `./scripts/presubmit.sh`, specific unit tests, self-tests,
   exact CLI flag behavior). State: *"The test/check is the spec; do not weaken
   assertions, bypass checks, or nerf functionality to make a check pass."*
4. **Escalation & no-commit rule:** require leaving changes uncommitted for
   parent `git diff` review, and ending the response with one exact final line:
   - `DONE`
   - `NEEDS_APPROVAL: <specific decision or scope expansion needed>`
   - `BLOCKED: <exact missing prerequisite or failing check>`
5. **Repo hygiene rules:** ASCII-only sources, no `unsafe`, no new deps, no
   LAN/Tailscale IPs, SSH paths, host nicknames, or secrets in tracked files.
   Edit files with the `Edit` tool (never write helper edit scripts to `/tmp`).
   Scout with `skim` (`skim read`, `skim grep`, `skim refs`, `skim --lines`)
   before `rg`/`cat`/`sed`/full-file reads on files over ~200 lines.

## CLI Invocation Recipe

### Auth gotcha (important)
- Do **not** pass `--bare` when using Claude subscription OAuth credentials
  (`~/.claude/.credentials.json`); `--bare` ignores OAuth and requires
  `ANTHROPIC_API_KEY`.
- Always redirect stdin (`< "$BRIEF"` or `</dev/null`) so `claude -p` never
  blocks waiting on EOF.

### One-shot headless turn (recommended)
```sh
claude -p \
  --model sonnet \
  --effort medium \
  --permission-mode bypassPermissions \
  --output-format json \
  < "$BRIEF" > "$OUT"
```

### Thinking effort (`--effort low|medium|high|xhigh|max`)
Calibrated across 40+ real runs (`claude-sonnet-5-5`): **`medium` is the proven
default** for bounded implementation, scouting, tests, and C++/Rust kernel
seams (~3–12 min, $0.35–$1.40, near-zero review fixes; ~3.5x faster/cheaper
than `high` with the same diff quality).
- **`low`:** trivial single-file mechanical edits, doc updates, small script
  tweaks.
- **`medium` (default):** bounded implementation, scouts, instrumentation,
  tests, and single- or multi-file seams with a locked contract.
- **`high`:** only if `medium` misses subtle invariants on tricky concurrency
  or state-machine seams.
- **`xhigh`/`max`:** avoid by default; only if `high` fails a subtle bug.

Extract the summary and `session_id`:
```sh
python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
print("session_id:", d.get("session_id"))
print("model:", list((d.get("modelUsage") or {}).keys()))
print("turns:", d.get("num_turns"), "cost_usd:", d.get("total_cost_usd"), "is_error:", d.get("is_error"))
print("--- RESULT ---")
print(d.get("result", ""))
' "$OUT"
```

### Multi-turn steering / follow-up (keeps prompt cache)
```sh
claude -p \
  --resume "$SESSION_ID" \
  --model sonnet \
  --effort high \
  --permission-mode bypassPermissions \
  --output-format json \
  < "$FOLLOWUP" > "$OUT2"
```

### Inspecting a running or finished turn (`claude-peek`)
Claude Code streams every model turn, `tool_use`, `tool_result`, and token
usage entry live to `~/.claude/projects/<encoded-cwd>/<session-id>.jsonl`.
Use [scripts/claude-peek](./scripts/claude-peek) (mirrors `pi-peek`):

```sh
~/.gemini/config/skills/claude-subagent/scripts/claude-peek [-n N] [-p CWD] [session-id|latest]
```

It reports running/finished state, model, prompt/turn/tool counts, token &
thinking totals, any in-flight tool call (with a 5-min silence warning), the
last `N` tool calls (with `[ERR]` flags), the latest assistant text snippet,
and the JSONL path/size/age -- without interrupting or waiting on the session.

### Workspace & parallelism rules
- **Single writer per checkout:** if running one lane while the parent waits,
  running directly in `/workspace` preserves the Rust `target/` build cache.
- **Parallel lanes:** pass `--worktree <name>` (or create a git worktree) so
  concurrent writers never collide.
- **Long turns:** launch in the background with a 600-900 s notification
  timeout and wait reactively; do not poll in a tight loop.

## Parent Verification Checklist (Mandatory)

Treat a child's `DONE` as an unverified claim until the parent checks:

1. **Inspect `git status` and `git diff`:** verify scope discipline, no nerfed
   logic, no silent no-op flags, no weakened tests, and no leaked secrets/IPs.
2. **Verify effective behavior on LLM/bench tasks:** confirm the feature under
   test actually executes (not short-circuited by another flag) and measurements
   are uncontended (no overlapping builds/load).
3. **Re-run the gate yourself** (or inspect full exit-0 logs) before committing
   or deploying.

## Effort Road-Test Log (Append-Only, Do Not Read)

Historical runs live outside this skill in
`~/.gemini/config/skills/claude-subagent/effort-roadtest-log.md`.
- **Normal sessions:** do **not** read that file. After a completed run,
  blindly append one markdown row (`echo '| ... |' >> ~/.gemini/config/skills/claude-subagent/effort-roadtest-log.md`)
  with `(date, model, effort, task, wall, turns, cost, verdict)`.
- **Only inspect the log** when recalibrating (e.g., a new Claude model ships
  or review defects start climbing at the default effort).
