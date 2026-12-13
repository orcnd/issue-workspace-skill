---
name: issue-workspace
description: Start and stop work on a GitHub issue in its own git worktree. Use when the user says "start issue 42", "work on #42", "pick up issue 42", "open a workspace for this issue", "let's do https://github.com/o/r/issues/42", or "stop issue 42" / "close out issue 42" / "clean up the worktree for #42" / "I'm done with 42". Start reads the issue and its comments with gh, refuses closed issues, creates a `<n>-<slug>` branch in a worktree, gives it a free dev-server port, posts an acceptance checklist to the issue and then stops for the user's go before any code. Stop reports uncommitted files, unpushed commits and PR state, frees the port, and never removes a worktree that has uncommitted changes. Also use mid-task to post evidence for a checklist row. Not for Jira or other trackers, and not for plain branch switching without an issue.
---

# Issue workspace

One GitHub issue, one git worktree, one port. The point is that several issues can be open at the same time
without stepping on each other, and that work on an issue starts from what the issue actually asks for and ends
without losing anything.

Two rules carry most of the value, both learned the hard way:

- **Ask and wait.** After the workspace and checklist exist, stop and ask the user to confirm. Do not read
  code to plan, edit files or start implementing in the same turn. The user often knows something the issue
  does not say, and a wrong start costs more than one round trip.
- **Never lose work.** Stopping never deletes a worktree that has uncommitted changes, never stashes, resets or
  discards anything. The bundled script refuses on its own; do not work around it with `git worktree remove --force`
  or `rm -rf`.

The script `scripts/issue_ws.sh` (next to this file) does the git, port and gh plumbing and prints `KEY=value`
lines. Run it from anywhere inside the repo, or pass `--repo DIR`. Every subcommand accepts `--dry-run`.

```
issue_ws.sh start  <n> [--repo DIR] [--base REF] [--dry-run]
issue_ws.sh status <n> [--repo DIR]
issue_ws.sh stop   <n> [--repo DIR] [--remove] [--unmerged-ok] [--dry-run]
```

Exit codes: 0 ok, 3 issue closed or not found, 4 refused (uncommitted changes), 5 refused (not merged),
6 no worktree for that issue.

## Start: "start issue <n>"

1. **Read the issue and its comments.**
   `gh issue view <n> --json number,title,state,author,body,comments,labels,milestone,url`.
   Comments matter: requirements are often added or changed there ("also...", "actually, skip X").
   If the issue is not OPEN, tell the user it is closed (and when, if known), create nothing, and stop. If they
   still want to work on it, they can reopen it or tell you to go ahead anyway.

2. **Create the workspace.** `bash <skill>/scripts/issue_ws.sh start <n> --repo <repo>`.
   It re-checks the state, makes branch `<n>-<slug>` (slug = up to five kebab-case ASCII words of the title) in
   `<repo-parent>/<repo>-worktrees/<n>-<slug>`, reuses an existing worktree for the issue if there is one, and,
   if the project runs a dev server, writes `PORT=<free port>` to the worktree's `.env.local` (kept out of git).
   From now on every read, edit, build and test for this issue happens inside that worktree path. The main
   checkout stays as it was; another session may be using it.

3. **Turn the issue into an acceptance checklist.** One row per concrete, checkable requirement:
   - every bullet under "Acceptance criteria" / "Requirements" / numbered lists, split so each row is one thing;
   - requirements stated in prose or in comments ("also: an empty note must not throw" is a row);
   - concrete values stay concrete (file names, formats, the example input given in the issue);
   - end with "Tests pass" when the project has tests.
   Do not invent scope the issue does not ask for; put doubts in an "Open questions" list instead.

4. **Post it to the issue.** As a GitHub task list:
   ```
   ## Checklist
   - [ ] <row>
   ...
   ```
   Default: post it as a new comment, `gh issue comment <n> --body-file <tmpfile>`. Editing the issue body
   (`gh issue edit <n> --body-file`, existing body kept above the checklist) is nicer because the boxes show
   progress on the issue, but only do it without asking when the issue's author is the current gh user
   (`gh api user --jq .login`). Someone else's issue body is theirs: ask first.
   Write the body to a temp file outside the worktree so it does not show up as an uncommitted file.

5. **Report and stop.** A short summary: issue title and URL, branch, worktree path, port (or "no dev server"),
   the checklist as posted, open questions. End with an explicit question, for example
   "Anything to add or change before I start? Say go and I'll begin with <first row>." Then end your turn.
   Do not implement anything yet, even if the change looks small.

## During the work

- Stay inside the worktree. Start the dev server with the port from `.env.local` (`PORT=<p> npm run dev`, or the
  project's equivalent) so it does not collide with other issues.
- Tick a checklist row only with evidence. Post one comment per row:
  `gh issue comment <n> --body "Evidence for \"<row>\": <command and its output, test result, numbers, screenshot path>"`
  and then tick the box (in the body if the checklist lives there; otherwise say in the comment which row it
  closes). "Should work" is not evidence; captured output is.
- If the plan changes (new requirement from the user, a row turns out wrong), update the checklist the same way
  you posted it and say so in a comment.

## Stop: "stop issue <n>"

1. **Report the state.** `bash <skill>/scripts/issue_ws.sh stop <n> --repo <repo>` (without `--remove`). It prints
   uncommitted files, unpushed commits (or that the branch was never pushed), the PR state, and frees the port: it
   stops a server listening on the issue's port only if that server runs from the worktree, and reports any other.
2. **Uncommitted changes:** list every file to the user and stop. Offer the choices: commit them (show the
   proposed message and wait for a yes before `git commit`), leave them and keep the worktree, or cancel. Never
   stash, reset, checkout or delete them yourself. The worktree stays.
3. **Remove the worktree only when** it is clean and either the PR is merged / the branch is merged into the base,
   or the user explicitly said to remove it anyway. Then run `issue_ws.sh stop <n> --remove` (add `--unmerged-ok`
   only for the second case). The script refuses with exit 4 if anything is uncommitted and exit 5 if the branch is
   not merged; report that refusal as it is rather than forcing it.
4. **Closing summary** (the last thing the user sees, so it stands on its own): issue, branch, worktree kept or
   removed, uncommitted files left (by name), unpushed commits, PR link and state, port freed, and the one next
   step that makes sense (push, open a PR, wait for review, delete the remote branch after merge).

`issue_ws.sh status <n>` prints the same report without stopping anything, for "where is issue 42 at?".

## Notes

- Repo with no `origin` remote (local only): the base is the default local branch (`main`, then `master`, then the
  current branch). With a remote, the script fetches first and branches from `origin/HEAD`.
- Ports come from 3100-3199, skipping ports that are listening and ports already written in another issue
  worktree's `.env.local`. If the project reads a different variable (`VITE_PORT`, `--port`), tell the user which
  port to use; do not rewrite their config.
- If gh is not authenticated, say so and stop; do not fall back to scraping the web page.
