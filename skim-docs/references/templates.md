# Portable Templates for `skim-docs`

Drop-in starter files for bootstrapping a repository. Replace `<project>`,
`<src>`, and `<ext>` placeholders to match the target repository.

---

## 1. `AGENTS.md` (Compact Bootstrap)

Keep under 50 lines and sqrt-proportional to the rendered `agents/` outline.

```markdown
# Agent bootstrap - <project>

> Discover the operating manual before doing repository work. The outline
> selects mandatory reading; it is not a substitute for reading applicable
> bodies.

1. **Your first tool invocation must run `skim --lines agents/`**, from this
   checkout's repository root, with no preceding discovery command. Read the
   complete output, including any tool-output overflow. Do not replace it with a
   grep, ranked map, or selected-file scan.
2. **Read every document whose opening quote says `Read: Always.` in full.**
3. Match the request and each intended action against the other documents'
   `Read: Before ...` quotes and section summaries. **Read every matching
   document in full before that action**, following its prerequisite references.
   If applicability is uncertain, read it. An outline never grants permission to
   skip an applicable body. **Specifying a governed action carries the same
   obligation as performing it** -- or the deliverable must state that the
   action is unread and unverified.
4. Re-select before any new action or scope change. Re-run the complete scan
   when the manual changes or its outline is no longer available in context.
5. Read-only instruction discovery is allowed before creating a worktree. If the
   scan fails, is missing, or cannot be read completely, stop and report the
   blocker; do not work around it.

`agents/` owns agent operating instructions; domain contracts keep their
canonical homes beside the code. Scripts and tools define the mechanics and win
where prose and implementation disagree.
```

---

## 2. `agents/session.md` (Always-Read Operating Doc)

```markdown
# Session policy and repository context

> Read: Always. Discover instructions read-only before creating a named branch
> or worktree for project work. Scripts define mechanics; when prose and tools
> disagree, inspect the tool and fix the prose.

This manual is selected through `AGENTS.md`. A matching opening trigger or
section summary requires reading the whole document and its prerequisites.

## Checkout and source layout

> `<src>/` holds main sources, `<tests>/` holds tests, and `docs/` holds
> cross-cutting contracts. Work in a named branch/worktree, never directly on
> `main`.

Describe the top-level layout, runtime/toolchain versions, and any symlinks or
special directories concisely here.
```

---

## 3. `agents/<topic>.md` (Trigger-Activated Operating Doc)

```markdown
# <Topic title>

> Read: Before <concrete action 1>, <concrete action 2>, or <concrete action 3>.
> Read `agents/<prereq>.md` first; <one-line core prohibition or invariant>.

Short context paragraph pointing to canonical scripts or domain docs.

## <First decisive section>

> <One- to three-line decisive contract summarizing this section for `skim`.>

Full procedure, commands, edge cases, and verification steps.

## <Second decisive section>

> <One- to three-line decisive contract summarizing this section for `skim`.>

Full procedure, commands, edge cases, and verification steps.
```

---

## 4. `<pkg>/DESIGN.md` (As-Built Module Design Doc)

```markdown
# <Module Name> - design doc

> **Implemented.** <One- to two-sentence thesis: what this module owns, its core
> invariants, and key entry points named in backticks.>

## Architecture and reuse

> Reuses `<core.Base>` and `docs/<CONTRACT>.md`; adds only `<ModuleDelta>`.

Explain what is inherited or reused first, then describe the delta.

## Contracts and invariants

> Pins key limits by constant name (`<Module.MAX_ITEMS>`, `<Module.TIMEOUT>`),
> never restated literals; bad states are rejected at `<Boundary.parse>()`.

Name constants, types, and boundary validation.

## State and data flow

> <Concise summary of ownership, persistence, and update traffic.>

Sketch the lifecycle without duplicating implementation line-by-line.

## Verification

> Covered by `<ModuleTest>` and `<golden_or_fixture_path>`.

Name the tests, fixtures, or assertions that catch drift.

## Open questions

None.
```

---

## 5. `.skim.toml` (Doc and Comment Budgets)

Adjust globs, extensions, and bands to match the repository.

```toml
# Documentation-budget contracts enforced by `skim --check`.
# Paths in `doc` are relative to repo root.
# Patterns in `source` are relative to each doc's directory unless prefixed
# with `/` (repo-root relative).

[[pair]]
# Bootstrap index measured against a fresh `skim --lines agents/` outline
# supplied by the gate script via `--against`.
doc = "AGENTS.md"
source = []
band = [1.0, 3.0]
relation = "sqrt"

[[pair]]
# Operator notes or design-only drafts with no tracked code beside them.
doc = "docs/proposals/*/DESIGN.md"
source = []

[[pair]]
# Cross-cutting platform/reference docs pooled linearly against core sources.
doc = "docs/*.md"
source = [
    "/src/core/**/*.rs",
]
band = [0.3, 0.8]
relation = "linear"
aggregate = true
comment_max = 0.5

[[pair]]
# Per-module as-built design docs on the sub-linear sqrt curve.
doc = "src/*/DESIGN.md"
source = ["**/*.rs"]
band = [4.0, 15.0]
relation = "sqrt"
comment_max = 0.5
```
