---
name: session-lens-mining
description: >-
  Mine weeks of past pi and Claude Code engineering sessions (plus audit reports)
  using 6 orthogonal search-criterion lenses in parallel via local llama-swarm
  (or any pi model) to maximize insight breadth, surface overlooked gems,
  operator friction, recurring failure classes, and dead-weight simplification
  candidates. Use when the user asks to mine past sessions, introspect project
  history, generate hypotheses from logs, or road-test the swarm on a real
  multi-agent research workload.
---

# Session Lens Mining Runbook

Chronological summaries linearly truncate long sessions, miss single-line
operator asides, and hide cross-session failure families. **Multi-lens mining**
runs orthogonal search-criterion extractors across the full raw JSONL corpus,
builds compact diversity-capped digests (`~28 KB` each), fans them out to
parallel `pi` researcher agents, and synthesizes deduplicated, code-verified
backlog items.

## The 6 Orthogonal Lenses

| Lens | Extraction Signal | Unique Insights Surfaced |
| --- | --- | --- |
| `lens-1-deferred-cherrypicks` | Explicit deferrals, shelved designs, LOW/MEDIUM dropped review catches, external cherry-picks | Ideas noticed once and dropped silently when a bigger fire took over |
| `lens-2-mystery-anomalies` | Contradictory number pairs, unexplained cliffs/speedups, workarounds masking root causes | Unexplained wins/losses & measurement-integrity paradoxes buried in logs |
| `lens-3-operator-friction` | **User messages ONLY** (+ immediate reply) matching complaints, wishes, repeated asks | Human hours lost, repeated manual recoveries, cross-repo UX pain erased from assistant summaries |
| `lens-4-recurring-failures` | Regressions, silent fallbacks, races, poison states, OOMs, timeouts, flaps | Structural bug *classes* spanning multiple repos/components that item-shaped trackers miss |
| `lens-5-engine-hardware` | Low-level kernel, quant, cache, memory-hierarchy, GPU/CPU/NUMA/PCIe/compiler signals | Hardware roofline bottlenecks and inactive/misconfigured fast paths |
| `lens-6-simplification-roi` | Dead weight, falsified arms, over-engineering, ghost data, net-negative complexity | Negative-space ROI: what to delete, prune, or radically simplify |

## Source Hygiene Rules (Mandatory)

1. **Strip transcript boilerplate before scoring:** Exclude compaction summaries
   (`"This session is being continued from a previous conversation..."`,
   `"<tools-used-before-summary>"`), `<system-reminder>`, `<task-notification>`,
   skill loaders (`"Base directory for this skill:"`), and subagent prompt
   briefs (`"# Design Contract:"`, `"# Brief:"`, `"# Task:"`). Otherwise dense
   compaction blocks dominate keyword scores and crowd out real signal.
2. **Untrusted / sandbagged assistant filter:** If an audit (e.g.
   `/worktree/reports/review/`) documents sandbagged or invalid assistant runs
   for a tool/model, pass `--claude-user-only` (default ON in `extract_lenses.py`)
   so **ONLY human operator messages** are kept from those transcripts alongside
   verified sessions and audited review reports.
3. **Exclude unrelated projects:** Pass `--exclude-regex` to drop sessions from
   other apps that share the same workspace path.
4. **Diversity cap per session:** Cap excerpts per session (`--max-per-session 4`)
   and skip huge raw log/diff dumps (`>15 KB` and `>250` lines) so one giant
   session cannot starve the entire 28 KB digest.

## Step-by-Step Procedure

### 1. Extract the 6 orthogonal digests (~3 seconds, zero GPU load)

```sh
python3 ~/.gemini/config/skills/session-lens-mining/scripts/extract_lenses.py \
  --since 2026-11-23 \
  --pi-dir /home/sandbox/.pi/agent/sessions/--workspace-- \
  --claude-dir /home/sandbox/.claude/projects/-workspace \
  --claude-user-only \
  --review-glob '/worktree/reports/review/round-*/RESULTS.md' \
  --review-glob '/worktree/reports/review/round-*/findings.md' \
  --out-dir "$SCRATCH/lenses"
```

Spot-check the first 35 lines of `lens-3-operator-friction-digest.md` and
`lens-5-engine-hardware-digest.md` to confirm zero compaction boilerplate or
unrelated-project noise leaked in.

### 2. Fan out the lenses across `pi` agents on `llama-swarm`

```sh
python3 ~/.gemini/config/skills/session-lens-mining/scripts/run_lenses.py \
  --digest-dir "$SCRATCH/lenses" \
  --todo-file /workspace/todo/README.md \
  --model swarm/swarm \
  --batch-model swarm/swarm-batch \
  --max-workers 3 \
  --timeout 600 \
  --status-url http://10.1.1.10:18078/api/v1/status
```

Practical tuning notes from live road-tests:
- **`--max-workers 3` (or `<=` fast GPU slot headroom)** avoids saturating slow
  or `100 Mb/s` peers when each agent carries `15K-25K` tokens of context.
- **Give each agent `--tools read,write` only** (no `bash` needed because the
  28 KB digest is already pre-extracted!) and `--thinking low` so every lens
  completes in 2-4 turns (`~4-6 min` on a `25 TG/s` GPU).
- **Use `--lenses lens-3-operator-friction,lens-5-engine-hardware`** to re-run
  only stragglers without repeating completed reports.
- **ASCII output rule:** Instruct miners to use plain ASCII punctuation
  (`->`, `--`, `+/-`, `>=`, `<=`) so generated markdown is directly copyable
  into ASCII-only `todo/` files.

### 3. Parent Verification & Persistence (Mandatory)

Never copy raw miner findings blindly into `todo/`:
1. **Cross-check every headline insight against current `HEAD` and `todo/README.md`**
   (old sessions may describe a lever that already landed or a bug already fixed).
2. **Deduplicate across lenses** — when 2-3 independent lenses surface the same
   root class (e.g. silent no-op flags or stale telemetry), merge them into one
   higher-confidence item citing all lenses.
3. **Write a persistent Master Synthesis artifact** with:
   - Search-criterion yield comparison table (what each lens uniquely found),
   - Ranked Tier A / B / C deduplicated gems with 1-step A/B or fix tests,
   - Live fleet telemetry if used as a swarm road-test.
4. **Persist approved follow-ups into `todo/`** (and update `todo/README.md`),
   respecting repo hygiene (ASCII-only, no LAN/Tailscale IPs, SSH paths, or host
   nicknames).

## Designing Custom Lenses

Add a new entry to `LENS_SPECS` in `scripts/extract_lenses.py` and `LENS_PROMPTS`
in `scripts/run_lenses.py` whenever a project has a domain-specific blind spot:
- **Contradiction / Claim-vs-Evidence lens:** match `claimed|proved|verified|verdict|PASS|FAIL` + numbers.
- **Security / Boundary lens:** match `auth|token|permission|sandbox|leak|secret|cors|csrf|injection`.
- **API / Wire Compatibility lens:** match `schema|version|breaking|serde|backward|wire|contract|protocol`.
- **Latency Tail / P99 lens:** match `p95|p99|tail|stall|queue|ttft|jitter|drain|burst|starv`.
