#!/usr/bin/env bash
# Portable skim-docs presubmit and pre-commit review gate.
#
# Usage:
#   skim-gate.sh               # Hard gate: agents/ routing, AGENTS.md sqrt index,
#                              # skim check budgets, DOC_REFS, and doc-health.
#   skim-gate.sh --review [files...]
#                              # Informational: print `skim <doc>` skeleton for
#                              # staged (or named) markdown files + missing-quote notes.
#   skim-gate.sh --self-test   # Hermetic fixtures for the exact-partition and
#                              # hierarchy-closure check (temp git repos).
#
# Configuration via environment variables:
#   AGENTS_DIR=agents          # Operating manual directory (set empty to skip)
#   AGENTS_FILE=AGENTS.md      # Bootstrap file
#   AGENTS_MAX_LINES=50        # Hard line cap on AGENTS_FILE
#   OUTLINE_CAP=350            # Max rendered lines for `skim --lines $AGENTS_DIR/`
#   DOC_REFS_EXCLUDE_RE=""     # Optional regex of markdown paths to skip in DOC_REFS
#                              # (e.g. '^docs/archive/'); DOC_REFS_EXCLUDE is an alias
#   PROD_ROOTS_RE=...          # Regex of production source roots for the partition
#                              # check (default ^(src|crates/[^/]+/src)/).
#                              # Examples: Python ^src/ ; Go ^(cmd|internal|pkg)/
#   PROD_EXTS="rs go py ts tsx js jsx java kt c cc cpp h hpp"
#                              # Space-separated source extensions (no dots) that
#                              # count as production source for the partition check
#   SKIM_GATE_CLOSURE=1        # 1 (default) also requires every design doc to be listed by a
#                              # markdown-sourced (LOD 2/3) pair; 0 opts out; only 0 or 1 accepted
#   SKIM_GATE_ONLY=            # "partition" runs only the partition check (internal;
#                              # used by --self-test)

set -euo pipefail

AGENTS_DIR="${AGENTS_DIR-agents}"
AGENTS_FILE="${AGENTS_FILE-AGENTS.md}"
AGENTS_MAX_LINES="${AGENTS_MAX_LINES-50}"
OUTLINE_CAP="${OUTLINE_CAP-350}"
export DOC_REFS_EXCLUDE="${DOC_REFS_EXCLUDE_RE-${DOC_REFS_EXCLUDE-}}"

usage() {
    echo "usage: skim-gate.sh [--review [files...] | --self-test]" >&2
}

# Parse arguments before touching the working directory or running skim.
MODE=gate
if [ "$#" -gt 0 ]; then
    case "$1" in
        --review)
            MODE=review
            for a in "${@:2}"; do
                if [ "$a" = "--self-test" ]; then
                    echo "skim-gate: --self-test cannot be combined with --review" >&2
                    exit 2
                fi
            done
            ;;
        --self-test)
            if [ "$#" -ne 1 ]; then
                echo "skim-gate: --self-test takes no other arguments" >&2
                usage
                exit 2
            fi
            MODE=selftest
            ;;
        *)
            echo "skim-gate: unknown argument: $1" >&2
            usage
            exit 2
            ;;
    esac
fi

SKIM_GATE_CLOSURE="${SKIM_GATE_CLOSURE:-1}"
case "$SKIM_GATE_CLOSURE" in
    0|1) ;;
    *)
        echo "skim-gate: SKIM_GATE_CLOSURE must be 0 or 1 (got '$SKIM_GATE_CLOSURE')" >&2
        exit 2
        ;;
esac
SKIM_GATE_ONLY="${SKIM_GATE_ONLY-}"
case "$SKIM_GATE_ONLY" in
    ""|partition) ;;
    *)
        echo "skim-gate: SKIM_GATE_ONLY must be empty or 'partition' (got '$SKIM_GATE_ONLY')" >&2
        exit 2
        ;;
esac
export SKIM_GATE_CLOSURE
export PROD_ROOTS_RE="${PROD_ROOTS_RE-^(src|crates/[^/]+/src)/}"
export PROD_EXTS="${PROD_EXTS-rs go py ts tsx js jsx java kt c cc cpp h hpp}"

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT"

# --- Self-test mode ---
if [ "$MODE" = "selftest" ]; then
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    st_fail=0
    st_n=0

    # new_repo <name>: clean fixture with one prod file, one doc, one LOD 1 pair.
    new_repo() {
        d="$tmp/$1"
        mkdir -p "$d/src"
        git -C "$d" init -q
        : > "$d/src/a.rs"
        : > "$d/src/DESIGN.md"
        write_toml "$d" '[[pair]]
doc = "src/DESIGN.md"
source = ["/src/a.rs"]'
    }
    write_toml() { printf '%s\n' "$2" > "$1/.skim.toml"; }

    # expect <name> <closure> <want_rc> <want_pattern|-> : run in $d.
    expect() {
        st_n=$((st_n + 1))
        git -C "$d" add -A >/dev/null 2>&1 || true
        out="$(cd "$d" && SKIM_GATE_ONLY=partition SKIM_GATE_CLOSURE="$2" "$SELF" 2>&1)" && rc=0 || rc=$?
        if [ "$rc" -ne "$3" ] || { [ "$4" != "-" ] && ! printf '%s\n' "$out" | grep -q -- "$4"; }; then
            echo "self-test FAIL: $1 (rc=$rc, want rc=$3 pattern=$4)" >&2
            printf '%s\n' "$out" >&2
            st_fail=$((st_fail + 1))
        fi
    }
    # untracked variant: skip git add so files stay untracked.
    expect_untracked() {
        st_n=$((st_n + 1))
        out="$(cd "$d" && SKIM_GATE_ONLY=partition SKIM_GATE_CLOSURE="$2" "$SELF" 2>&1)" && rc=0 || rc=$?
        if [ "$rc" -ne "$3" ] || { [ "$4" != "-" ] && ! printf '%s\n' "$out" | grep -q -- "$4"; }; then
            echo "self-test FAIL: $1 (rc=$rc, want rc=$3 pattern=$4)" >&2
            printf '%s\n' "$out" >&2
            st_fail=$((st_fail + 1))
        fi
    }

    # 1. clean partition
    new_repo g1; expect "1 clean partition" 0 0 -
    # 2. tracked orphan
    new_repo g2; : > "$d/src/b.rs"; expect "2 tracked orphan" 0 1 "PARTITION: orphan"
    # 3. untracked orphan
    new_repo g3; git -C "$d" add -A; : > "$d/src/b.rs"
    expect_untracked "3 untracked orphan" 0 1 "PARTITION: orphan"
    # 4. untracked prod file listed in the toml
    new_repo g4; git -C "$d" add -A; : > "$d/src/b.rs"
    write_toml "$d" '[[pair]]
doc = "src/DESIGN.md"
source = ["/src/a.rs", "/src/b.rs"]'
    expect_untracked "4 untracked listed" 0 0 -
    # 5. duplicate across two pairs
    new_repo g5; : > "$d/src/D2.md"
    write_toml "$d" '[[pair]]
doc = "src/DESIGN.md"
source = ["/src/a.rs"]

[[pair]]
doc = "src/D2.md"
source = ["/src/a.rs"]'
    expect "5 duplicate" 0 1 "PARTITION: duplicate"
    # 6. leaked test/testkit files
    for t in src/tests.rs src/testkit.rs src/foo_tests.rs src/a/testkit/mod.rs; do
        new_repo g6; mkdir -p "$d/$(dirname "$t")"; : > "$d/$t"
        write_toml "$d" "[[pair]]
doc = \"src/DESIGN.md\"
source = [\"/src/a.rs\", \"/$t\"]"
        expect "6 test file $t" 0 1 "PARTITION: test file"
    done
    # 7. dangling source
    new_repo g7
    write_toml "$d" '[[pair]]
doc = "src/DESIGN.md"
source = ["/src/a.rs", "/src/gone.rs"]'
    expect "7 dangling" 0 1 "PARTITION: dangling"
    # 8. invalid paths
    for e in '"src/a.rs"' '"//x/a.rs"' '"/src/../src/a.rs"' '"/src/*.rs"'; do
        new_repo g8
        write_toml "$d" "[[pair]]
doc = \"src/DESIGN.md\"
source = [$e]"
        expect "8 invalid source $e" 0 1 "PARTITION: invalid path"
    done
    new_repo g8d
    write_toml "$d" '[[pair]]
doc = "src/*.md"
source = ["/src/a.rs"]'
    expect "8 glob in doc" 0 1 "PARTITION: invalid path"
    # 9. mixed source kinds
    new_repo g9
    write_toml "$d" '[[pair]]
doc = "src/DESIGN.md"
source = ["/src/a.rs", "/src/DESIGN.md"]'
    expect "9 mixed kinds" 0 1 "PARTITION: mixed source kinds"
    # 10. missing doc (LOD 1 and LOD 2/3)
    new_repo g10a
    write_toml "$d" '[[pair]]
doc = "src/MISSING.md"
source = ["/src/a.rs"]'
    expect "10 missing doc LOD 1" 0 1 "PARTITION: missing doc"
    new_repo g10b
    write_toml "$d" '[[pair]]
doc = "src/DESIGN.md"
source = ["/src/a.rs"]

[[pair]]
doc = "docs/MISSING.md"
source = ["/src/DESIGN.md"]'
    expect "10 missing doc LOD 2" 0 1 "PARTITION: missing doc"
    # 11. invalid knob values and flags exit 2
    new_repo g11
    st_n=$((st_n + 1))
    rc=0; (cd "$d" && SKIM_GATE_ONLY=partition SKIM_GATE_CLOSURE=2 "$SELF" >/dev/null 2>&1) || rc=$?
    [ "$rc" -eq 2 ] || { echo "self-test FAIL: 11 closure=2 (rc=$rc)" >&2; st_fail=$((st_fail + 1)); }
    st_n=$((st_n + 1))
    rc=0; (cd "$d" && "$SELF" --selftest >/dev/null 2>&1) || rc=$?
    [ "$rc" -eq 2 ] || { echo "self-test FAIL: 11 --selftest (rc=$rc)" >&2; st_fail=$((st_fail + 1)); }
    # 12. staged closure
    new_repo g12a
    expect "12 closure off, orphan doc passes" 0 0 -
    expect "12 closure on, orphan doc" 1 1 "CLOSURE: orphan"
    new_repo g12b; mkdir -p "$d/docs"; : > "$d/docs/ROOT.md"
    write_toml "$d" '[[pair]]
doc = "src/DESIGN.md"
source = ["/src/a.rs"]

[[pair]]
doc = "docs/ROOT.md"
source = ["/src/DESIGN.md"]'
    expect "12 closure on, covered doc" 1 0 -
    new_repo g12c; mkdir -p "$d/docs"; : > "$d/docs/ROOT.md"
    write_toml "$d" '[[pair]]
doc = "src/DESIGN.md"
source = ["/src/a.rs"]

[[pair]]
doc = "docs/ROOT.md"
source = ["/src/DESIGN.md", "/src/GONE.md"]'
    expect "12 dangling LOD 2 source (closure 0)" 0 1 "CLOSURE: dangling"
    expect "12 dangling LOD 2 source (closure 1)" 1 1 "CLOSURE: dangling"
    # 13. unset SKIM_GATE_CLOSURE defaults to 1 (orphan LOD 1 design doc fails)
    new_repo g13
    st_n=$((st_n + 1))
    git -C "$d" add -A >/dev/null 2>&1 || true
    out="$(cd "$d" && env -u SKIM_GATE_CLOSURE SKIM_GATE_ONLY=partition "$SELF" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" -ne 1 ] || ! printf '%s\n' "$out" | grep -q -- "CLOSURE: orphan"; then
        echo "self-test FAIL: 13 unset closure default (rc=$rc, want rc=1 CLOSURE: orphan)" >&2
        printf '%s\n' "$out" >&2
        st_fail=$((st_fail + 1))
    fi
    st_n=$((st_n + 1))
    out="$(cd "$d" && SKIM_GATE_CLOSURE=0 SKIM_GATE_ONLY=partition "$SELF" 2>&1)" && rc=0 || rc=$?
    [ "$rc" -eq 0 ] || { echo "self-test FAIL: 13 explicit closure=0 opt-out (rc=$rc)" >&2; st_fail=$((st_fail + 1)); }

    if [ "$st_fail" -ne 0 ]; then
        echo "skim-gate self-test: ${st_fail} of ${st_n} checks failed" >&2
        exit 1
    fi
    echo "skim-gate self-test: ok (${st_n} checks)"
    exit 0
fi
# Step 3e: exact-partition and staged hierarchy-closure check over `.skim.toml`.
run_partition() {
    [ -f ".skim.toml" ] || return 0
    python3 - "$ROOT" <<'PY'
import os, re, subprocess, sys
try:
    import tomllib
except ImportError:
    print("skim-gate: Python >= 3.11 required for tomllib", file=sys.stderr)
    sys.exit(1)

root = sys.argv[1]
closure = os.environ.get("SKIM_GATE_CLOSURE", "1") == "1"
prod_re = re.compile(os.environ.get("PROD_ROOTS_RE", r"^(src|crates/[^/]+/src)/"))
exts = tuple("." + e.lstrip(".") for e in os.environ.get("PROD_EXTS", "rs").split())
errors = []

try:
    with open(os.path.join(root, ".skim.toml"), "rb") as f:
        cfg = tomllib.load(f)
except Exception as e:
    print(f"PARTITION: cannot parse .skim.toml: {e}", file=sys.stderr)
    sys.exit(1)

def bad_entry(entry, is_source):
    if any(c in entry for c in "*?["):
        return True
    if not is_source:
        return False
    if not entry.startswith("/") or entry.startswith("//"):
        return True
    return any(seg in (".", "..") for seg in entry[1:].split("/"))

lod1 = []  # (doc, [normalized sources])
lod2 = []
for pair in cfg.get("pair", []):
    doc = pair.get("doc", "")
    src = pair.get("source", [])
    if not src:
        continue
    if all(e.endswith(exts) for e in src):
        kind = 1
    elif all(e.endswith(".md") for e in src):
        if doc.startswith("agents/"):
            continue
        kind = 2
    else:
        errors.append(f"PARTITION: mixed source kinds in {doc}")
        continue
    ok = True
    if bad_entry(doc, False):
        errors.append(f"PARTITION: invalid path in {doc}: {doc}")
        ok = False
    norm = []
    for e in src:
        if bad_entry(e, True):
            errors.append(f"PARTITION: invalid path in {doc}: {e}")
            ok = False
        else:
            norm.append(e[1:])
    if ok and not os.path.isfile(os.path.join(root, doc)):
        errors.append(f"PARTITION: missing doc {doc}")
    if not ok:
        continue
    (lod1 if kind == 1 else lod2).append((doc, norm))

def is_test(path):
    base = path.rsplit("/", 1)[-1]
    stem = base.rsplit(".", 1)[0]
    return (stem in ("tests", "testkit", "conftest") or stem.endswith(("_tests", "_test", ".test", ".spec"))
            or stem.startswith("test_") or "/tests/" in path or "/testkit/" in path
            or "/__tests__/" in path)

try:
    out = subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard"],
        cwd=root, text=True)
except Exception as e:
    print(f"PARTITION: git ls-files failed: {e}", file=sys.stderr)
    sys.exit(1)
prod = sorted({p for p in out.splitlines()
               if p.endswith(exts) and prod_re.search(p)
               and os.path.isfile(os.path.join(root, p)) and not is_test(p)})

owners = {}
for doc, files in lod1:
    for f in files:
        owners.setdefault(f, []).append(doc)
        if is_test(f):
            errors.append(f"PARTITION: test file {f} in {doc}")
        if not os.path.isfile(os.path.join(root, f)):
            errors.append(f"PARTITION: dangling source {f} in {doc}")
for f in prod:
    docs = owners.get(f, [])
    if not docs:
        errors.append(f"PARTITION: orphan prod file {f}")
    elif len(docs) > 1:
        errors.append(f"PARTITION: duplicate prod file {f} in {', '.join(docs)}")

covered = set()
for doc, files in lod2:
    for f in files:
        covered.add(f)
        if not os.path.isfile(os.path.join(root, f)):
            errors.append(f"CLOSURE: dangling doc {f} in {doc}")
if closure:
    for doc, _ in lod1:
        if doc not in covered:
            errors.append(f"CLOSURE: orphan design doc {doc}")

for e in errors:
    print(e, file=sys.stderr)
sys.exit(1 if errors else 0)
PY
}

if [ "$SKIM_GATE_ONLY" = "partition" ]; then
    run_partition
    exit $?
fi

if ! command -v skim >/dev/null 2>&1; then
    echo "skim-gate: skim not found on PATH - instruction discovery and doc budgets are mandatory" >&2
    exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "skim-gate: python3 not found on PATH" >&2
    exit 1
fi

# --- Informational skeleton review mode ---
if [ "$MODE" = "review" ]; then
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

design_docs = [p for p in md_files if p.endswith("/DESIGN.md") or p == "DESIGN.md"]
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

# 3e. Exact partition and hierarchy closure
if ! run_partition; then
    failures=$((failures + 1))
fi

if [ "$failures" -ne 0 ]; then
    exit 1
fi
echo "skim-gate: ok"
