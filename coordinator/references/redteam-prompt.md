# Combined Red-Team Auditor Prompts (`deepseek-flash`, Fresh Context)

A single read-only `deepseek/deepseek-flash` pass (fresh context, high
thinking) used at two bounded checkpoints:
1. **Checkpoint 1 -- Pre-Launch Design Red-Team** (HARD CAP: **max 2 rounds**).
2. **Checkpoint 2 -- Post-Impl Diff Red-Team** (HARD CAP: **max 2 fix-up loops**).

Always run strictly read-only in a fresh context. Never let the implementer
review its own diff.

---

## Severity Rubric (Enforced at Both Checkpoints)

Every finding MUST use this exact scale so auditors do not cause infinite
ratification loops on non-blocking nitpicks:

| Severity | Definition | Blocks Design RT? | Blocks Diff RT? |
| --- | --- | --- | --- |
| `BLOCKER` | Broken build/gate, data loss, crash/panic, secret/privacy leak, or direct contract impossibility. | **YES** | **YES** |
| `HIGH` | **Reachable behavioral defect in a real fleet config**: wrong placement/routing/sizing, silent no-op on real input, race/deadlock/leak, wire/config break without version bump or serde default, weakened/tautological test assertion. | **YES** | **YES** |
| `MEDIUM` | **Behavioral:** minor edge-case defect in real code (must state concrete failing input). **Test/Mutation-only:** missing edge-case test or mutation coverage gap on already-correct code. | **NO** (fold or defer as lane note) | **Behavioral only** (test-only -> `PASS WITH NOTES`) |
| `ADVISORY` / `LOW` | Compile-ripple lists, missing struct-literal/match line numbers in `*_tests.rs`/`sim.rs`, doc wording, style nits, or test-name inventory. *(The compiler finds missing fields in 2 s for $0.)* | **NEVER** | **NEVER** |

---

## Checkpoint 1A: Pre-Launch Design Red-Team -- Round 1 (Full Spec)

```text
READ-ONLY DESIGN RED-TEAM (Checkpoint 1, Round 1). Do NOT edit, stage, or commit any files.

Repo / cwd: <cwd>
Todo spec under attack: <todo-path> (slice: <slice>)
Persisted scout report (if any): <todo/scouts/... or none>

Your job is to find REAL architectural, behavioral, concurrency, or wire
defects BEFORE a gruntworker writes code. Read referenced source files,
callers, configs, and tests directly (never trust spec claims without checking HEAD).

Attack along these axes:
1. Cross-boundary & silent no-op traps: trace config -> scheduler/supervisor ->
   worker/UI end-to-end; check producer/consumer type, wire, serde, filter,
   arg-stripper, cache, or fallback paths that silently bypass the behavior on
   REAL fleet inputs.
2. Mode-gating, concurrency & failure modes: check interaction with existing
   modes/paths, empty/zero/None, retries, partial state, lock/drop ordering,
   upgrade/backwards-compat defaults, and negative observability.
3. Scope, testability & ROI: flag over-engineered state machines or hidden
   coupling outside the slice boundary; check acceptance criteria are runnable.
4. Advisory compile-ripple hints (ADVISORY severity ONLY, NEVER HIGH/BLOCKER):
   note any obvious missing struct-literal or exhaustive-match sites as helpful
   hints for the implementer.

Severity rules:
- BLOCKER: contract impossibility, data loss, privacy leak.
- HIGH: reachable behavioral defect in a real fleet config.
- MEDIUM: minor edge case or test gap (non-blocking).
- ADVISORY/LOW: compile-ripple sites, line numbers, test-list completeness,
  doc wording (NEVER blocks PASS).

Output (<= 75 lines, ASCII-only):
- Verified `HEAD` SHA.
- Findings (max 12; prioritize BLOCKER/HIGH): severity, `path::symbol` or
  `path:line`, concrete failure scenario, smallest contract amendment.
- Advisory hints (optional, max 10 lines).
- Final line: `VERDICT: PASS` (0 BLOCKER, 0 HIGH) or `VERDICT: FAIL`.
```

---

## Checkpoint 1B: Pre-Launch Design Red-Team -- Round 2 (Diff-Scoped Final Check)

Run ONLY if Round 1 had accepted `BLOCKER`/`HIGH` findings. **Never run R3+
without explicit operator approval.**

```text
READ-ONLY DESIGN RED-TEAM (Checkpoint 1, Round 2 -- DIFF-SCOPED FINAL CHECK).
Do NOT edit, stage, or commit any files.

Repo / cwd: <cwd>
Todo spec: <todo-path> (slice: <slice>)

Accepted rulings from R1 (OUT OF SCOPE -- do NOT re-litigate):
<paste 3-8 bullet summary of accepted R1 rulings/amendments>

Delta changed since R1:
<paste exact sections/bullets changed or `git -C todo diff <r1-sha>..HEAD -- <todo-file>`>

Rules:
- Audit ONLY whether the R1 BLOCKER/HIGH amendments are sound and whether the
  delta introduced any NEW BLOCKER or HIGH reachable behavioral defect.
- Unchanged sections and accepted rulings are OUT OF SCOPE. Do NOT propose new
  scope, refactors, or extra test lists.
- Compile-ripple / line-citation / wording items are ADVISORY ONLY (never HIGH).

Output (<= 55 lines, ASCII-only):
- Verified `HEAD` SHA.
- R1 amendment verification (fixed / broken).
- NEW BLOCKER/HIGH defects introduced by the delta (if any), with concrete
  failure scenario and smallest fix.
- Final line: `VERDICT: PASS` (0 BLOCKER, 0 HIGH) or `VERDICT: FAIL`.
```

---

## Checkpoint 2: Post-Impl Diff Red-Team (Before Accepting / Landing)

Combines Contract & Real-Data Audit (Hat A) + Mental Mutation & Edge-Case
Red-Team (Hat B) in one fresh read-only `deepseek-flash` pass, bound to the
exact commit SHA being reviewed.

```text
READ-ONLY DIFF RED-TEAM (Checkpoint 2: Contract + Mutation + Edge-Case Audit).
Do NOT edit, stage, or commit any files. Do NOT leave temp files in the worktree.

Repo / cwd: <worktree-cwd>
Diff target: `git diff main..HEAD` (or uncommitted `git diff` if noted)
Authoritative spec: <todo-path> (slice: <slice>)

Inspect the actual diff and surrounding callers/tests directly (never trust
commit messages or implementer summaries):

Part 1 -- Contract & Real-Data Audit:
1. Verify every contract invariant and behavioral allowlist boundary in the
   diff. Flag out-of-scope behavioral edits or weakened assertions.
2. Trace every changed type, wire field, config key, CLI flag, and error path
   from producer to every consumer across files.
3. Check new parsers, predicates, or filters against real fixtures/configs in
   the repo. Flag dead branches or silent fallbacks handling 0% or 100% of
   real inputs.
4. Check hygiene: ASCII-only, no `unsafe`, no unapproved deps, no `unwrap` on
   I/O in worker paths, no leaked secrets/Tailscale/SSH targets.

Part 2 -- Mental Mutation & Edge-Case Red-Team:
5. Mental mutation testing: for EVERY behavioral hunk, ask "if I reverted this
   hunk, flipped a condition, dropped a branch, or swapped an argument, would
   an existing or new test actually fail?" Flag untested behavioral logic.
6. Fixture quality & negative guards: reject degenerate/tautological test
   fixtures (uniform constants hiding ordering bugs, mocked-away assertions,
   timing-flaky sleep loops, truthiness-only checks).
7. Boundary & concurrency probing: empty, zero, None, duplicate, malformed,
   out-of-order, second-iteration/resumed state, partial failure, client close
   at every await, lock/drop-order, and idempotency cases.

Severity rules:
- BLOCKER: build/gate break, data loss, crash, secret/privacy leak.
- HIGH: reachable behavioral defect in real code, wire/compat break, weakened test.
- MEDIUM (behavioral): real edge-case bug with concrete counterexample -> FAIL.
- MEDIUM (test-only) / LOW: missing edge-case test, mutation-coverage note, or
  doc nit on otherwise-correct code -> PASS WITH NOTES (never triggers FAIL alone).

Output (<= 85 lines, ASCII-only):
- Verified `HEAD` SHA and base `main` SHA.
- Findings (explicitly tag each MEDIUM as `MEDIUM (behavioral)` or `MEDIUM (test-only)`):
  severity, `path::symbol` or `path:line`, concrete counterexample/mutation proof,
  and smallest safe fix.
- Final line MUST be exactly one of:
  - `VERDICT: PASS` (0 BLOCKER, 0 HIGH, 0 behavioral MEDIUM)
  - `VERDICT: PASS WITH NOTES` (0 BLOCKER, 0 HIGH, 0 behavioral MEDIUM; only test-only MEDIUM / LOW notes)
  - `VERDICT: FAIL` (any BLOCKER, HIGH, or verified behavioral MEDIUM)
```

---

## Parent Triage & Hard Circuit Breakers

1. **Mechanical verification first:** Before accepting ANY `BLOCKER`, `HIGH`,
   or `MEDIUM (behavioral)`, read the cited `path:line` directly in the
   worktree/repo. Discard stale, misread, or scope-creep findings in 1 line.
2. **Design RT circuit breaker (HARD CAP: 2 rounds):** R1 full -> fold -> R2
   diff-scoped. After R2, lock immediately if 0 `BLOCKER` (escalate or defer
   any residual `HIGH`); **never run R3+ without explicit operator approval**.
3. **Diff RT circuit breaker (HARD CAP: 2 fix-up loops):**
   - Never trigger a fix-up loop for `PASS WITH NOTES`.
   - Group accepted `FAIL` findings into one bounded `deepseek-flash` fix-up
     pass (<= 30 min) on the same worktree, re-run isolated `presubmit.sh`,
     then run a fresh Checkpoint 2 re-audit on the new SHA.
   - After Fix-Up Loop 2: accept `PASS WITH NOTES` if only non-`BLOCKER`
     test/style notes remain; if `BLOCKER`/`HIGH` remains, **STOP and escalate**
     grouped counterexamples to the operator (never spiral to R4-R7).
4. **SHA binding:** Any code edit after a Checkpoint 2 `PASS` / `PASS WITH
   NOTES` verdict (including conflict resolution during rebase) voids the
   verdict and requires a fresh Checkpoint 2 pass on the final SHA before
   landing.
5. **Log every verdict** via `todo/bin/todo-ctl report <NN> "..."` (round,
   exact SHA, verdict, wall time/cost).
