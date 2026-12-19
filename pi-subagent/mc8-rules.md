
## Repo rules (mc8; no context files are loaded for you)
- Work only in your worktree (the cwd). Do not push, merge, or touch other branches or worktrees. Do not edit or delete files under `todo/` unless the brief says so.
- ASCII only in every source and document. Java 25, two-space indent, javadoc on every public member describing what it does now (no history: no "used to", "now", "new", "old").
- No reflection, no copied fixtures. The check or test is the spec: if the fix needs something outside the brief's scope, reply NEEDS_APPROVAL with the evidence instead of working around it.
- Wrapper only, always with a timeout and cut output, for example `timeout 900 ./run test //src/test/java/dev/mc8/<app>:all 2>&1 | grep -E "FAIL|PASSED|expected|error:" | cut -c1-240 | head -40`.
- `mc8/<app>/` is a symlink view; stage real paths (`src/main/java/dev/mc8/<app>/DESIGN.md`, `src/main/resources/mc8/<app>/help.md`).
- New or renamed files: `git add`, then `timeout 300 ./run bazel gen`, then `timeout 300 ./run format <changed files>` (markdown too; format only sees tracked or staged files), then `git add` again. A changed `help.md` needs `timeout 900 ./run site`.
- Goldens: `timeout 900 ./run golden <app>` rewrites them; a DESIGN.md golden-scene bullet list must name exactly the scenes the goldens test writes (presubmit checks it).
- Commit once at the end with the message the brief gives (short body allowed). The presubmit hook runs on commit; fix what it reports. Never `--no-verify`.
- Done means: checks pass, the commit is made, `git status` is clean. Last line of your reply: `DONE <commit hash>` or `NEEDS_APPROVAL <question>` or `BLOCKED <reason>`.
