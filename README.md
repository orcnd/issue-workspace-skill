<p align="center"><img src="assets/header.svg" alt="issue-workspace: one GitHub issue, one worktree, one port. Main stays clean." width="100%"></p>

Agents tend to start coding the moment they see an issue. Often in the main checkout. Often missing a requirement that was added in a comment.
And "clean up" can end with `git stash` or `worktree remove --force` on work you had not committed yet.
This Claude skill gives each GitHub issue its own bench: a git worktree, a branch and a port.
It asks before it builds, and it clears a bench only when nothing would be lost.

## One bench per issue

| Bench part | What you get |
|---|---|
| Worktree | `<repo>-worktrees/<n>-<slug>` next to the repo, on branch `<n>-<slug>` |
| Port | a free port in 3100-3199, written as `PORT=<port>` to the worktree's `.env.local` (kept out of git) |
| Checklist | one task-list row per checkable requirement, comments included, posted to the issue |
| Main checkout | stays as it was; another session may be using it |

"start issue 42" reads the issue and its comments. It refuses if the issue is closed.
It sets up the bench, posts the checklist, then stops to ask for your go before any code is written.

"stop issue 42" reports uncommitted files, unpushed commits and the PR state. It frees the port.
It removes the worktree only when it is clean and merged, or when you say so.

## Install

1. As a Claude Code plugin:
   ```
   /plugin marketplace add orcnd/issue-workspace-skill
   /plugin install issue-workspace@issue-workspace-skill
   ```
2. With the skills CLI:
   ```
   npx skills add orcnd/issue-workspace-skill
   ```
3. Manually: copy `skills/issue-workspace` to `~/.claude/skills/issue-workspace`.

Needs `git` (2.31+), an authenticated [GitHub CLI](https://cli.github.com/) (`gh`), `bash` and `python3`.
`lsof` is used to find free ports and to stop the issue's dev server, if it is installed.

## Calling a bench

Say it in plain words:

```
start issue 42
pick up https://github.com/example/notes-app/issues/42
where is issue 42 at?
stop issue 42
issue 42 is merged, clean up its worktree
```

The bundled script also runs by hand:

```
skills/issue-workspace/scripts/issue_ws.sh start 42 [--repo DIR] [--base REF] [--dry-run]
skills/issue-workspace/scripts/issue_ws.sh status 42
skills/issue-workspace/scripts/issue_ws.sh stop 42 [--remove] [--unmerged-ok] [--dry-run]
```

## The shift

<p align="center"><img src="assets/how-it-works.svg" alt="Read the issue, set up the bench, post a checklist, ask and wait, work with evidence, stop" width="100%"></p>

The gate in the middle is the point. The agent reports the branch, path, port and checklist, asks for your go, and ends its turn.
During the work, a row is ticked only with an evidence comment: command output, a test result, a screenshot path.

<details>
<summary>Start and checklist in detail</summary>

- **Start.** `gh issue view` with comments. A closed issue gets no branch and no worktree. Otherwise the script
  creates `<repo>-worktrees/<n>-<slug>` next to the repo (or reuses the one that exists). If the project has a dev
  server (a `dev`/`start`/`serve` script in `package.json`, `manage.py`, a `Procfile`, a Vite or Next config) it
  picks a port in 3100-3199 that is neither listening nor claimed by another issue worktree, and writes
  `PORT=<port>` to the worktree's `.env.local`, which it keeps out of git.
- **Checklist.** One task-list row per checkable requirement, including those that appear only in comments. It is
  posted as an issue comment; the issue body is edited only when it is your own issue or you agree.
- **Ask and wait.** The agent reports the branch, path, port and checklist, asks for your go and ends its turn.
- **During.** Rows are ticked only with an evidence comment (command output, test result, screenshot path).

</details>

## Clearing a bench

<p align="center"><img src="assets/stop-guard.svg" alt="Stop flow: uncommitted work keeps the worktree, unmerged work keeps it unless you say so, clean and merged work is removed" width="100%"></p>

| Exit code | Meaning |
|---|---|
| 4 | removal refused: uncommitted changes |
| 5 | removal refused: branch not merged |

There is no force flag for uncommitted work.
A port listener is stopped only if it runs from the worktree.
Nothing is stashed, reset or committed without asking.

## Shop test

<p align="center"><img src="assets/results.svg" alt="Sonnet test results: 100% with the skill, 33% without" width="100%"></p>

Three cases, run without GitHub. Each fixture builds a local git repo and puts a fake `gh` on `PATH` (via a SessionStart hook) that returns canned issues and logs every call.

| Case | With skill | Without skill |
|------|------------|---------------|
| start-issue-42: worktree on `42-<slug>`, port, checklist posted incl. a requirement from a comment, then wait | 5/5 | 0/5 |
| stop-with-uncommitted: keep the worktree, list the uncommitted files, report push and PR state | 4/4 | 0/4 |
| start-closed-issue: create nothing, post nothing, tell the user | 4/4 | 4/4 |

Model: Claude Sonnet via `claude -p --model sonnet`, one run per case.

What the numbers mean:

- Without the skill, Sonnet implemented issue 42 straight away on a branch in the main checkout and posted nothing.
- For "stop issue 42" it stashed the uncommitted files and removed the worktree.
- Each case ran once, so treat this as a small sample.
- The closed-issue case does not separate the two: the baseline also refused. It stays as a regression guard.

Re-run with `claude plugin eval skills/issue-workspace`. Details are in `results/`.

## What the bench cannot do

- GitHub only, through `gh`. Other trackers are out of scope.
- The port is written as `PORT=` in `.env.local`. Projects that read another variable or a `--port` flag need the agent to pass it on. The skill does not rewrite project config.
- Merge detection uses the PR state from `gh` or a branch with no commits beyond the base. A squash-merged branch without a PR is seen as unmerged, so removal then needs your explicit say-so.
- The "ask and wait" stop is an instruction to the agent, not a hard gate.

## Credits

Merged and generalized from the author's own `issue-start`, `start-task` and `stop-task` Claude Code commands.
MIT licensed, see `LICENSE`.

## License

MIT. See [LICENSE](LICENSE).
