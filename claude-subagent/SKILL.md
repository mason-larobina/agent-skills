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
Default to **`medium`** (user's usual baseline) and adjust by task complexity,
recording real runs in the road-test log below so we converge on the best
effort/speed/quality point per task type:
- **`low`:** trivial single-file mechanical edits, doc updates, small script
  tweaks.
- **`medium` (default):** standard bounded implementation, instrumentation,
  tests, and single-seam bug fixes.
- **`high`:** multi-file scheduler/concurrency seams with subtle invariants or
  tricky edge cases (compare against `medium` on wall time, turns, and diff
  review findings).
- **`xhigh`/`max`:** only when `high` misses subtle logic; avoid by default on
  bounded tasks to prevent overthinking/latency overhead.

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

## Effort Road-Test Log

Record `(date, model, effort, task type, wall_s, turns, cost_usd, review verdict)`
for each delegated run so we calibrate effort levels empirically:

| Date | Model | Effort | Task | Wall | Turns | Cost | Verdict / Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-12-13 | `claude-sonnet-5-5` | `high` | Mixed PP+TG `turn_done` + `--pp-exclusive` + `roadtest-burst.py` regimes | 10m54s | 30 | $1.43 | **PASS (0 review fixes)** -- caught mutex-drop before stderr, tier-inversion guard in `pp_reserved`, `no_worker_hold_ms / 2` bound; minor: used `/tmp/edit_sched.py` via Bash instead of Edit tool |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Fix `prefix_warm_plan` deterministic stride checkpoints + 3 unit tests | 3m19s | 14 | $0.39 | **PASS (0 review fixes)** -- clean pure helper `split_prefix_positions`, caught subtle `continue -> return None` fall-through, used Edit tool only; **3.3x faster & 3.7x cheaper than `high` on bounded seam** |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Plumb `--engine-pp-exclusive` (`ProxyArgs` -> `ServeFrame` -> `agent.rs` env + `/proc` test) | 3m11s | 36 | $0.42 | **PASS (0 review fixes)** -- additive wire field, clean `env_remove` on off-arm, real agent child `/proc/<pid>/environ` test |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | `--engine-src` forwarding + fail-fast SHA check + `[engine].git_sha = "auto"` | 4m58s | 60 | $0.94 | **PASS (1 out-of-scope test struct field escalated cleanly via `NEEDS_APPROVAL`)** -- clean idiomatic diff, full presubmit green |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Hard error on failed KV reuse (`warm_slot`/`backfill_slot`), `409 slot_busy` retry, interactive-safe `--pp-exclusive` | 8m57s | 63 | $1.08 | **PASS (0 review fixes)** -- full presubmit green (1528 tests), flagged subtle `waited_ms` vs active-interactive clock overlap; minor: used bash for test append |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | `ServingFrame.tuned` + clear stale priors on model switch + `auto_tune = "idle"` fix + safe-seed coarse `-ncmoe` (`0..40`) with `-lm mmap` | 10m40s | 63 | $0.96 | **PASS (0 review fixes)** -- strict Edit tool only, caught `solver::arg_value` hiding default `-lm mmap` and empty `n=0` ridge, full presubmit green |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Multi-NUMA `-lm none` default in `agent.rs::engine_argv` (85% per-node RAM guard + unit tests) | 3m10s | 25 | $0.34 | **PASS (0 review fixes)** -- clean pure helper, full presubmit green (1534 tests), flagged split-GGUF size note cleanly |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | `/status` Recent Completed Requests panel + `/api/v1/status` `recent_requests` ring + `RunningRequest.host_history` (worktree) | 10m31s | 86 | $1.28 | **PASS (0 review fixes)** -- visually verified Chromium PNG at 1440px (clean layout/pills/zero overflow), 1538 tests green, flagged fault-failover & bounced-timing caveats |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | `/status` Tuned 1-slot / Est. N-slot cleanup + concurrency curve hover tooltip (worktree) | 4m39s | 17 | $0.35 | **PASS (1 tiny parent fix: put `title` on `.mk`/`.mv` directly instead of `display:contents` wrapper)** -- visually verified Chromium PNG at 1440x1000, closes `todo/26` |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Vision Mode Part 1 (`todo/31`: `--vision`/`--mmproj` CLI, fleet schema, `ServeFrame`/`TuneFrame`, vision/text winner isolation, tuner VRAM accounting) (worktree) | 16m14s | 187 | $3.54 | **PASS (0 review fixes)** -- clean additive wire/schema fields, fail-closed `modalities.vision`, 1552 lib tests green |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Scheduler-owned failover `SlotReacquirer` (`driver.rs`/`openai.rs`/`scheduler.rs`) + untuned GPU cold-start fallback priors (`membership.rs`) (worktree) | 13m20s | 66 | $1.86 | **PASS (0 review fixes)** -- clean `SlotReacquirer` trait + `reacquire_for_failover` + `host_history` tracking, 1545 lib tests green (8/8 repeats) |

| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Plumb `kv_pool_ctx` + `slots` through `TuneFrame` -> `agent.rs` -> `tune.rs` (`low_mem_baseline` + `pooled_gate_invocation` + `multislot_cache_key`) (worktree) | 4m14s | 31 | $0.49 | **PASS (0 review fixes)** -- strict Edit tool only, exact wire compat + clean pure helpers, 1579 lib tests green, flagged 3 subtle re-gate/swap caveats cleanly |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Fix abandoned `DisplaceOrder` split-brain (`driver.rs`), failover `auto_tg_only` + cold replay (`scheduler.rs`), and `TierShield` active higher-tier age clock (`scheduler.rs`) (worktree) | 8m18s | 60 | $0.93 | **PASS (0 review fixes)** -- strict Edit tool only, verified new driver tests fail without fix, 1583 lib tests + debug `scheduler::tests::` green, flagged narrow reply-timeout edge cleanly |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Read-only external repo survey (`betelgeuse`, `strata`, `RustingStrata`) vs `llama-swarm` roofline & backlog | 3m46s | 47 | $1.76 | **PASS (0 issues)** -- zero `/workspace` edits, cleaned `/tmp`, license-aware clean-room ROI ranking |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Promote 4 wins: `worker_http::unpark` retry + `Connection: close`, default `--pp-exclusive`, solver `-ub 2048`, `[class].speculation` `ngram-simple`/`ngram-mod` -> `ServeFrame.spec_type` -> `agent.rs` (worktree) | 6m26s | 42 | $0.65 | **PASS (0 review fixes)** -- strict Edit tool only, clean additive wire field + 1589 lib tests green, flagged 6 review nuances cleanly |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Post-climb lossless `ngram-simple`/`ngram-mod` auto-discovery probe in `tune.rs` + `gate_winner` fallback + unit tests (worktree) | 5m12s | 20 | $0.66 | **PASS (`NEEDS_APPROVAL` catch!)** -- caught `bench::start_server` -> `qualify::gate::gate_llama_args` stripping `--spec-type` (prevented silent no-op!), clean `SpecProbeRunner` seam + `gate_winner` fallback, presubmit green |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Coupled `(-b 4096, -ub 2048)` GPU candidate pair (`candidates.rs`) + monotonic `tg^0.80 * pp^0.20` `beats()` objective (`tune.rs`) + unit tests (worktree) | 3m33s | 13 | $0.35 | **PASS (0 review fixes)** -- strict Edit tool only, clean 4-file diff (`+134/-43`), 1622 tests green, flagged PP noise-margin & ignored fixture count caveats cleanly |
| 2026-12-13 | `claude-sonnet-5-5` | `medium` | Plumb explicit `host.json` `vram_headroom_gib` -> `--fit-target <MiB>` in `agent.rs` & `tune.rs` + skipped `spec-probe` log fix (worktree) | 4m0s | 27 | $0.60 | **PASS (0 review fixes)** -- clean 6-file diff (`+256/-33`), 1629 tests green; minor: appended 2 tests with bash heredoc |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | Wire AVX2 `Q5_K_R4`/`Q6_K_R4` into `llama.cpp` `CPU_REPACK` + expert-parallel `MUL_MAT_ID` + single-barrier `ggml-cpu.c` + accuracy/perf harness | 34m47s | 59 | $2.98 | **PASS (massive kernel win!)** -- caught `Q5_K_R4` needing `Q8_K32` activations, 4607/4607 `test-backend-ops` + 1566/1566 repack harness passing (NMSE 8e-5), **+27.5% 1-tok / +30.3% 4-tok / 2.15x 512-tok `Q5_K`/`Q6_K` `MUL_MAT_ID`**; minor: used bash scripts for edits |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | Dynamic `displace_budget_ms` (`driver.rs`/`openai.rs`) + contended `source_tg` & `tg_only` decode offload in `bounce_back_outcome` (`scheduler.rs`) + 3 unit tests (worktree) | 5m15s | 10 | $0.44 | **PASS (0 review fixes)** -- strict Edit tool only, 5 files `+165/-18`, 1614 lib tests green, flagged `IMPORT_GRACE_MAX_MS` & `hold_ms` caveats cleanly |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/35` Rust half: multi-token UTF-8 SSE chunks (`driver.rs`), `has_sample` + unmeasured 10 MiB/s timeout floor (`link_bw.rs`/`scheduler.rs`), link-aware `backfill_slot` timeout + `IMPORT_GRACE_MAX_MS=90s` (`openai.rs`) (worktree) | 4m41s | 12 | $0.52 | **PASS (1 great self-catch!)** -- 6 files `+375/-51`, 1619 lib tests green; caught subtle `||` vs `&&` `has_sample` bootstrap edge case in review notes; minor: used inline python heredocs instead of Edit tool |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/35` C++ half: `n_sent_tokens` multi-token UTF-8 flush (`server-context.cpp`), `t->extra == nullptr` repack guard (`llama-moe-cache.cpp`), real `server_context` byte-vocab UTF-8 test (`test-server-swarm.cpp`) | 6m01s | 17 | $0.56 | **PASS (0 review fixes)** -- 3 files `+175/-1`, 265/265 `test-server-swarm` checks green (proved 8/265 fail without fix); confirmed `repack.cpp:5374` `extra` marker |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/36` #4 split-GGUF `split_gguf_total_bytes` safe-seed + `todo/37` #4 cold-admission/outlier-anchor tests + clean `fleet.toml.example` & parse test (worktree) | 5m43s | 34 | $0.83 | **PASS (0 review fixes)** -- 7 files `+259/-9` + `fleet.toml.example`, 1625 lib tests green, verified both scheduler tests fail when guard broken, flagged existing `fleet.4host.example.toml` nickname leak |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/38` per-request JSONL traceability: `src/request_trace.rs` (200-ring + non-blocking JSONL sink) + `--request-trace-jsonl` + `GET /api/v1/requests/{id}/trace` + lifecycle hooks (worktree, resumed after stdin hang) | ~9m | 17 | $1.21 | **PASS (0 review fixes)** -- 5 files `+1103/-26`, 1625 lib tests green; note: first attempt hung on `cat > /dev/null` bash stdin, resumed cleanly with warm cache |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/37` #3 real `/props` fixture + `WorkerCache::apply_to_props` contract test + forced-relay displacement test + `todo/38` Part B roadtest `--dump-tail-traces` (worktree) | 5m48s | 28 | $0.93 | **PASS (0 review fixes)** -- 5 files `+260/-2` + fixture, zero hand-kept allowlist, presubmit + roadtest self-tests green; minor: used shell heredocs instead of Edit tool |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/34` pre-cached needle haystack QSWM seeding: `split_needle_haystack`, `needle_seed_key`, atomic `NeedleSeedStore`, HTTP restore/export + transparent fallback, `--needle-seed-dir` & additive `TuneFrame.needle_seed_dir` (worktree) | 7m02s | 51 | $1.37 | **PASS (clean `NEEDS_APPROVAL` for `cli/mod.rs` + `supervisor.rs` compile fixes)** -- 8 files `+735/-81`, zero unsafe, fixed deterministic nonce/codes per `(model, fill)` for reusable seeds, presubmit green; minor: shell heredoc for test append |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/33` server-side pre-reasoning prompt-boundary checkpointing (`pre_reasoning_warm_plan` in `openai.rs` + 2 tests in `openai_tests.rs`) (worktree) | 6m01s | 26 | $0.63 | **PASS (0 review fixes)** -- 2 files `+183/-5`, strict `<think>` suffix gate preserves all solo coalescing tests, 1644 lib tests green, flagged exact live Turn-1/Turn-2 verification checks |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/24` harden `parity-check` (`--workers`, `--timeout-s`, resolved `host_key`, dup/scheme validation, ambient token test, `rebase-llama.sh` + `how-it-works.md` two-stage gate) (worktree) | 6m26s | 75 | $1.01 | **PASS (0 review fixes)** -- 6 files `+540/-40`, strict scope + clean CLI integration test with embedded mock engine, presubmit + privacy self-test green |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/37` #1 C++ `swarm_effective_mode` startup `SRV_INF` echo + additive `/props` object + `test-server-swarm` test (scratch clone) | 5m17s | 39 | $0.66 | **PASS (0 review fixes)** -- 5 files `+132/-5`, clean `layer_major_ready()` split, 273/273 `test-server-swarm` checks green, candidly noted `layer_major=true` needs GPU live verification |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/34` Part B controller `GET`/`PUT /internal/v1/needle-seeds/{64hex}` + `--needle-seed-url`/`--needle-seed-token-file` + `TuneFrame.needle_seed_url` + tests (worktree) | 5m23s | 20 | $0.81 | **PASS (2 small parent polish fixes: `spawn_blocking` async writes in `store_needle_seed` + `--state-dir` forwarding in `lifecycle.rs`)** -- 11 files `+612/-31`, stdin bearer header, 1656 lib tests green; minor: inline python edit script |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/06` persistent tune evaluation cache (`<state>/cache/evals.jsonl`, `--refresh-evals`, `--eval-cache-max-age`) + per-fill needle verdicts (`pass_high`/`fill_high`) + `docs/tuning.md` (worktree) | 9m18s | 44 | $0.85 | **PASS (0 review fixes)** -- 6 files `+515/-17`, folded host VRAM reserve + `mmproj` size:mtime into digest, crash-safe trailing-newline append, 1661 lib tests green; minor: bash heredoc for `tune_tests.rs` |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/39` Part A C++ zero-stall `live=1` host-buffered QSWM snapshot export (`server-swarm.cpp`, `server-context.cpp`, `test-server-swarm.cpp`) (scratch clone) | 12m39s | 33 | $1.40 | **PASS (0 review fixes)** -- 5 files `+569/-8`, `nothrow` 512 MiB cap, `seq_pos_max + 1 == to_pos` guard, 422/422 checks passing 5x incl. real hybrid LFM2 live pre-copy + `mode=append` delta + 32-tok parity |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/27` `POST /api/v1/fleet/warmup` on both listeners + pure `StatusSnapshot::warmup()` + `check_post_request` + `docs/how-it-works.md` (worktree) | 7m49s | 41 | $1.03 | **PASS (0 review fixes)** -- 6 files `+678/-3`, `deny_unknown_fields`, multi-package expansion, allowlisted `POST` Host gate, 1672 lib tests green |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/36` #2 `Q8_0_R8` AVX2/AVX-512 repack in `llama.cpp` `ggml-cpu` (scratch clone; hit 5h quota right after bench) | 26m24s | 21 | N/A | **PASS (parent ran final `MMID_GEMM=0` parity check)** -- 5 files `+70/-17`, 7728/7728 parity cases pass (`max_abs_diff=1.22e-4`), **+30.9% nq=1 / +48.0% nq=4 cached / +38.6% nq=512 DRAM prefill** |
| 2026-12-14 | `claude-sonnet-5-5` | `medium` | `todo/39` Part A Rust two-phase live pre-copy in `driver.rs` / `driver_tests.rs` / `testkit.rs` (worktree; hit 5h quota before final compile) | 4m41s | 37 | N/A | **PASS (1 tiny parent fix: 1 old `displace` test call site in `driver_tests.rs:2032`)** -- 3 files `+596/-26`, drop-order safe `PreCopy`, `order.reply.closed()` abort, full `live=1` MockWorker tests |
