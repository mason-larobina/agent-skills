# Gruntworker-Ready `todo/` Spec Template

Use this structure when authoring or tightening a `todo/<NN>-<slug>.md`.
Keep it tight, factual, ASCII-only, and under the **spec size ceiling**:
**target <= 15 KB / 300 lines; hard cap 25 KB / 450 lines**.

Enforced by `todo/.githooks/pre-commit` (`todo/bin/todo-ctl check --staged`):
- Line 1 `# ` heading
- `Status:` and `Last updated: YYYY-MM-DD` in the first 20 lines
- One Decisions/Rulings section and one Reports/Progress section (no duplicate
  `## ` headings)
- ASCII-only, zero secrets/SSH/Tailscale/public IP literals

```markdown
# <NN>: <Imperative title>

Priority: <high|medium|low>.
Status: <proposed|scoped|locked|in progress|code-landed / live-verify-pending|blocked>.
Size: <S|S-M|M|M-L|L>.
Last updated: YYYY-MM-DD. Verified against `main` at `<short-sha>`.

## 1. Rulings & Decisions

- **Goal:** 1-2 sentence statement of the user-visible or measurable outcome.
- **Active rulings:** Current authoritative decisions ONLY (edit in place when
  a ruling changes; never append round-by-round red-team fold narratives --
  git history preserves them).
- **Open questions:** `None (ready for gruntworker)` OR numbered blocking
  questions for the operator.

## 2. Verified Code Map (How It Works Today)

Concise bullets or table from scouting. Cite `todo/scouts/<slug>.md` for bulky
compile-ripple inventories instead of pasting hundreds of line numbers here.
Tag anything not directly checked as `UNVERIFIED`.

| Symbol / Seam | Location (`path:line`) | Current behavior / why it matters |
| --- | --- | --- |
| `<fn_or_struct>` | `src/foo.rs:123` | ... |

## 3. Design Contract (Locked)

Specify exact steady-state behavior with zero ambiguity:
- **Behavior & invariants:** ...
- **Interaction / mode-gating matrix (when adding a scheduling/move/execution mode):**
  Explicit table of `new mode x existing move/request kind`. State which kinds
  MUST NOT be declined or raced.
- **Wire / config / CLI schema:** Exact field/flag names, types, defaults, and
  compatibility rule (additive serde default or version bump).
- **Negative observability (for opt-in triggers):** Counter/event recorded when
  declined/skipped so silent non-activation is diagnosable live.
- **Failure modes & edge cases:** Error, timeout, missing input, partial state
  (fail-closed vs fallback).
- **Non-goals / Out of scope:** Explicitly forbid speculative refactors or
  unrelated cleanups.

## 4. Implementation Slices (15-45 min each; <= 15-20 files / <= 1500 LOC)

### Part A: <slice name>
- **Behavioral allowlist (strict):** `src/...`, `tests/...` (reply
  `NEEDS_APPROVAL` if another production file needs behavioral changes).
- **Mechanical compile-ripple allowance:** Default/zero struct-literal fields
  and exhaustive `match` arms in `*_tests.rs` / `sim.rs` / `testkit.rs`
  required by contract type changes (never weaken assertions; see
  `todo/scouts/<slug>.md` for full site list).
- **Exact changes:**
  1. ...
  2. ...
- **Unit tests to add (behavior-named):**
  - `<test_name>`: proves ...

### Part B: <slice name> (if needed)
- ...

## 5. Frozen Acceptance Criteria

- [ ] `./scripts/presubmit.sh` passes on every landed commit SHA (ASCII-only,
  skim-gate, fmt, clippy `-D warnings`, release tests).
- [ ] All unit tests in Section 4 pass (and fail if the guard/fix is reverted).
- [ ] Fresh-context Checkpoint 2 Diff RT returns `PASS` or `PASS WITH NOTES` on
  the exact landed SHA (max 2 fix-up loops).
- [ ] **Live Probe Matrix (when behavior is live-measured):**
  - Minimal single-request repro command + exact flags + required positive AND
    negative counters/events (verify counters move BEFORE full A/B).
  - Full uncontended A/B command / headless-Chromium `/status` PNG inspection
    if UI changed.
- **Contract rule:** The test/check is the spec. Do not weaken assertions,
  bypass checks, or nerf functionality. Leave changes clean for parent review
  and end with `DONE`, `NEEDS_APPROVAL: ...`, or `BLOCKED: ...`.

## 6. Reports & Progress

- **Resume (updated in place, <= 15 lines; replaces shared HANDOFF.md):**
  - `main` HEAD: `<sha>` | Active lane: `<id or none>` | Worktree: `<path or none>`
  - Completed slices: `<none or list of landed SHAs>`
  - Next step: `<exact next action>`
- **YYYY-MM-DD HH:MMZ:** <1-line event: Design RT verdict, slice landed `<sha>` + Diff RT verdict + wall/cost>
```

## Quick Audit Checklist (Before Running Design RT)

1. **Size check:** Under 25 KB / 450 lines? Move raw line tables to
   `todo/scouts/<slug>.md` and keep `Section 1` current-state only.
2. **Stale citations:** Re-verify key seams against `HEAD` via a cheap scout.
3. **Blast radius:** Check filters, arg strippers, caches, fallback paths.
4. **Slice sizing:** Split any slice touching >15-20 files or >1500 LOC.
5. **Unresolved rulings:** Surface blocking questions in `Section 1` for one-turn
   operator resolution.
6. **Design RT budget:** R1 full + at most one diff-scoped R2 (never R3+
   without operator approval).
