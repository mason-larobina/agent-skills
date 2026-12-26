#!/usr/bin/env python3
"""Extract 6 orthogonal, search-criterion-specific digests across pi, Claude Code, and review reports."""
import argparse
import glob
import json
import os
import re

DEFAULT_EXCLUDE = r"filter clips|video downloads|psyboot|mc8|collage|vlc|immich-megatag"

BOILERPLATE_PREFIXES = (
    "Base directory for this skill:",
    "<command-",
    "<local-command",
    "<task-notification>",
    "<system-reminder>",
    "<agent-message",
    "Another Claude session sent a message:",
    "This session is being continued from a previous conversation",
    "# Design Contract:",
    "# Task:",
    "# Brief:",
)

LENS_SPECS = {
    "lens-1-deferred-cherrypicks": {
        "pat": re.compile(
            r"\b(cherry[- ]?pick|defer(?:red)?|follow[- ]?up|worth trying|we could try|we should try|"
            r"next time|abandoned|parked|shelved|out of scope|phase 2|future work|unexplored|"
            r"low[- ]hanging|revisit|ik_llama|strata|betelgeuse|speculative|eagle|mtp|lookahead|"
            r"pre[- ]?cache|seed(?:ing)?|repack|quant|layer[- ]major)\b",
            re.I,
        ),
        "roles": ("user", "assistant"),
        "boost_verified": True,
    },
    "lens-2-mystery-anomalies": {
        "pat": re.compile(
            r"\b(weird|surprising|unexpected|unexplained|mystery|puzzling|doesn't make sense|"
            r"makes no sense|paradox|cliff|collapsed|dropped from|jumped from|worse than|"
            r"slower than|why did|no idea why|anomaly|outlier|spiked|inexplicable|bizarre|"
            r"contradict|counter[- ]?intuitive)\b",
            re.I,
        ),
        "num_pat": re.compile(r"\b\d+(?:\.\d+)?\s*(?:tok/s|tg/s|pp/s|ms|s\b|gib|mib|mb/s|%|x\b)", re.I),
        "roles": ("user", "assistant"),
    },
    "lens-3-operator-friction": {
        "pat": re.compile(
            r"\b(annoying|broken|slow|hang|hung|stuck|timeout|pain|frustrat|wish|why does|"
            r"why is|keep(?:s)? |again|pi |claude |client|context|ram|memory|oom|status|ui|"
            r"restart|deploy|tune|config|impacting|browsing|headroom|noisy|spam|confusing|"
            r"trust|sanity|wrong|worse|failed|useless|hard to|manual)\b",
            re.I,
        ),
        "roles": ("user",),
        "include_reply": True,
    },
    "lens-4-recurring-failures": {
        "pat": re.compile(
            r"\b(regression|broke again|still failing|still broken|flak[ey]|race condition|"
            r"deadlock|leak|silent(?:ly)?|fallback|oom[- ]?kill|503|502|500|timeout|hung|stuck|"
            r"zombie|orphan|corrupt|mismatch|diverge[ds]?|stale|poison(?:ed)?|flap(?:ping)?|"
            r"thrash|starv(?:ed|ation)|inversion)\b",
            re.I,
        ),
        "roles": ("user", "assistant"),
    },
    "lens-5-engine-hardware": {
        "pat": re.compile(
            r"\b(deltanet|ssm|recurrent|qswm|moe[- ]?cache|hot[- ]?expert|repack|avx2|avx512|"
            r"iqk|mmq|coopmat|vulkan|radv|rocm|hip|ggml|flash[- ]?attn|ctk|ctv|mmap|dio|"
            r"numa|pcie|gtt|vram|bar|ncmoe|ubatch|ngram|draft|kv[- ]?cache|im2col|gemm|gemv|"
            r"q5_k|q6_k|q4_k|iq4|q8_0|bf16|f16|lto|pgo|bolt|hugepage|thp|madvise|prefault)\b",
            re.I,
        ),
        "roles": ("user", "assistant"),
        "boost_review": True,
    },
    "lens-6-simplification-roi": {
        "pat": re.compile(
            r"\b(simplif(?:y|ication)|over[- ]?engineer|dead code|unused|complexity|delete|"
            r"rip out|unnecessary|bloat|assumed|unaligned|rule|workaround|hack|fragile|"
            r"state machine|roi|falsified|no[- ]?op|zero effect|flat|net negative|revert|"
            r"graveyard|cargo[- ]?cult|premature|ablation|worse with)\b",
            re.I,
        ),
        "roles": ("user", "assistant"),
    },
}


def is_boilerplate(txt: str) -> bool:
    return (
        txt.startswith(BOILERPLATE_PREFIXES)
        or "<tools-used-before-summary>" in txt[:400]
        or "<agent-message" in txt[:400]
        or "[Subagent hand-back]" in txt[:500]
        or "5m /babysit-prs" in txt[:400]
        or "This session is being continued from a previous conversation" in txt[:300]
    )


def iter_pi_messages(path: str, exclude_pat):
    bn = os.path.basename(path)
    date = bn[:10]
    first_checked = False
    with open(path, errors="replace") as fh:
        for line in fh:
            if '"type":"message"' not in line and '"type": "message"' not in line:
                continue
            try:
                d = json.loads(line)
            except Exception:
                continue
            if d.get("type") != "message":
                continue
            m = d.get("message") or {}
            role = m.get("role")
            if role not in ("user", "assistant"):
                continue
            content = m.get("content")
            texts = []
            if isinstance(content, str):
                texts.append(content)
            elif isinstance(content, list):
                for c in content:
                    if isinstance(c, dict) and c.get("type") == "text" and c.get("text"):
                        texts.append(c["text"])
            txt = "\n".join(texts).strip()
            if not txt or is_boilerplate(txt):
                continue
            if not first_checked and role == "user":
                first_checked = True
                if exclude_pat and exclude_pat.search(txt[:500]):
                    return
            yield ("pi", date, bn[:25], role, txt)


def iter_claude_messages(path: str, since: str, user_only: bool, exclude_pat):
    bn = os.path.basename(path)
    first_ts = None
    first_checked = False
    allowed = ("user",) if user_only else ("user", "assistant")
    with open(path, errors="replace") as fh:
        for line in fh:
            if '"type":"user"' not in line and '"type": "user"' not in line:
                if user_only or ('"type":"assistant"' not in line and '"type": "assistant"' not in line):
                    continue
            try:
                d = json.loads(line)
            except Exception:
                continue
            t = d.get("type")
            if t not in allowed:
                continue
            ts = (d.get("timestamp") or "")[:10]
            if not first_ts and ts:
                first_ts = ts
            if since and first_ts and first_ts < since:
                return
            m = d.get("message") or {}
            content = m.get("content")
            texts = []
            if isinstance(content, str):
                texts.append(content)
            elif isinstance(content, list):
                for c in content:
                    if isinstance(c, dict) and c.get("type") == "text" and c.get("text"):
                        texts.append(c["text"])
            txt = "\n".join(texts).strip()
            if not txt or is_boilerplate(txt):
                continue
            if not first_checked and t == "user":
                first_checked = True
                if exclude_pat and exclude_pat.search(txt[:500]):
                    return
            yield ("claude", ts or first_ts or "unknown", bn[:8], t, txt)


def extract_matching_paragraphs(text: str, pat, max_chars: int) -> str:
    paras = [p.strip() for p in re.split(r"\n\s*\n", text) if p.strip()]
    hits = [p for p in paras if pat.search(p)]
    if not hits:
        return ""
    out = "\n\n".join(hits)
    if len(out) > max_chars:
        out = out[:max_chars] + " [...]"
    return out


def main():
    ap = argparse.ArgumentParser(description="Build 6 orthogonal search-criterion digests.")
    ap.add_argument("--since", default="2026-11-23", help="YYYY-MM-DD lower bound")
    ap.add_argument("--pi-dir", default="/home/sandbox/.pi/agent/sessions/--workspace--")
    ap.add_argument("--claude-dir", default="/home/sandbox/.claude/projects/-workspace")
    ap.add_argument("--claude-user-only", action="store_true", default=True,
                    help="Keep only human user messages from Claude transcripts (default: True)")
    ap.add_argument("--include-claude-assistant", action="store_true", default=False,
                    help="Override --claude-user-only and include Claude assistant turns")
    ap.add_argument("--review-glob", action="append", default=[],
                    help="Glob for verified review/audit markdown files (repeatable)")
    ap.add_argument("--exclude-regex", default=DEFAULT_EXCLUDE)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--max-bytes", type=int, default=29000)
    ap.add_argument("--max-per-session", type=int, default=4)
    ap.add_argument("--min-claude-bytes", type=int, default=150000)
    args = ap.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    exclude_pat = re.compile(args.exclude_regex, re.I) if args.exclude_regex else None
    claude_user_only = not args.include_claude_assistant

    messages = []
    if args.pi_dir and os.path.isdir(args.pi_dir):
        pi_files = sorted(
            f for f in glob.glob(os.path.join(args.pi_dir, "*.jsonl"))
            if not args.since or os.path.basename(f) >= args.since
        )
        for f in pi_files:
            messages.extend(iter_pi_messages(f, exclude_pat))

    if args.claude_dir and os.path.isdir(args.claude_dir):
        claude_files = sorted(glob.glob(os.path.join(args.claude_dir, "*.jsonl")), key=os.path.getmtime)
        for f in claude_files:
            if os.path.getsize(f) < args.min_claude_bytes:
                continue
            messages.extend(iter_claude_messages(f, args.since, claude_user_only, exclude_pat))

    for rg in args.review_glob:
        for rf in sorted(glob.glob(rg)):
            m_date = re.search(r"20\d\d-\d\d-\d\d", rf)
            rdate = m_date.group(0) if m_date else "review"
            rname = os.path.basename(os.path.dirname(rf)) or os.path.basename(rf)
            with open(rf, errors="replace") as fh:
                for idx, sec in enumerate(re.split(r"\n(?=## )", fh.read())):
                    sec = sec.strip()
                    if len(sec) > 80:
                        messages.append(("review", rdate, f"{rname}#s{idx}", "assistant", sec))

    print(f"Loaded {len(messages)} clean messages (claude_user_only={claude_user_only})")

    for lens_name, spec in LENS_SPECS.items():
        pat = spec["pat"]
        num_pat = spec.get("num_pat")
        roles = spec["roles"]
        include_reply = spec.get("include_reply", False)
        boost_review = spec.get("boost_review", False)
        boost_verified = spec.get("boost_verified", False)

        scored = []
        for i, (src, date, sid, role, txt) in enumerate(messages):
            if role not in roles:
                continue
            if len(txt) > 15000 and txt.count("\n") > 250:
                continue
            matches = pat.findall(txt)
            if not matches:
                continue
            unique_hits = len(set(m.lower() for m in matches))
            score = unique_hits * 3 + min(len(matches), 8)
            if num_pat and num_pat.search(txt):
                score += 4
            if boost_review and src in ("review", "claude"):
                score += 6
            if boost_verified and src in ("review", "claude"):
                score += 3
            if role == "user":
                score += 2
            excerpt = extract_matching_paragraphs(txt, pat, 750 if include_reply else 900)
            if not excerpt:
                continue
            reply_excerpt = ""
            if include_reply and i + 1 < len(messages):
                _, _, nsid, nrole, ntxt = messages[i + 1]
                if nsid == sid and nrole == "assistant":
                    reply_excerpt = ntxt[:420].replace("\n\n", "\n") + (" [...]" if len(ntxt) > 420 else "")
            scored.append((score, date, src, sid, role, excerpt, reply_excerpt))

        scored.sort(key=lambda x: (-x[0], x[1]))
        per_sess = {}
        chosen = []
        total_bytes = 0
        seen_snip = set()
        for score, date, src, sid, role, excerpt, reply_excerpt in scored:
            key = excerpt[:100].lower()
            if key in seen_snip or per_sess.get(sid, 0) >= args.max_per_session:
                continue
            block = f"\n### [{src}:{date}:{sid}] ({role}, score={score})\n{excerpt}\n"
            if reply_excerpt:
                block += f"\n> **ASSISTANT REPLY:** {reply_excerpt}\n"
            if total_bytes + len(block) > args.max_bytes:
                if total_bytes > args.max_bytes - 1500:
                    break
                continue
            seen_snip.add(key)
            per_sess[sid] = per_sess.get(sid, 0) + 1
            chosen.append((date, block))
            total_bytes += len(block)

        chosen.sort(key=lambda x: x[0])
        out_path = os.path.join(args.out_dir, f"{lens_name}-digest.md")
        with open(out_path, "w") as out_f:
            out_f.write(f"# Search-Criterion Digest: {lens_name}\n")
            out_f.write(f"Selected {len(chosen)} high-signal excerpts across {len(per_sess)} sessions ({total_bytes} bytes).\n")
            for _, block in chosen:
                out_f.write(block)
        print(f"{lens_name:32s}: matches={len(scored):5d}, chosen={len(chosen):2d}, sessions={len(per_sess):2d}, bytes={total_bytes}")


if __name__ == "__main__":
    main()
