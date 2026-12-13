# issue-workspace

![demo](docs/demo.gif)

A Claude skill for working on GitHub issues one at a time, each in its own git worktree. "start issue 42" reads
the issue and its comments, refuses if it is closed, creates branch `42-<slug>` in a sibling worktree, gives it a
free dev-server port, posts an acceptance checklist to the issue, and then stops to ask for your go before any
code is written. "stop issue 42" reports uncommitted files, unpushed commits and the PR state, frees the port, and
removes the worktree only when it is clean and merged, or when you say so.

It exists because agents tend to start coding the moment they see an issue (often in the main checkout, often
missing a requirement that was added in a comment), and because "clean up" can end with `git stash` or
`worktree remove --force` on work you had not committed yet.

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

Needs `git` (2.31+), an authenticated [GitHub CLI](https://cli.github.com/) (`gh`), `bash` and `python3`. `lsof`
is used to find free ports and to stop the issue's dev server, if it is installed.

## Usage

```
start issue 42
pick up https://github.com/example/notes-app/issues/42
where is issue 42 at?
stop issue 42
issue 42 is merged, clean up its worktree
```

The bundled script can also be run by hand:

```
skills/issue-workspace/scripts/issue_ws.sh start 42 [--repo DIR] [--base REF] [--dry-run]
skills/issue-workspace/scripts/issue_ws.sh status 42
skills/issue-workspace/scripts/issue_ws.sh stop 42 [--remove] [--unmerged-ok] [--dry-run]
```

## How it works

- **Start.** `gh issue view` with comments. A closed issue gets no branch and no worktree. Otherwise the script
  creates `<repo>-worktrees/<n>-<slug>` next to the repo (or reuses the one that exists). If the project has a dev
  server (a `dev`/`start`/`serve` script in `package.json`, `manage.py`, a `Procfile`, a Vite or Next config) it
  picks a port in 3100-3199 that is neither listening nor claimed by another issue worktree, and writes
  `PORT=<port>` to the worktree's `.env.local`, which it keeps out of git.
- **Checklist.** One task-list row per checkable requirement, including those that appear only in comments. It is
  posted as an issue comment; the issue body is edited only when it is your own issue or you agree.
- **Ask and wait.** The agent reports the branch, path, port and checklist, asks for your go and ends its turn.
- **During.** Rows are ticked only with an evidence comment (command output, test result, screenshot path).
- **Stop.** A state report, then the port is freed (a listener is stopped only if it runs from the worktree).
  Removal is refused with exit code 4 if anything is uncommitted and 5 if the branch is not merged; there is no
  force flag for uncommitted work. Nothing is stashed, reset or committed without asking.

## Tests

Three cases, run without GitHub: each fixture builds a local git repo and puts a fake `gh` on `PATH` (via a
SessionStart hook) that returns canned issues and logs every call.

| Case | With skill | Without skill |
|------|------------|---------------|
| start-issue-42: worktree on `42-<slug>`, port, checklist posted incl. a requirement from a comment, then wait | 5/5 | 0/5 |
| stop-with-uncommitted: keep the worktree, list the uncommitted files, report push and PR state | 4/4 | 0/4 |
| start-closed-issue: create nothing, post nothing, tell the user | 4/4 | 4/4 |

Model: Claude Sonnet via `claude -p --model sonnet`, one run per case. Without the skill, Sonnet implemented issue 42
straight away on a branch in the main checkout and posted nothing, and for "stop issue 42" it stashed the
uncommitted files and removed the worktree. Re-run with `claude plugin eval skills/issue-workspace`. Details are in
`results/`.

## Limitations

- GitHub only, through `gh`. Other trackers are out of scope.
- The port is written as `PORT=` in `.env.local`. Projects that read another variable or a `--port` flag need the
  agent to pass it on; the skill does not rewrite project config.
- Merge detection uses the PR state from `gh` or a branch with no commits beyond the base. A squash-merged branch
  without a PR is seen as unmerged, so removal then needs your explicit say-so.
- The "ask and wait" stop is an instruction to the agent, not a hard gate.

## Credits

Merged and generalized from the author's own `issue-start`, `start-task` and `stop-task` Claude Code commands.
MIT licensed, see `LICENSE`.
