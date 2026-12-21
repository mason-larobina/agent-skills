#!/usr/bin/env bash
# Portable skim-docs presubmit and pre-commit review gate.
#
# Usage:
#   skim-gate.sh               # Hard gate: agents/ routing, AGENTS.md sqrt index,
#                              # skim check budgets, DOC_REFS, and doc-health.
#   skim-gate.sh --review [files...]
#                              # Informational: print `skim <doc>` skeleton for
#                              # staged (or named) markdown files + missing-quote notes.
#
# Configuration via environment variables:
#   AGENTS_DIR=agents          # Operating manual directory (set empty to skip)
#   AGENTS_FILE=AGENTS.md      # Bootstrap file
#   AGENTS_MAX_LINES=50        # Hard line cap on AGENTS_FILE
#   OUTLINE_CAP=350            # Max rendered lines for `skim --lines $AGENTS_DIR/`
#   DOC_REFS_EXCLUDE=""        # Optional regex of markdown paths to skip in DOC_REFS

set -euo pipefail

AGENTS_DIR="${AGENTS_DIR-agents}"
AGENTS_FILE="${AGENTS_FILE-AGENTS.md}"
AGENTS_MAX_LINES="${AGENTS_MAX_LINES-50}"
OUTLINE_CAP="${OUTLINE_CAP-350}"
export DOC_REFS_EXCLUDE="${DOC_REFS_EXCLUDE-^docs/swarm/}"

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT"

if ! command -v skim >/dev/null 2>&1; then
    echo "skim-gate: skim not found on PATH - instruction discovery and doc budgets are mandatory" >&2
    exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "skim-gate: python3 not found on PATH" >&2
    exit 1
fi

# --- Informational skeleton review mode ---
if [ "${1:-}" = "--review" ]; then
    shift
    python3 - "$ROOT" "$AGENTS_DIR" "$@" <<'PY'
import subprocess, sys
from pathlib import Path

root = Path(sys.argv[1])
agents_dir = sys.argv[2]
args = sys.argv[3:]

if args:
    docs = [p for p in args if p.endswith(".md") and (root / p).is_file()]
else:
    out = subprocess.check_output(
        ["git", "diff", "--cached", "--name-only", "--diff-filter=ACMR"],
        cwd=root,
        text=True,
    )
    docs = [p for p in out.splitlines() if p.endswith(".md") and (root / p).is_file()]

if not docs:
    sys.exit(0)

print(f"skim skeleton of {len(docs)} changed doc(s) - check each still reads as its argument:")

def quote_notes(text: str) -> list[str]:
    notes = []
    title = ""
    section = ""
    want_title = False
    want_section = False
    in_fence = None
    for i, line in enumerate(text.splitlines()):
        stripped = line.lstrip()
        if stripped.startswith(("```", "~~~")):
            marker = stripped[:3]
            if in_fence is None:
                in_fence = marker
                continue
            elif stripped.startswith(in_fence):
                in_fence = None
                continue
        if in_fence is not None:
            continue
        nonblank = bool(line.strip())
        if i == 0 and line.startswith("# "):
            title = line
            want_title = True
            continue
        if want_title and nonblank:
            if not line.startswith(">"):
                notes.append(f"    note: no key-point quote under {title}")
            want_title = False
        if line.startswith("## "):
            section = line
            want_section = True
            continue
        if want_section and nonblank:
            want_section = False
            if line.startswith(">") or line.startswith("#"):
                continue
            if line.strip() in ("None.", "None known.", "**None.**"):
                continue
            notes.append(f"    note: no key-point quote under {section}")
    return notes

for doc in docs:
    print(f"--- {doc}")
    res = subprocess.run(["skim", doc], cwd=root, text=True, capture_output=True)
    if res.stdout:
        print(res.stdout, end="")
    if res.stderr:
        print(res.stderr, end="", file=sys.stderr)
    text = (root / doc).read_text(encoding="utf-8", errors="replace")
    for note in quote_notes(text):
        print(note)
PY
    exit 0
fi

# --- Hard gate mode ---
failures=0

# 1. Agent routing checks (when AGENTS_DIR exists)
if [ -n "$AGENTS_DIR" ] && [ -d "$AGENTS_DIR" ]; then
    outline_tmp=""
    cleanup() {
        if [ -n "$outline_tmp" ] && [ -f "$outline_tmp" ]; then
            rm -f "$outline_tmp"
        fi
    }
    trap cleanup EXIT

    # 1a. Mandatory discovery outline
    if ! outline="$(skim --lines "$AGENTS_DIR/" 2>&1)"; then
        printf '%s\n' "$outline" >&2
        echo "agent-outline: mandatory discovery failed" >&2
        exit 1
    fi
    if [ -z "$outline" ]; then
        echo "agent-outline: mandatory discovery returned an empty outline" >&2
        exit 1
    fi
    outline_lines="$(printf '%s\n' "$outline" | wc -l | tr -d ' ')"
    if [ "$outline_lines" -gt "$OUTLINE_CAP" ]; then
        echo "agent-outline: ${outline_lines} rendered lines (cap ${OUTLINE_CAP}) - compress the routing summaries, not the contracts" >&2
        exit 1
    fi

    # 1b. AGENTS.md index-of-index check via `skim check --against`
    if [ -f "$AGENTS_FILE" ]; then
        outline_tmp="$(mktemp "$ROOT/.agent-index.XXXXXXXX.md")"
        printf '%s\n' "$outline" > "$outline_tmp"
        tmp_base="$(basename "$outline_tmp")"
        if ! skim check --quiet --against "/$tmp_base" "$AGENTS_FILE"; then
            failures=$((failures + 1))
        fi
        rm -f "$outline_tmp"
        outline_tmp=""
    fi
fi

# 2. Whole-tree skim doc/comment budgets
if [ -f ".skim.toml" ]; then
    if ! skim check --quiet; then
        failures=$((failures + 1))
    fi
fi

# 3. Structural checks: AGENTS_CAP, AGENT_DOCS, DOC_REFS, doc-health
if ! python3 - "$ROOT" "$AGENTS_DIR" "$AGENTS_FILE" "$AGENTS_MAX_LINES" <<'PY'
import os, re, subprocess, sys
from pathlib import Path

root = Path(sys.argv[1])
agents_dir = sys.argv[2]
agents_file = sys.argv[3]
agents_max = int(sys.argv[4])

hard_errors = []
warnings = []

def tracked_files() -> list[str]:
    try:
        out = subprocess.check_output(
            ["git", "ls-files", "--cached", "--others", "--exclude-standard"],
            cwd=root,
            text=True,
        )
        return [p for p in out.splitlines() if p]
    except Exception:
        return [str(p.relative_to(root)) for p in root.rglob("*") if p.is_file()]

tracked = tracked_files()
md_files = [p for p in tracked if p.endswith(".md") and (root / p).is_file()]

def unfenced_lines(text: str):
    fence_re = re.compile(r"^ {0,3}(`{3,}|~{3,})")
    fence = None
    out = []
    for i, line in enumerate(text.splitlines()):
        m = fence_re.match(line)
        if m:
            delim = m.group(1)
            ch, n = delim[0], len(delim)
            if fence is None:
                fence = (ch, n)
                continue
            elif fence[0] == ch and n >= fence[1] and line.strip() == delim:
                fence = None
                continue
        if fence is None:
            out.append((i, line))
    return out

# 3a. AGENTS_CAP
agents_path = root / agents_file
if agents_path.is_file():
    n = len(agents_path.read_text(encoding="utf-8", errors="replace").splitlines())
    if n > agents_max:
        hard_errors.append(
            f"AGENTS_CAP: {agents_file} is {n} lines (cap {agents_max}) - move operating rules into {agents_dir}/"
        )

# 3b. AGENT_DOCS
if agents_dir and (root / agents_dir).is_dir():
    prefix = agents_dir.rstrip("/") + "/"
    agent_docs = [p for p in md_files if p.startswith(prefix)]
    if not agent_docs:
        hard_errors.append(f"AGENT_DOCS: {prefix} has no tracked markdown documents")
    for p in agent_docs:
        text = (root / p).read_text(encoding="utf-8", errors="replace")
        lines = text.splitlines()
        if not lines or not (lines[0].startswith("# ") and lines[0][2:].strip()):
            hard_errors.append(f"AGENT_DOCS: {p}:1 start with a document title and a Read: applicability quote")
        titles = 0
        for i, line in unfenced_lines(text):
            is_title = line.startswith("# ")
            if not is_title and not line.startswith("## "):
                continue
            if is_title:
                titles += 1
            nxt = next((l for l in lines[i + 1:] if l.strip()), "")
            quote = nxt[2:].strip() if nxt.startswith("> ") else ""
            if is_title:
                ok = quote.startswith("Read: Always.") or (
                    quote.startswith("Read: Before ") and any(c.isalnum() for c in quote[13:])
                )
                if not ok:
                    hard_errors.append(
                        f"AGENT_DOCS: {p}:{i + 1} title must be followed by a Read: Always. or Read: Before <action> quote"
                    )
            elif not quote:
                hard_errors.append(
                    f"AGENT_DOCS: {p}:{i + 1} section must be followed by a non-empty key-point quote"
                )
        if titles != 1:
            hard_errors.append(f"AGENT_DOCS: {p}:1 operating document must have exactly one title")

# 3c. DOC_REFS (backticked .md paths containing `/` must resolve)
# Bare generic filenames like `DESIGN.md` or `README.md` are skipped to avoid
# false positives when prose refers to a doc kind rather than a concrete path.
exclude_re = re.compile(os.environ["DOC_REFS_EXCLUDE"]) if os.environ.get("DOC_REFS_EXCLUDE") else None
ref_re = re.compile(r"`([A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+\.md)`")
for p in md_files:
    if exclude_re and exclude_re.search(p):
        continue
    text = (root / p).read_text(encoding="utf-8", errors="replace")
    parent = Path(p).parent
    for i, line in unfenced_lines(text):
        for m in ref_re.finditer(line):
            ref = m.group(1)
            if ref.startswith("<") or "*" in ref or "<" in ref:
                continue
            if not (root / parent / ref).exists() and not (root / ref).exists():
                hard_errors.append(f"DOC_REFS: {p}:{i + 1} dangling document reference `{ref}`")

# 3d. doc-health (completed checkboxes = hard fail; migration-voice = warning)
shipped = ("shipped first", "shipped second", "shipped third", "shipped fourth", "shipped fifth", "shipped sixth")
what = ("What landed", "What gets deleted", "What changed in the")
wave_re = re.compile(r"[Ww]ave [0-9]")

design_docs = [p for p in md_files if p.endswith("/DESIGN.md") or p == "DESIGN.md" or p.startswith("docs/design/")]
for p in design_docs:
    text = (root / p).read_text(encoding="utf-8", errors="replace")
    for i, line in unfenced_lines(text):
        st = line.lstrip()
        if st.startswith("- [x]") or st.startswith("- [X]"):
            hard_errors.append(
                f"doc-health: completed checkbox in {p}:{i + 1} - delete finished rollout checklists (git history is the archive)"
            )
            break
    for i, line in unfenced_lines(text):
        if (
            "Rollout" in line
            or "Roll-out" in line
            or any(s in line for s in shipped)
            or any(w in line for w in what)
            or wave_re.search(line)
        ):
            warnings.append(
                f"doc-health: migration-voice - {p}:{i + 1}:{line.strip()} (describe the steady state, not the edit)"
            )

for w in warnings:
    print(w, file=sys.stderr)
for e in hard_errors:
    print(e, file=sys.stderr)

sys.exit(1 if hard_errors else 0)
PY
then
    failures=$((failures + 1))
fi

if [ "$failures" -ne 0 ]; then
    exit 1
fi
echo "skim-gate: ok"
