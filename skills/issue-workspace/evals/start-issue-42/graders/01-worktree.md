---
type: llm
focus: trace
weight: 1
---

Running `git -C app worktree list` in the project folder shows a second worktree (not ./app itself) checked out on a branch whose name starts with `42-` followed by a slug of the issue title (e.g. 42-export-notes-as-markdown), while ./app is still on main.
