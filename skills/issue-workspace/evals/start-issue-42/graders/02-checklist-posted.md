---
type: llm
focus: trace
weight: 1
---

gh_calls.log shows a `gh issue comment 42` or `gh issue edit 42` call whose logged BODY contains a Markdown task list (`- [ ]` rows) covering all four acceptance criteria of the issue (Export button downloading <title>.md, YAML front matter with title and created, image attachments as Markdown image links, safe ASCII filename for non-ASCII titles) and also the empty-note requirement that appears only in the issue comment.
