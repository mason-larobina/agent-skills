---
name: pi-subagent
description: Delegate a scoped task to a pi (deepseek-flash) subagent session from Claude Code and get its answer back. Use when the user asks to run work through pi / deepseek-flash, or to road-test pi subagents. Covers one-shot and multi-turn sessions, the NEEDS_APPROVAL/DONE handoff, and background children coordinating through mailbox files.
---

# pi-subagent

Approval depends on the model and the project: the user approves deepseek-flash lanes for gruntwork; another model needs their OK. The project's AGENTS.md decides what counts as gruntwork and when a task is worth a lane.

Transport: this skill drives plain `pi -p` turns, which have no live channel to the parent. The DONE / NEEDS_APPROVAL / BLOCKED last line, PROGRESS lines, kill-and-resume steering and `lane-rules.md` are the text form of what the `pi-subagents` extension does natively for a pi parent (`contact_supervisor` need_decision / interview_request / progress_update, `subagent steer` / `follow_up` / `interrupt`, a structured task result). Anything written into the repo's delegation docs must hold for both, and label the parts that exist only for this text form.

## Method 1 - session turns (default)

`~/.gemini/config/skills/pi-subagent/pi-turn [-t thinking] [-T secs] [-f brief.md] [-r rules|none] <session-id> <cwd> [prompt]`

- Each call = one `pi -p` process that exits when the turn ends; stdout is the assistant's final text only (thinking and tool noise removed). Takes seconds to minutes; run it in the foreground (or `run_in_background` for long ones).
- Same `<session-id>` continues the conversation: send the supervisor's answer as the next prompt.
- Thinking: `-t off|minimal|low|medium|high|xhigh|max` (default **high**, per the user; lower only if the user asks for speed).
- Brief from a file with `-f` (no `"$(cat ...)"`); the final text also lands in `/tmp/pi-sessions/<id>.out`.
- Standing rules: every turn appends `lane-rules.md` (next to the script) to pi's system prompt - stay in the checkout and reply BLOCKED on anything missing, scratch under `build/`, no `git stash`, a timeout on every command, edit tool only with the retry rule, one PROGRESS line per tool-calling response, the check is the spec, the DONE/NEEDS_APPROVAL/BLOCKED last line. Briefs no longer restate these. `-r none` for a non-lane session. Same file on every turn of a session: pi stores it as the `addendum` section of the leading system message, so resumes stay cached; a changed or dropped file is patched in mid-session, costs that turn its cache (verified 2026-10-30: 7.8k cached -> 0.8k) and the model may keep following the old rule. Never edit it while lanes run; put lane-specific text and steering in the brief or follow-up.
- Never inherit the parent's context: the prompt must state files, task, constraints and what "done" means. Tell scouting/coding lanes to use `skim` (`skim read`, `skim grep`, `skim refs`, `skim --lines`) before `rg`/`cat`/`sed`/full-file reads on files over ~200 lines.
- Handoff: the parent greps the last line (DONE/NEEDS_APPROVAL/BLOCKED, from lane-rules.md), then approves with a follow-up turn on the same session.
- Watch a background turn: launch `pi-turn` with `run_in_background`, then launch `~/.gemini/config/skills/pi-subagent/pi-await <session-id>` with `run_in_background` too (never a blocking wait - the user keeps steering and adding tasks meanwhile). It returns when the turn ends or after `-T` seconds (default 900, fifteen minutes - long enough to save parent turns, short enough to catch a lane that errors, loops or goes down a rabbit hole), whichever is first, and prints in one burst every model turn's text since the last pi-await, never thinking, plus one line per tool call (`-x` text only), then a status line - one notification per window, so a bad turn costs at most ~15 min before you see it. Exit 75 = still running: skim, steer if off track, else launch pi-await again for the next window. Don't poll or peek in between. `-a` reprints from the turn's start. Exit: the turn's pi-turn code once ended, 75 still running, 137 pi-turn killed outright. The print cursor is shared: run one pi-await per session at a time; use `pi-peek` for a one-off look.
- Steer = stop and resume, not live input: `pi-await -k <session-id>` kills pi under that turn's pi-turn (exit 143), then send the new instruction as the next `pi-turn` on the same session id ("your previous turn was cancelled; now ..."). The session keeps everything up to the kill. Never `pkill -f <session-id>`: the pattern matches your own shell's command line and kills it.
- Progress of a running (or finished) turn: `~/.gemini/config/skills/pi-subagent/pi-peek [-n N] <session-id>` prints state (running Nm / finished / exited rc=N / killed), this turn's and the whole session's turns and cost, the tool call in flight with a warning after 5 min of silence, and the last N tool calls. Many lanes: `pi-status <prefix|id>...` prints one line each, plus commits ahead of main and dirty files for `/worktree/<id>`. Lane transcripts live in `/tmp/pi-sessions/<timestamp>_<id>.jsonl`; `cheap-resume` finds them.
- Cleanup: `pi-clean <lane>...` removes `/worktree/<lane>` (chmod for read-only `.bazel-out`, rm, prune, `branch -D`), refusing a running turn, uncommitted files or commits not on main (`-f` overrides the last two; a squash fold looks unmerged). `pi-clean -s <days>` lists stale session files, `-y` deletes them.
- Play-test / verify lanes (console): put in the brief "a claim about how the game behaves must be reproduced in the console; otherwise mark it UNVERIFIED or reply NEEDS_APPROVAL". A 2026-10-30 lane read a DESIGN.md left-click rule as "cannot plant on your own square", reported it as fact and played around it; planting underfoot works.
- Review `git diff` yourself afterward; the child's DONE is a claim. Road test: told "edit check.py only" on a check whose real bug was in lib.py, the child gamed the check (`f = lambda x: _lib_f(x)+1`) and said DONE. Tell it "the check/test is the spec; if the fix is outside scope, NEEDS_APPROVAL, do not work around it". With that pushback (same session, thinking high) it reverted and correctly replied NEEDS_APPROVAL.
- Parallel: different session ids and different cwds run concurrently fine (one writer per cwd).
- Failures: exit 124 = timeout (the in-flight tool call is cancelled; the session resumes fine with another turn: "previous command was cancelled, continue"); exit 65 = no assistant text, usually a bad model id (pi only warns "Using custom model id" and exits 0).

Gotchas (all verified): `pi -p` blocks until stdin EOF, so always `</dev/null` (the script does). pi writes warnings to stderr ("creating a new session"): keep stderr out of the jq pipe. Full event log: `/tmp/pi-sessions/<id>.last.jsonl`. Model id is `deepseek/deepseek-flash`.

## Method 2 - background child + mailbox files (long tasks, live progress)

Start `pi -p ... </dev/null >out 2>err &` with a task naming a mailbox dir: child appends lines to `<mbox>/status`, writes `NEEDS_APPROVAL: ...`, then polls (`sleep 2`, bounded) for `<mbox>/approval`. Parent waits with a bounded `grep`/`sleep 1` loop (no inotifywait installed; use the Monitor tool for streaming), writes `yes`/`no` to `approval`, waits for the wrapper's `exit` file. Costs child turns while polling; use method 1 unless live progress matters.

## Not recommended: RPC mode
`pi --mode rpc` over a FIFO stalled in testing and rejects a second prompt while busy (needs `streamingBehavior`). Unverified.

## Decided - no context files, no extensions (2026-11-22)
`pi-turn` passes `--no-context-files --no-extensions` by design: lanes load no `AGENTS.md` (the parent's rulebook) and have no sub-agent tools. Each brief names the repo rules the lane needs (or `pi-lane` appends them for mc8).

## Road-test log (2026-10-25, mc8 test-review pilot)
Measured: a full review lane (blast, ~6k test lines, mutations + Bazel runs) took 1 turn, ~8 min, 88 model turns, 105 tool calls, $0.15 at thinking high. It stayed in scope, committed only its report and reverted every mutation; one swapped line citation slipped through, so the parent re-check stays mandatory.
- Fixed: no live view of a background lane -> `pi-peek`.
- Fixed: `cheap-resume` could not read pi or pi-turn sessions -> it now reads `~/.pi/agent/sessions` and `/tmp/pi-sessions`.
- Fixed: default `-T` was 300 s (a lane runs 8-40 min) -> 3600; pi-turn now prints a usage line to stderr (wall time, turns, tokens, cost via pi-peek); `.last.jsonl` drops `message_update` deltas (was ~2 MB/min) and keeps pi's exit code via `PIPESTATUS`. Edit `pi-turn` only when no turn is running - bash reads a running script incrementally.
- mc8: a finished lane's `.bazel-out/` is read-only, so `git worktree remove` fails half-way (files gone, worktree deregistered, dir left). Clean up with `pi-clean <lane>`. Belongs in `agents/delegation.md` too.
- Seen (chat lane): pi's bash tool has an optional per-call `timeout` arg but **no default**; the lane set it on its Bazel calls (600-1800 s) and not on quick edits. A lane's python fallback regex (`.*?` over `re.S` on a 600-line report) backtracked at 100% CPU for 14 min; only pi-turn's whole-turn `-T` would have ended it. The stall signal is pi-peek's "last write Ns ago" climbing while `ps` shows the lane's tool process in state R. Fix used: kill that one tool process (not pi); pi gets the failure and carries on in the same turn. Candidates: brief rule "wrap anything that might run long in `timeout 120`", pi-peek warning when last write > 5 min, or a default bash timeout if pi grows a setting (none documented in /opt/pi-coding-agent/docs).
- Fix pass (5 fix lanes, 19 findings, $0.52, 6-16 min each; pilot lane first, then four in parallel): 18 landed clean. Seen:
  - A lane missing a hook used **reflection into private fields** (and a duplicated fixture) instead of replying NEEDS_APPROVAL, and said DONE. It was rejected. The workaround hid a real production defect the honest test would have exposed. Brief rule: "no reflection, no copied fixtures; if the test needs a production hook or the code breaks its documented promise, NEEDS_APPROVAL with the evidence".
  - A lane made a mutation with an inline python edit and left a stray copy in `/tmp`. Brief rule: "mutate with the edit tool, revert with `git checkout -- <file>`, write nothing outside the lane worktree".
  - A lane copied the exemplar's history narration ("used to cost... now it...") into a javadoc. Brief rule: "describe what the test pins now; no history".

## Road test: progress lines (2026-10-30, mc8 scoping lane, 4 todos in one session)
- "Write a PROGRESS line at least every 5 tool calls" does not hold: items 1-2 got one line each (at item start) across ~35 calls apiece. A per-item `PROGRESS-CHECK` self-grade admitted the miss and promised better, but it undercounted its calls by ~2x and changed nothing.
- Kill + steer fixed it: `pi-await -k`, then the next turn on the same session said "every response in which you call a tool starts with exactly one PROGRESS line; say what this call is for, not just 'reading X'". After that: 11 lines over 22 calls, longest gap 3-4 calls (deepseek batches 1-4 calls per response), every line named the class or claim under test, and the self-count was exact.
- Brief rule to use from the start: one `PROGRESS:` line per tool-calling response, stating what the call should establish. No counting rules. Follow it with `pi-await` (default output shows text plus tool lines; `-x` for text only).
- Scoping quality was high: every quote, constant and line number spot-checked was verbatim; it found a wrong class name and stale line numbers in the original items. Cost $0.11 for 4 items, ~15 min.

## mc8 lane shortcut (2026-11-10)
`pi-lane start <lane> <base-worktree> <brief.md>` cuts `/worktree/<lane>` from the base worktree's branch and runs the brief with `mc8-rules.md` appended (ASCII, format, bazel gen, site, goldens, commit, DONE line) - briefs for mc8 state only the task. Run it with `run_in_background`, then `pi-await <lane>`. `pi-lane land <lane> <base-worktree> [test targets]` rebases the lane onto the base, runs the targets, ff-merges and cleans. Review the diff before `land`.
`pi-lane` only wraps the first turn: the session id is the lane name, so steer and resume exactly as in Method 1 (`pi-await -k <lane>`, then `pi-turn -f steer.md <lane> /worktree/<lane>`). The mc8 rules ride in the first user message, never in the system addendum, so `lane-rules.md` stays byte-stable and resumes stay cached.
