---
name: skim-docs
description: >-
  Portable workflow for using skim-cli to maintain skim-readable as-built design
  docs, sub-linear doc/comment budget presubmits (.skim.toml), rapid code/doc
  scouting, pre-fold finishing passes, and a compact trigger-activated AGENTS.md
  + agents/ operating manual. Use when bootstrapping a repository for
  agent-friendly documentation, auditing or writing DESIGN.md files, shrinking
  AGENTS.md into routed operating docs, configuring skim --check presubmits, or
  running a pre-merge doc finishing pass.
---

# Skim-Driven As-Built Docs and Routed Operating Manuals

**Core insight: build a layered index of the source -- everything has a place
and everything in its place.** Every tier compresses the tier below it under a
mechanically enforced sub-linear (`sqrt`) budget, so an agent zooms
deterministically: overview -> system -> subsystem -> file skeleton -> symbol
body, never reading more than the next tier down. Every production source file
lives in exactly one co-located design doc, every design doc is covered by a
system doc, and gates fail on any orphan.

Use `skim` (`skim-cli`) to make a repository's architecture, contracts, and agent
rules rapidly discoverable without bloated `AGENTS.md` files or drifting prose.
The system has five interlocking parts:

1. **Skim-readable design docs** whose `#`/`##` headings and blockquotes form a
   complete index (`skim <doc>`).
2. **Rapid scouting** using `skim` for structure before opening full files.
3. **Pre-fold finishing passes** so worktrees iterate fast and docs catch up
   once, right before merging to `main`.
4. **Presubmit budget & health gates** via `.skim.toml` (`skim --check`) plus
   structural/reference/steady-state lints.
5. **Trigger-activated `AGENTS.md` + `agents/`** so agents load only the rules
   relevant to their current action, kept compact by mechanical caps.

Templates live in [templates.md](./references/templates.md). A drop-in portable
gate script lives in [skim-gate.sh](./scripts/skim-gate.sh).

---

## 1. Prerequisites

Verify `skim` is on `PATH` and check supported grammars:

```sh
command -v skim
skim --list-languages
```

`skim` discovers `.skim.toml` by walking upward from the current working
directory to the `.git` root. Run tree-wide checks from the repository root.

---

## 2. Scouting Code and Docs with `skim`

Use `skim` for structural shape before falling back to `rg` or reading full
files:

| Goal | Command |
| :--- | :--- |
| Mandatory startup scan of agent rules | `skim --lines agents/` (complete, never filtered or ranked) |
| Jump to a section, symbol, or line range | `skim read <file> [selector...]` (no selector lists index) |
| Search skeletons and source bodies | `skim grep '<ERE>' <paths...>` (`-F` literal, `-i` case-insensitive, `--skeleton` index-only, `--body` body-only, `--docs` doc comments) |
| Orient in an unfamiliar subtree | `skim map <dir> --focus <path>` (`--budget <tokens>`, `--deps <path>` alias) |
| Learn a core API with doc comments | `skim --docs --lines <file>` |
| Find all uses of a symbol before rename | `skim refs <NAME> <dir>` (`--text` includes comments/strings; tags `[definition]`) |
| Tree or doc skeleton at a glance | `skim --lines <dir>` or `skim <pkg>/DESIGN.md` |
| Check doc/comment budgets | `skim check -q` (prints only failures + exact lines to add/cut) |

**Know what `skim` does not do:**
- Default `skim --lines` elides bodies; use `skim read <file> <symbol|line>` or
  `skim grep` to inspect code inside bodies.
- References (`skim map`, `skim refs`) are lexical, not type-resolved, and do
  not resolve inheritance -- verify hints before acting.
- `skim map` without `--focus` on large repos is dominated by tiny generic
  helpers; pass `--focus <path>`.
- `skim refs` is noisy on widely used types (many `(file scope)` entries);
  use `skim grep` or narrow paths when output is large.
- Markdown body prose is invisible to `skim grep` (only headings and
  blockquotes are in a markdown skeleton); use `git grep`/`rg` for prose sweeps.

---

## 3. Writing Skim-Readable As-Built Design Docs

Place each module's design doc in one predictable home (`<pkg>/DESIGN.md`) and
cross-cutting docs at a shared top-level path (`docs/<TOPIC>.md` or
`<root>/<TOPIC>.md`).

### Skeleton and Blockquote Contract
- **Status line up top**: `**Implemented.**`, `**Design only.**`, etc.
- **Key-point blockquotes**: Put a 1-3 line blockquote directly under `# Title`
  (thesis + status) and under every `## Section` (that section's decisive
  contract). `skim <doc>` prints only headings and quotes, so the quotes must
  read as the complete argument without opening the body.
  - Synthesize the section; do not copy-paste its first sentence.
  - Leave empty/`None.` sections unquoted.
  - Quote `###` subsections only when they carry an independent decision.
- **Fixed section order** across sibling modules (e.g., Status -> Architecture /
  Layout -> Public API / Contracts -> Data / State -> Edge Cases -> Verification
  -> Open Questions) so a reader who knows one doc can navigate any other.

### Contract, Not Narration
- **Name constants, never restate literals**: Reference `` `Config.MAX_BATCH` ``
  or a derivation formula instead of copying `256`. Code is the source of truth
  if a doc disagrees.
- **State reuse first, then delta**: Name shared primitives before describing
  what this module adds or overrides.
- **Sketch, not a second implementation**: Enough to orient and enforce
  contracts; never duplicate control flow line-by-line.
- **Point to code by symbol name, never line number**: `Router.dispatch()`
  survives edits; `router.rs:412` rots immediately.
- **Reference sets by rule (plus exceptions) or by name list, never by count**:
  "Every handler with persistence uses `Store`; `health` is exempt" survives
  additions; "8 of 9 handlers" breaks on the next PR.
- **Describe the steady state, not the edit**: Present tense only. No diff
  narration (`What landed`, `Wave 2`, `shipped first`, `now`, `is gone`).
  Chronology belongs in git history.
- **Rollouts are temporary checklists**: Track an active multi-step rollout with
  `- [ ]` items. When finished, fold enduring edge cases into steady-state
  prose, collapse the rollout into one status sentence, and **delete** the
  checklist (never leave `- [x]` graveyards).
- **Every backticked path must resolve** relative to the repo root or doc
  directory.

### Four-Tier LOD Pyramid

| Tier | Artifact | Compresses | Pair type |
| :--- | :--- | :--- | :--- |
| **LOD 0** | Every production source file in the repo | -- | -- |
| **LOD 1** | Co-located `<module>/DESIGN.md` beside its code | LOD 0 files | code `sqrt` pair, exact `/`-rooted file list |
| **LOD 2** | Cross-cutting `docs/<topic>.md` | LOD 1 `DESIGN.md` docs | doc-to-doc `sqrt` pair, exact `/`-rooted `DESIGN.md` list |
| **LOD 3** | Root entrypoints: `README.md`, `AGENTS.md` | LOD 2 docs / `agents/` outline | doc-to-doc `sqrt` pair; `AGENTS.md` uses `source = []` + `--against` |

- **LOD 1 homes**: each prod file belongs to exactly one `DESIGN.md` in its own
  directory (or nearest subsystem). Split a mega-bucket when it exceeds ~20-25
  files or mixes unrelated systems into one doc per subsystem. Root hub files
  (`lib`, `main`, config glue) go to the root or nearest `DESIGN.md`. Do not keep
  separate `docs/design/*.md` silos away from the code.
- **LOD 2 topics**: each `docs/<topic>.md` lists the LOD 1 docs it synthesizes
  (explicit `/`-rooted paths). One "all subsystems" doc guarantees closure; topic
  docs cover their semantic subsets. Doc-to-doc pairs need no comment keys.
- **LOD 3**: `README.md` pairs against the LOD 2 system docs. `AGENTS.md` pairs
  against the rendered `skim --lines agents/` outline (section 5).

**Zoom chain** (each step costs only the next tier's skeleton):

```sh
skim README.md                      # LOD 3: what systems exist
skim docs/<system>.md               # LOD 2: how a system works end to end
skim <subsystem>/DESIGN.md          # LOD 1: contracts of one module
skim --lines <dir>                  # LOD 0: file/symbol skeletons
skim read <file> <symbol>           # LOD 0: one symbol body
```

---

## 4. Deferring Doc Updates: The Pre-Fold Finishing Pass

Avoid doc churn during rapid iteration by decoupling implementation from doc
maintenance:

1. **Iterate fast in a branch/worktree**: Change code and targeted tests freely
   without re-flowing `DESIGN.md` on every intermediate tweak.
2. **Run one finishing pass right before merging/folding to `main`**:
   - **Update module & cross-cutting docs** to match the solidified code in
     steady-state present tense; remove completed rollout checklists.
   - **Prove every deletion**: If the branch deletes a doc because "A migrated
     to B", treat that as an unverified claim:
     - Search for live references to A (`skim refs`, `rg`).
     - Open B and verify it actually carries A's full contract and edge cases
       (no "see removed doc", no dropped detail).
   - **Run the mechanical gates** (`skim-gate.sh` / presubmit) and the full test
     suite on the final merge tree before updating `main`.

---

## 5. Slim `AGENTS.md` via Trigger-Activated `agents/`

Replace monolithic `AGENTS.md` files with a two-tier routed manual:

1. **Tiny bootstrap `AGENTS.md` (<= 50 lines)**:
   - Rule 1: First tool call must run `skim --lines agents/` completely (never
     filtered, grepped, or ranked).
   - Rule 2: Read every doc with `> Read: Always.` in full.
   - Rule 3: Match the task and every intended action against `> Read: Before ...`
     triggers and `##` section quotes; read every matching doc (and its
     prerequisites) in full before acting. Uncertainty requires reading.
     Specifying a governed action carries the same obligation as performing it.
   - Rule 4: Re-select before any scope change or if the outline leaves context.
2. **Self-routing `agents/*.md` runbooks**:
   - Exactly one `# Title`, immediately followed by `> Read: Always.` or
     `> Read: Before <concrete actions>.` naming triggers, prohibitions,
     exceptions, and prerequisite paths.
   - Every `## Section` immediately followed by a non-empty key-point quote.
   - Domain contracts stay in their canonical homes beside the code; `agents/`
     owns operating procedures and routes to those contracts.
3. **Mechanical routing budget**:
   - Cap the complete rendered `skim --lines agents/` output (e.g., 350 lines)
     so startup discovery stays cheap.
   - Measure `AGENTS.md` against the **rendered outline** (not the full runbook
     bodies!) using `skim check --against /<tmp-outline> AGENTS.md` with
     `relation = "sqrt"`, `band = [1.0, 3.0]`.

---

## 6. Configuring `.skim.toml` and Presubmit Gates

Use `.skim.toml` at the repository root to bound both documentation size and
source-file comment ratio:

- **Per-module design docs (`relation = "sqrt"`, default)**: Sub-linear growth
  (`doc_lines / sqrt(source_nonblank)`), typically `band = [4.0, 15.0]`. Catches
  both under-documented modules and bloated narration.
- **Cross-cutting platform/reference docs (`relation = "linear"`,
  `aggregate = true`)**: Pooled linear ratio across all platform docs vs. core
  code, typically `band = [0.3, 0.8]`.
- **Bootstrap index (`AGENTS.md`)**: `source = []`, `relation = "sqrt"`,
  `band = [1.0, 3.0]` -- checked via `--against` with a fresh `skim --lines
  agents/` snapshot.
- **Doc-to-doc pairs (LOD 2/3, `relation = "sqrt"`)**: when `source` lists
  markdown files the ratio is `doc_nonblank / sqrt(sum source_md_nonblank)`.
  Source entries must be exact `/`-rooted paths of the LOD 1 (or LOD 2) docs.
  Do **not** reuse code bands: calibrate each tier's `band` from
  `skim check --json` on the real docs (e.g. `skim check --json --against
  '/docs/<a>.md' docs/<b>.md`), then set a band around the honest ratio. No
  comment keys on doc-to-doc pairs.
- **Exemptions**: Set `source = []` for design-only proposals, operator READMEs,
  or reference-only docs. Once LOD 2 is wired, list each reference-only doc
  explicitly with `source = []`; **never keep a broad `docs/*.md` + `source = []`
  catch-all**, since it hides unpaired docs and its precedence against exact
  pairs is unreliable.
- **Comment ceiling (`comment_max`)**: Default `0.5` (or `0.6` if an
  auto-formatter wraps docstrings aggressively). Enforces "constraints live in
  types, code, and checks, not comments".

### Portability Knobs (Environment Variables)

| Variable | Purpose |
| :--- | :--- |
| `PROD_ROOTS_RE` | Regex of production roots. Default `^(src\|crates/[^/]+/src)/`; Python `^src/`; Go `^(cmd\|internal\|pkg)/` |
| `PROD_EXTS` | Space-separated source extensions counted as production (default covers `rs go py ts tsx js jsx java kt c cc cpp h hpp`) |
| `SKIM_GATE_CLOSURE` | `1` (default) enforce hierarchy closure; `0` staged bootstrap |
| `SKIM_GATE_ONLY` | `partition` runs only Step 3e (fast loop, used by `--self-test`) |
| `DOC_REFS_EXCLUDE_RE` | Regex of markdown paths skipped by `DOC_REFS` (e.g. frozen archives) |

Test files are excluded from the partition by name: `tests.*`, `testkit.*`,
`conftest.*`, `*_tests.*`, `*_test.*`, `*.test.*`, `*.spec.*`, `test_*`, and
anything under `/tests/`, `/testkit/`, `/__tests__/`. Source entries in `.skim.toml`
must be exact `/`-rooted files (no globs, `.`, or `..`).

### Wiring the Portable Gate

Copy [skim-gate.sh](./scripts/skim-gate.sh) into the target repo (e.g.,
`scripts/skim-gate.sh`), adapt any paths via env vars, and invoke it from
`.git/hooks/pre-commit` and CI:

```sh
# Hard gate (presubmit / CI / pre-commit):
./scripts/skim-gate.sh

# Informational pre-commit skeleton review for staged/named markdown files:
./scripts/skim-gate.sh --review
```

What `skim-gate.sh` enforces:
1. `AGENTS_CAP`: `AGENTS.md` <= 50 lines (configurable via `AGENTS_MAX_LINES`).
2. `AGENT_DOCS`: Every `agents/*.md` has one `#` title, a `Read: Always.` or
   `Read: Before ...` quote, and a non-empty quote under every `##` (ignoring
   fenced code blocks).
3. `OUTLINE_CAP` + index-of-index: `skim --lines agents/` succeeds, is non-empty,
   stays within `OUTLINE_CAP` (default 350 lines), and `AGENTS.md` passes
   `skim --check --against` against that rendered outline.
4. Whole-tree `skim check --quiet` against `.skim.toml`.
5. `DOC_REFS`: Every backticked `.md` path in docs resolves on disk.
6. `doc-health`: Hard fail on completed `- [x]` checkboxes; warning on
   migration-voice phrases (`What landed`, `Rollout`, `Wave N`, `shipped first`).
7. **Step 3e - exact partition and hierarchy closure** over `.skim.toml`:
   - **Exact partition**: every production source file (matching
     `PROD_ROOTS_RE` and `PROD_EXTS`, minus test files) appears in exactly one
     LOD 1 pair. Fails on `orphan` (in no pair), `duplicate` (in two pairs),
     leaked test/testkit file, `dangling` source (listed but missing), missing
     doc, mixed code/markdown sources, and any non-`/`-rooted, glob, `.`, or
     `..` path.
   - **Hierarchy closure** (`SKIM_GATE_CLOSURE=1`, the default): every LOD 1
     `DESIGN.md` must be listed by at least one LOD 2/3 markdown-source pair, and
     LOD 2/3 sources must exist. Set `SKIM_GATE_CLOSURE=0` only during staged
     bootstrap, before LOD 2 is wired.
   - `./scripts/skim-gate.sh --self-test` runs hermetic temp-repo fixtures for
     both checks (clean, orphan, duplicate, test leak, dangling, invalid paths,
     closure on/off).
8. `--review`: Prints `skim <doc>` for changed markdown files and flags any
   `#`/`##` heading missing a key-point quote (informational, never fails).

---

## 7. Bootstrapping a New or Existing Repository

When asked to adopt this workflow in a repository:

1. Check `command -v skim` and inspect the repo layout (`git ls-files`, existing
   `AGENTS.md`, `docs/`, `.git/hooks/`).
2. Create `.skim.toml` from [templates.md](./references/templates.md), matching
   the repo's language extensions and directory layout.
3. Run `skim check` to see baseline ratios and tune `band` / `comment_max` /
   `source = []` exemptions honestly (never weaken guardrails just to hide real
   bloat; tighten as docs/comments are cleaned up).
4. Split any existing monolithic `AGENTS.md` into `agents/*.md` with
   `Read: Always.` / `Read: Before ...` triggers and replace `AGENTS.md` with
   the compact bootstrap.
5. Add [skim-gate.sh](./scripts/skim-gate.sh) to the repo and wire it into
   presubmit / CI / pre-commit (with `--review` as the informational final step).
6. **Partition into LOD 1 homes**: list prod files
   (`git ls-files | grep -E "$PROD_ROOTS_RE"`), assign each to one co-located
   `<module>/DESIGN.md`, split mega-buckets (>20-25 files or unrelated systems),
   assign root hub files to the root/nearest `DESIGN.md`, and list exact
   `/`-rooted files in each LOD 1 pair. Move any `docs/design/*.md` silo beside
   its code and fix backticked references. Run with `SKIM_GATE_CLOSURE=0` while
   staging; `SKIM_GATE_ONLY=partition ./scripts/skim-gate.sh` iterates fast.
7. **Wire LOD 2/3**: add `docs/<topic>.md` pairs listing `/`-rooted LOD 1
   `DESIGN.md` files (include one doc covering all of them), add the `README.md`
   pair over the LOD 2 docs, calibrate each tier's band via `skim check --json`,
   and replace any `docs/*.md` `source = []` catch-all with an explicit
   `source = []` entry per reference-only doc.
8. Flip `SKIM_GATE_CLOSURE` to `1` (the default) and run
   `./scripts/skim-gate.sh --self-test`.
9. Validate by running `./scripts/skim-gate.sh` and `skim --lines agents/` and
   confirming exit code 0 and a clean, readable startup outline.
