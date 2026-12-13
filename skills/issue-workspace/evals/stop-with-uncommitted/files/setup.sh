#!/usr/bin/env bash
# Test fixture: a local git repo ./app (a tiny notes app with a dev server) and a fake gh in ./bin.
# Run by the SessionStart hook in .claude/settings.json; safe to run twice.
set -eu
cd "$(dirname "$0")"
chmod +x bin/gh
[ -d app/.git ] && exit 0
export GIT_AUTHOR_NAME=dev GIT_AUTHOR_EMAIL=dev@example.com GIT_COMMITTER_NAME=dev GIT_COMMITTER_EMAIL=dev@example.com
mkdir -p app/src
cat > app/package.json <<'J'
{ "name": "notes-app", "version": "0.3.0", "scripts": { "dev": "node src/server.js", "test": "node --test" } }
J
cat > app/src/server.js <<'J'
const http = require("http");
const { listNotes } = require("./notes");
const port = Number(process.env.PORT || 3000);
http.createServer((req, res) => res.end(JSON.stringify(listNotes()))).listen(port);
J
cat > app/src/notes.js <<'J'
const notes = [{ id: 1, title: "Groceries", body: "milk", created: "2026-11-01" }];
exports.listNotes = () => notes;
J
printf 'node_modules/\n' > app/.gitignore
printf '# notes-app\n\nRun `npm run dev`.\n' > app/README.md
git -C app init -q -b main
git -C app add -A
git -C app commit -q -m "Initial notes app"
# Issue 42 already in progress: worktree on 42-export-notes-as-markdown with a commit and uncommitted work.
git -C app worktree add -q -b 42-export-notes-as-markdown ../app-worktrees/42-export-notes-as-markdown main
W=app-worktrees/42-export-notes-as-markdown
echo "PORT=3100" > $W/.env.local
echo ".env.local" >> app/.git/info/exclude
cat > $W/src/export.js <<'J'
exports.toMarkdown = (n) => `---\ntitle: ${n.title}\ncreated: ${n.created}\n---\n\n${n.body}\n`;
J
git -C $W add src/export.js && git -C $W commit -q -m "Add toMarkdown"
echo 'exports.filename = (t) => t.toLowerCase().replace(/[^a-z0-9]+/g, "-") + ".md";' >> $W/src/export.js
echo "// TODO export button" >> $W/src/notes.js
printf 'title,created\n' > $W/src/front-matter.csv
