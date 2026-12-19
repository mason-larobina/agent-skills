#!/usr/bin/env python3
"""Fan out pre-extracted orthogonal lens digests across parallel pi agents."""
import argparse
import concurrent.futures
import json
import os
import subprocess
import threading
import time
import urllib.request

LENS_PROMPTS = {
    "lens-1-deferred-cherrypicks": (
        "Deferred Ideas, Dropped Proposals & Cherry-Picks",
        "Focus exclusively on ideas, optimizations, cherry-picks, or architectural improvements that were EXPLICITLY proposed, partially explored, or noticed and then shelved/deferred. Rank by expected ROI vs implementation effort.",
        False,
    ),
    "lens-2-mystery-anomalies": (
        "Unexplained Numbers, Empirical Paradoxes & Silent Cliffs",
        "Focus exclusively on MEASURED anomalies, unexplained performance drops/spikes, contradictory benchmark numbers, or workarounds that masked a root cause without explaining it. State exact observed numbers, root-cause hypothesis, and a 1-step falsifiable experiment.",
        True,
    ),
    "lens-3-operator-friction": (
        "Operator Pain Points, Real-World UX Friction & Repeated Asks",
        "Focus exclusively on recurring operator frustrations, workflow friction, client/agent integration pain, trust/sanity gaps, and repeated asks that were partially patched rather than structurally solved. Propose concrete high-leverage UX/ops improvements.",
        False,
    ),
    "lens-4-recurring-failures": (
        "Recurring Failure Modes, Haunted Code Paths & Regressions",
        "Focus exclusively on failure classes that recurred across sessions (OOMs, silent fallbacks, race conditions, stale priors, poison states, flaps, timeouts, deadlocks). Identify the structural root weakness behind each class and a guardrail that kills the entire class.",
        True,
    ),
    "lens-5-engine-hardware": (
        "Low-Level Engine, Kernel, Quant, Cache & Hardware Roofline Gems",
        "Focus exclusively on engine/kernel/quant/cache/memory-bandwidth/GPU/CPU/NUMA/PCIe/speculative-decoding/compiler-flag insights. Highlight concrete speedups or quality-per-byte wins not yet landed.",
        False,
    ),
    "lens-6-simplification-roi": (
        "Dead Weight, Over-Engineering & Architectural Simplification Audit",
        "Focus exclusively on mechanisms, flags, heuristics, state machines, or workarounds that failed to earn their ROI, caused regressions, or can be radically simplified or deleted. Propose concrete deletions or simplifications.",
        True,
    ),
}


def main():
    ap = argparse.ArgumentParser(description="Run orthogonal lens miners via pi.")
    ap.add_argument("--digest-dir", required=True)
    ap.add_argument("--todo-file", default="/workspace/todo/README.md")
    ap.add_argument("--cwd", default="/workspace")
    ap.add_argument("--model", default="swarm/swarm", help="Interactive/primary pi model")
    ap.add_argument("--batch-model", default="", help="Optional batch pi model for batch lenses (defaults to --model)")
    ap.add_argument("--thinking", default="low")
    ap.add_argument("--max-workers", type=int, default=3)
    ap.add_argument("--timeout", type=int, default=600)
    ap.add_argument("--lenses", default="", help="Comma-separated subset of lens names")
    ap.add_argument("--status-url", default="", help="Optional llama-swarm /api/v1/status URL for live telemetry")
    args = ap.parse_args()

    batch_model = args.batch_model or args.model
    selected = [s.strip() for s in args.lenses.split(",") if s.strip()] if args.lenses else list(LENS_PROMPTS.keys())

    stop_evt = threading.Event()
    samples = []

    def poll_status():
        t0 = time.monotonic()
        while not stop_evt.is_set():
            try:
                with urllib.request.urlopen(args.status_url, timeout=3) as r:
                    s = json.loads(r.read())
                ws = s.get("workers", [])
                active = sum(w.get("slots_active", 0) for w in ws)
                tg = sum(
                    sum(sl.get("per_stream_tg_tps") or 0.0 for sl in w.get("slots", []) if sl.get("phase") == "decode")
                    for w in ws
                )
                samples.append({"dt": round(time.monotonic() - t0, 1), "active": active, "tg": round(tg, 1)})
            except Exception:
                pass
            stop_evt.wait(5.0)

    def run_one(name: str):
        desc, focus, is_batch = LENS_PROMPTS[name]
        model = batch_model if is_batch else args.model
        digest = os.path.join(args.digest_dir, f"{name}-digest.md")
        out_md = os.path.join(args.digest_dir, f"{name}.md")
        if os.path.exists(out_md):
            os.remove(out_md)
        todo_step = f"1. Read `{args.todo_file}` so you filter out items already marked `done` or tracked verbatim.\n" if args.todo_file else ""
        prompt = (
            f"You are a senior systems & performance engineering researcher applying a specialized analytical lens across past engineering sessions.\n\n"
            f"Your assigned search criterion: **{desc}**\n"
            f"Analytical mandate: {focus}\n"
            f"Formatting rule: Use strictly plain ASCII characters (`->`, `--`, `+/-`, `>=`, `<=`). Keep the report crisp (60-110 lines total).\n\n"
            f"Steps (2-4 tool calls total):\n"
            f"{todo_step}"
            f"2. Read `{digest}`.\n"
            f"3. Write a concise, concrete markdown report to `{out_md}` using the `write` tool containing:\n"
            f"   - **Top 5-7 Highest-Leverage Insights Under This Lens** (ranked by impact: exact session/date citation, concrete evidence/numbers, why current tracking misses it, and a 1-step actionable test/fix/simplification).\n"
            f"   - **Meta-Observation on Search Criterion Yield** (2-3 bullets on what this lens uniquely surfaced vs chronological reading).\n"
            f"4. Reply with a 1-line summary ending in `DONE: {out_md}`.\n"
        )
        t0 = time.monotonic()
        cmd = [
            "pi", "-p",
            "--no-session",
            "--no-extensions",
            "--tools", "read,write",
            "--model", model,
            "--thinking", args.thinking,
            prompt,
        ]
        try:
            proc = subprocess.run(cmd, cwd=args.cwd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=args.timeout)
            rc, out_s, err_s = proc.returncode, proc.stdout, proc.stderr
        except subprocess.TimeoutExpired as e:
            rc, out_s, err_s = 124, (e.stdout or ""), (e.stderr or "timeout")
        dt = time.monotonic() - t0
        with open(os.path.join(args.digest_dir, f"{name}.stdout.txt"), "w") as f:
            f.write(out_s if isinstance(out_s, str) else out_s.decode(errors="replace"))
        with open(os.path.join(args.digest_dir, f"{name}.stderr.txt"), "w") as f:
            f.write(err_s if isinstance(err_s, str) else err_s.decode(errors="replace"))
        md_bytes = os.path.getsize(out_md) if os.path.exists(out_md) else 0
        print(f"[{name}] model={model} rc={rc} dt={dt:.1f}s md={md_bytes}B", flush=True)
        return {"name": name, "model": model, "rc": rc, "dt_s": round(dt, 1), "md_bytes": md_bytes}

    t_poll = None
    if args.status_url:
        t_poll = threading.Thread(target=poll_status, daemon=True)
        t_poll.start()

    t_all = time.monotonic()
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.max_workers) as ex:
        futs = [ex.submit(run_one, name) for name in selected]
        for fut in concurrent.futures.as_completed(futs):
            results.append(fut.result())

    stop_evt.set()
    if t_poll:
        t_poll.join(timeout=2)

    summary = {
        "wall_s": round(time.monotonic() - t_all, 1),
        "results": sorted(results, key=lambda r: r["name"]),
        "peak_active_slots": max((s["active"] for s in samples), default=0),
        "peak_live_tg": max((s["tg"] for s in samples), default=0.0),
        "status_samples": len(samples),
    }
    with open(os.path.join(args.digest_dir, "summary.json"), "w") as f:
        json.dump(summary, f, indent=2)
    print("SUMMARY:", json.dumps(summary), flush=True)


if __name__ == "__main__":
    main()
