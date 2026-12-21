---
name: coordinator
description: >-
  Token-efficient coordination workflow for steering, scoping, and landing
  `todo/` items using cheap scouting, red-team, and gruntworker subagents
  (`deepseek-flash` or Claude Sonnet, assumed ~10x cheaper than a high-reasoning
  coordinator). Enforces bounded red-team loops, single-writer ownership,
  dispatcher-only parent discipline, and evidence-gated merges.
---

# Token-Efficient `todo/` Coordinator

**Mental model: you do not take the Ferrari out for a grocery run -- and you
run coordination as a bounded finite-state machine, not an open-ended debate.**

Spend parent tokens strictly on **judgment, contracts, triage, and `todo/`
state**. Dispatch cheap lanes (`deepseek/deepseek-flash` or `/usr/sbin/claude
--model sonnet`) for bulk reading, compile-ripple audits, implementation slices,
diff red-teams, fix-ups, rebases, builds, and live probes.

**Status update convention:** every short status line names the owned
workstream and remaining count or rough ETA (for example:
`Owned: todo/60 | remaining: Part A Diff RT R2 + Parts B/C`).

## Core Rules (Non-Negotiable Guardrails)

1. **Parent is dispatcher-only (strict inline boundary).**
   - Allowed inline: read-only inspection (`git status`, `git diff`, reading
     short files), `todo/` updates via `todo/bin/todo-ctl`, and `git merge
     --ff-only` / branch cleanup checks.
   - **Forbidden inline:** editing `src/`, `tests/`, `scripts/`, `docs/`, or
     `local/fleet.toml` (not even "quick 3-line fixes" -- use the Micro-Fix
     Lane Brief below), or running builds, `./scripts/presubmit.sh`,
     benchmarks, or live tunes (>60 s work always runs in a lane).
2. **Session ownership fence (prevent lane-cross drift).**
   - At triage, declare the session's owned workstream(s): `Owned: todo/<NN>`.
   - If an incoming prompt targets a different todo, branch, or subsystem than
     `Owned`, **do not create a branch or edit code** -- ask a 1-line
     confirmation first (*"This session owns `todo/<NN>`; confirm if you want
     me to also take `<X>` or if this was meant for a parallel session"*).
3. **Zero shared resume files (`HANDOFF.md` retired; `README.md` static-only).**
   - Never create or edit `todo/HANDOFF.md`, and never maintain a manual
     active-queue table in `todo/README.md` (they collide across concurrent
     sessions and drift).
   - `todo/bin/todo-ctl status`, `ls todo/`, and `skim --lines todo/` are the
     live queue index.
   - Persist each workstream's compact `Resume:` block (<= 15 lines, updated in
     place) **only inside its own `todo/<NN>-*.md`** under `## 6. Reports &
     Progress`.
4. **Parent owns `todo/` exclusively (enforced by pre-commit hook).**
   - Subagents and code worktrees must NEVER edit or commit to `todo/`.
   - Always commit `todo/` changes via `todo/bin/todo-ctl` (`init-hooks`
     installs the worktree-scoped pre-commit guard).
5. **Separate scouting, coding, and red-teaming.**
   - Scouts and red-team auditors run strictly **read-only** in **fresh
     contexts**. Never let the implementer grade its own homework.
6. **Right-size work units & enforce spec size ceiling.**
   - Split slices >15-20 files or >1500 LOC into Parts A/B/C (15-45 min each).
   - Keep every `todo/<NN>-*.md` concise: **target <= 15 KB / 300 lines; hard
     ceiling 25 KB / 450 lines**.
   - `Section 1 Rulings & Decisions` holds **current active rulings only** (edit in
     place; never append round-by-round fold logs -- git history keeps them).
   - Keep bulky compile-ripple tables in `todo/scouts/<slug>.md`, referenced by
     path instead of copy-pasting them into the spec.
7. **Reuse persisted scouts & prune on close.**
   - Check `todo/bin/todo-ctl status` before launching a new scout. Save
     reusable digests with `todo-ctl scout save`; prune obsolete scouts with
     `todo-ctl scout prune --todo <NN> --apply` when closing a todo.
8. **Persist-then-`/compact` checkpoints.**
   - After locking a spec or launching a wave (and committing the per-todo
     `Resume:` block via `todo-ctl`), remind the user: *"State is persisted in
     `todo/<NN>-*.md` and `todo/LANES.md`. Good moment to `/compact`."*

## Model Roles, Backend Routing & Quota Fallback

- **Recommended coordinator role:** Use a high-reasoning model (for example
  `gemini-4-neon` or `gemini-helium`) for open-ended design, triage, and spec
  locking. `deepseek/deepseek-flash` is well-suited as a lane-driver executing
  an already-locked spec. All circuit breakers below apply to **every** model.
- **Autonomous continuation (do not stall on obvious follow-ups):** Once a
  workstream is claimed (`Owned: todo/<NN>`), proceed without asking the
  operator through obvious in-scope steps needed to finish, verify, and land it:
  - running scouts, bounded RT rounds, implementation slices, and fix-up loops,
  - building, checking `readelf -l`, deploying/restarting the controller for
    live verification of already-landed code (per `agents/deploy.md`),
  - running road-test benchmarks, `/status` screenshots, and uncontended A/Bs,
  - small parity/polish slices directly required to finish the active todo.
  Only pause and ask the operator for:
  1. a real unresolved `BLOCKER` contradiction after Checkpoint 1 R2 or Fix-Up
     Loop 2,
  2. destructive/irreversible actions or changes outside `Owned: todo/<NN>`
     (session ownership fence),
  3. genuine product/architecture ambiguity with non-obvious tradeoffs where
     the spec and `agents/*.md` do not give a default.
- **Backend preference order (burn paid subscription quota first):**
  1. **Claude sub quota (`/usr/sbin/claude --model sonnet`)** -- preferred first
     choice for delegated lanes (scouts, RT, implementation, fix-ups,
     micro-fixes) while subscription quota is available.
  2. **Antigravity Sonnet sub quota** -- second choice **when running inside
     Antigravity (`agy`)**; skip this tier when running inside Pi.
  3. **Pi `deepseek/deepseek-flash` (pay-per-use)** -- third choice / overflow
     when subscription quotas hit rate or 5-hour limits, or when running large
     parallel waves beyond them.
- **Sonnet quota lives in `/usr/sbin/claude` (or `agy` native sub quota), never
  OpenRouter.** Never pass an `openrouter/anthropic/claude-sonnet-*` model id
  for Sonnet lanes. Verify Claude CLI quota with `claude auth status`.

Read the subagent skill before invoking its wrapper scripts:

- **Preferred workhorse (`claude --model sonnet`)**:
  read `~/.gemini/config/skills/claude-subagent/SKILL.md` (`claude -p --model
  sonnet --effort medium --permission-mode bypassPermissions --output-format
  json`). Use for implementation slices, scouts, RT audits, fix-up loops, and
  rebase/micro-fix passes while paid quota is available.
  - **Pi harness rule:** Invoke `/usr/sbin/claude -p` directly via `bg_run`
    (`isAgent: true`), NEVER Pi's builtin `claude-code` / `claude-code-writer`
    adapters (`claude-code` has no tools; `claude-code-writer` lacks `Bash` and
    cannot read specs outside `cwd`).
- **Pay-per-use fallback / parallel overflow (`deepseek/deepseek-flash`)**:
  - Use on Claude quota/5-hour limit errors, or when parallelizing beyond
    Claude quota: scouts, Checkpoint 1/2 Red-Team audits, mechanical rebases,
    micro-fixes, bounded fix-up loops, and locked-spec lane-driver loops.
- **Automatic quota fallback:** If a Claude CLI lane returns `is_error: true`
  or a rate/5-hour limit error, do NOT stall or retry Claude:
  1. If running in Antigravity (`agy`) and Antigravity Sonnet sub quota is
     available, fall back to Antigravity Sonnet first; otherwise (or when in
     Pi), fall back to `deepseek/deepseek-flash`:
     `todo/bin/todo-ctl lane update <id> --backend <agy-sonnet|deepseek> --status running --note "Claude quota fallback"`
  2. Immediately continue on the **same existing worktree**: inspect
     `git status`/`git diff`, finish the remaining items in `todo/<NN>-*.md`, run
     `mkdir -p /tmp/<id>-tmp && TMPDIR=/tmp/<id>-tmp ./scripts/presubmit.sh && rm -rf /tmp/<id>-tmp`,
     and end with `DONE` / `NEEDS_APPROVAL` / `BLOCKED`.

## Harness-Agnostic Dispatch, Wait & Worktree Matrix

| Parent harness | Scouts / RT / `deepseek` lanes | Sonnet slices | Wait primitive (NO polling loops) |
| --- | --- | --- | --- |
| **Pi** | Native `subagent({agent: "scout"\|"worker", model: "deepseek/deepseek-flash", context: "fresh", async: true})` (or `bg_run` + `pi-turn` if multi-turn resume needed) | `bg_run(isAgent: true)` running `/usr/sbin/claude -p --model sonnet --effort medium ...` | Return control; native async / `<background-task-notification>` wakes the turn. Zero `bg_status`/`bg_logs`/`pi-peek` poll loops. |
| **Antigravity** | `bg_run` + `pi-turn -t high` (`~/.gemini/config/skills/pi-subagent/SKILL.md`) | `bg_run` + `/usr/sbin/claude -p ...` | One-shot `schedule(DurationSeconds=900, TimerCondition="any")`; on wakeup inspect last 5 lines only (`pi-peek -n 5` / `claude-peek -n 5`). |
| **Claude Code** | `pi-turn -t high` in background | Native subagent / `/usr/sbin/claude -p` | `pi-await <session-id>` in background (`-T 900`). |

**Worktree hygiene (all harnesses):**
- Always cut an explicit named worktree:
  `git worktree add -b lane-<id> /worktree/lane-<id> main`
- Never leave Pi auto-generated `pi-worktree-*` directories behind; prefer
  explicit `cwd: "/worktree/lane-<id>"` over `worktree: true`.
- Immediately remove every merged worktree and branch (`git worktree remove
  /worktree/lane-<id> && git branch -d lane-<id>`) before moving to the next
  slice, and check `git worktree list` before closing a todo.

## Coordinator Workflow (Bounded FSM)

### Step 1: Triage & Claim (Parent Only)

1. Run `todo/bin/todo-ctl status` (lists active todos, active/interrupted
   lanes, persisted scouts, and lingering worktrees). Read ONLY the target
   `todo/<NN>-*.md` (and any relevant `todo/scouts/*.md`).
2. Declare ownership (`Owned: todo/<NN>`) and classify state (`proposed`,
   `scoped`, `locked`, `in progress`, `code-landed / live-verify-pending`,
   `blocked`).
3. List the exact questions any new scout must answer. Never guess symbols,
   line numbers, wire schemas, or call sites.

### Step 2: Narrow Read-Only Scouting & Persist Digests

Dispatch narrow read-only `deepseek-flash` scouts (2-3 focused questions each,
parallelized for independent subsystems, <= 100 lines output, claims tagged
`checked` vs `inferred`). Every scouting brief must require:
1. `HEAD` SHA inspected.
2. Code map built with `skim --lines` / `skim read` / `skim grep` (`path:line`
   for relevant types, functions, call sites; use `skim` before `rg`, `cat`,
   `sed`, or full-file reads on files over ~200 lines).
3. Current behavior.
4. Blast radius & compile-ripple inventory: run `skim refs <SYMBOL> src/` first
   (and `skim grep` for structural patterns), then `rg` to confirm
   struct-literal constructors and exhaustive `match` sites including
   `*_tests.rs`, `sim.rs`, `testkit.rs`, `cli/*_tests.rs`.
5. Existing tests & exact gate commands.
6. Open ambiguities requiring coordinator/operator ruling.

Save reusable reports via:
`todo/bin/todo-ctl scout save <slug> --todos <NN> --backend deepseek --from <file>`
(`--sha` defaults to current `main` HEAD). Reference the scout path from
`todo/<NN>-*.md` instead of copying giant line tables into the spec.

### Step 3: Shape `todo/` Spec & Bounded Checkpoint 1 Design Red-Team

1. Draft/update `todo/<NN>-*.md` using
   [references/todo-template.md](./references/todo-template.md) (stay under the
   25 KB / 450-line ceiling).
   - Split file scope into **Behavioral allowlist (strict)** and **Mechanical
     compile-ripple allowance**.
   - Record operator rulings in `Section 1` (edit current state in place).
2. **Checkpoint 1 -- Pre-Launch Design Red-Team (HARD CAP: MAX 2 ROUNDS):**
   - Required for Tier-2 / multi-file slices; recommended for non-trivial
     slices. Use Checkpoint 1 in
     [references/redteam-prompt.md](./references/redteam-prompt.md).
   - **Round 1:** Fresh read-only `deepseek-flash` audit of the spec vs `HEAD`.
     Verify every reported `BLOCKER`/`HIGH` against real code before folding.
     Ignore `ADVISORY`/`LOW` compile-ripple/citation items as non-blocking
     implementer hints (the compiler finds missing fields in 2 s).
   - **Round 2 (ONLY if R1 had accepted `BLOCKER`/`HIGH`):** Fresh read-only
     **diff-scoped** audit carrying the accepted-rulings list and ONLY the
     delta since R1 (unchanged/accepted sections are strictly out of scope).
   - **Hard exit after R2:**
     - 0 `BLOCKER` and 0 `HIGH` -> **lock the spec immediately**.
     - 0 `BLOCKER` with unresolved `HIGH` -> either get a 1-line operator
       ruling (`todo-ctl decide`) or record as a non-blocking lane note and
       lock.
     - Remaining `BLOCKER` -> STOP and escalate the concrete contradiction to
       the operator.
     - **R3+ is FORBIDDEN without explicit operator approval.**
   - Log the verdict via `todo-ctl report <NN> "Design RT R<n>: <VERDICT> (...)"`
     and commit via `todo-ctl commit`.

### Step 4: Launch Implementation Wave & Persist-Then-`/compact`

1. Cut one isolated worktree per slice from current `main`:
   `git worktree add -b lane-<id> /worktree/lane-<id> main`
   Always isolate `TMPDIR` for `presubmit.sh`:
   `mkdir -p /tmp/<id>-tmp && TMPDIR=/tmp/<id>-tmp ./scripts/presubmit.sh && rm -rf /tmp/<id>-tmp`
2. Record every launch immediately:
   `todo/bin/todo-ctl lane launch <id> --todo <NN> --slice <slice> --backend <sonnet|deepseek> --worktree /worktree/lane-<id> --session <sid>`
3. Update the `Resume:` block in `todo/<NN>-*.md`, commit via `todo-ctl`, and
   remind the user it is a clean moment to `/compact`.

**Micro-Fix Lane Brief Template** (use instead of editing code inline):
```text
Worktree: /worktree/lane-<id> (stay strictly inside; never edit /workspace/todo).
Scout first: use `skim read <file> [symbol|line]`, `skim grep`, `skim refs`, and `skim --lines` before `rg`/`cat`/`sed`/full-file reads (>200 lines).
Exact change: <1-3 bullets with file::symbol and expected behavior>.
Tests: <exact unit test name(s) to add/update; never weaken assertions>.
Gate: mkdir -p /tmp/<id>-tmp && TMPDIR=/tmp/<id>-tmp ./scripts/presubmit.sh && rm -rf /tmp/<id>-tmp
Leave changes as 1 clean commit (or uncommitted per parent request). End with DONE / NEEDS_APPROVAL / BLOCKED.
```

### Step 5: Bounded Post-Impl Red-Team, Fix-Up Loop, & Evidence-Gated Land

1. When a lane returns `DONE`:
   - `todo/bin/todo-ctl lane update <id> --status reviewing`
   - **Visual gate (if `/status` UI changed):** Lane (or a dedicated read-only
     lane) renders real `StatusSnapshot::to_html()` via
     `/usr/sbin/chromium --headless=new --no-sandbox --disable-gpu --window-size=1440,2000`
     (and mobile width if layout changed); parent inspects the PNG via `read`
     before merge.
   - **Checkpoint 2 -- Post-Impl Diff Red-Team:** Launch one fresh read-only
     `deepseek-flash` auditor on the exact diff (`git diff main..HEAD` or
     uncommitted `git diff`) using Checkpoint 2 in
     [references/redteam-prompt.md](./references/redteam-prompt.md).
2. **Triage & Bounded Fix-Up Loop (HARD CAP: MAX 2 FIX-UP LOOPS, 30 min/loop):**
   - Verify every `BLOCKER`/`HIGH`/`MEDIUM` finding against actual code before
     accepting. Discard speculative noise or scope-creep refactors.
   - Do NOT trigger a fix-up loop for `PASS WITH NOTES` (test-only/LOW notes).
   - On `FAIL` (`BLOCKER`, `HIGH`, or verified behavioral defect): group
     accepted findings into one bounded `deepseek-flash` fix-up brief on the
     **same worktree** + re-run isolated `presubmit.sh`, then run a fresh
     Checkpoint 2 re-audit on the updated diff.
   - After Fix-Up Loop 2: accept `PASS WITH NOTES` if only non-`BLOCKER`
     test/style notes remain; if `BLOCKER`/`HIGH` remains, **STOP and escalate**
     grouped counterexamples to the operator (never run R4-R7).
3. **3-Point Evidence-Gated Land Invariant (ALL verified on the EXACT SHA):**
   Before `git merge --ff-only` onto `main`, confirm all three for the exact
   commit `<sha>` being landed:
   1. **Rebased onto current `main`:** `git merge-base --is-ancestor main <sha>`
      (delegate any rebase conflict + `presubmit.sh` to `deepseek-flash`; if a
      rebase changes code, re-run Checkpoint 2 on the rebased SHA!).
   2. **Fresh Checkpoint 2 verdict (`PASS` or `PASS WITH NOTES`) recorded for
      THIS exact `<sha>`** (any code edit after the verdict voids it).
   3. **Green `./scripts/presubmit.sh` exit 0 on THIS exact `<sha>`** (not an
      earlier pre-fix revision).
4. **Land, Clean, & Record:**
   - Parent inspects `git diff --stat main..<sha>` + key hunks, runs
     `git merge --ff-only <sha>` on `main`.
   - **Immediately remove worktree and branch:**
     `git worktree remove /worktree/lane-<id> && git branch -d lane-<id>`
     (and ensure zero stray `.pi/` or temp scratch in `/workspace`).
   - Record verified landing (enforced by `todo-ctl` ancestor check):
     - `todo/bin/todo-ctl report <NN> "Slice <X> landed (<sha>); Diff RT: <VERDICT> (R<n>, <wall>, <cost>)"`
     - `todo/bin/todo-ctl lane update <id> --status landed --commit <sha> --note "RT R<n>, <wall>, <cost>"`
   - Update `Status:` and `Resume:` in `todo/<NN>-*.md` (e.g.
     `code-landed / live-verify-pending` once all code slices land) and commit
     via `todo-ctl commit`. Never edit `todo/README.md` or `todo/HANDOFF.md`.
5. **Turnkey Live Verification & Closeout:**
   - Run the spec's pre-specified **Live Probe Matrix** starting with the
     minimal single-request repro (verifying config flags + positive/negative
     counters move BEFORE any full A/B benchmark) inside a delegated lane.
   - Once validated, delete `todo/<NN>-*.md` (`git -C todo rm <NN>-*.md`),
     prune obsolete scouts (`todo/bin/todo-ctl scout prune --todo <NN> --apply`),
     verify `git worktree list` is clean, and commit via `todo-ctl commit`.

## Proven Lane-Driver Workflow (Runnable by `deepseek-flash`)

Once a `todo/<NN>-*.md` spec is `locked`, a `deepseek-flash` lane-driver can
execute Slices A/B/C mechanically under the exact same FSM rules above (cite
`/home/sandbox/.gemini/config/skills/coordinator/SKILL.md` in the handoff):
1. Cut `/worktree/lane-<id>` from current `main`; run implementation lane
   (`claude --model sonnet --effort medium` via `bg_run` or `deepseek-flash`
   with `TMPDIR=/tmp/<id>-tmp ./scripts/presubmit.sh`). On Claude quota error,
   fall back immediately to `deepseek-flash` on the same worktree.
2. If `/status` UI changed, render headless-Chromium PNGs and inspect via
   `read`.
3. Rebase onto current `main` (if `main` moved) + re-run `presubmit.sh`.
4. Run fresh read-only `deepseek-flash` Checkpoint 2 Diff RT on `main..HEAD`.
5. On `FAIL`: max **2** bounded `deepseek-flash` fix-up loops + fresh RT;
   escalate if still `BLOCKER`/`HIGH` after loop 2.
6. Verify the 3-Point Land Gate on the exact final SHA, fast-forward merge to
   `main`, immediately delete `/worktree/lane-<id>` and `lane-<id>`, and update
   `todo/<NN>-*.md` + `todo/LANES.md` via `todo-ctl`.

## Hygiene & Honesty Checklist

- ASCII-only text in `todo/` and tracked files (enforced by `todo-ctl check`).
- Never commit secrets, SSH targets (`user@host`), SSH key paths,
  Tailscale/CGNAT IPs (`100.64.0.0/10`), or public IP literals.
- Never record an artifact path, timestamp, verdict, or "in flight" / "passed"
  claim in `todo/` without verifying it on disk right now.
- Keep `todo/README.md` static (no queue table) and never recreate
  `todo/HANDOFF.md`.
