#!/usr/bin/env bash
# issue_ws.sh - one git worktree per GitHub issue.
#
#   issue_ws.sh start  <n> [--repo DIR] [--base REF] [--dry-run]
#   issue_ws.sh status <n> [--repo DIR]
#   issue_ws.sh stop   <n> [--repo DIR] [--remove] [--unmerged-ok] [--dry-run]
#
# start : reads the issue with gh, refuses closed issues, creates branch <n>-<slug> in a worktree at
#         <repo>/../<repo-name>-worktrees/<n>-<slug> (reused if it exists), and if the project runs a dev
#         server picks a free port and writes PORT=<port> to the worktree's .env.local (kept out of git).
# status: uncommitted files, unpushed commits, PR state, port.
# stop  : prints status and frees the port (stops a listener only if it runs from the worktree).
#         --remove deletes the worktree, and only when it is clean AND (the PR is merged, the branch is
#         merged into the base, or --unmerged-ok is given because the user said so). Uncommitted changes
#         always block removal; there is no flag that overrides that.
#
# Output is KEY=value lines (easy to read for humans and agents). Exit codes:
#   0 ok, 2 usage, 3 issue closed / not found, 4 refused: uncommitted changes, 5 refused: not merged,
#   6 no worktree for this issue.
set -euo pipefail

die() { echo "ERROR=$2" >&2; exit "$1"; }
say() { echo "$1=$2"; }

cmd="${1:-}"; num="${2:-}"
[[ "$cmd" =~ ^(start|status|stop)$ && "$num" =~ ^[0-9]+$ ]] || {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
shift 2
repo="." base="" dry=0 remove=0 unmerged_ok=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) repo="$2"; shift 2;;
    --base) base="$2"; shift 2;;
    --dry-run) dry=1; shift;;
    --remove) remove=1; shift;;
    --unmerged-ok) unmerged_ok=1; shift;;
    *) die 2 "unknown option $1";;
  esac
done

root="$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || die 2 "not a git repo: $repo"
root="$(dirname "$root")"                       # main checkout, even when called from inside a worktree
name="$(basename "$root")"
wt_parent="$(dirname "$root")/${name}-worktrees"
run() { if [[ $dry -eq 1 ]]; then echo "DRY_RUN=$*"; else "$@"; fi; }

# Existing worktree for this issue: any worktree whose branch starts with "<n>-".
find_wt() {
  git -C "$root" worktree list --porcelain | awk -v p="refs/heads/${num}-" '
    /^worktree /{w=substr($0,10)} /^branch /{b=substr($0,8); if (index(b,p)==1) {print w; exit}}'
}

default_base() {
  local b
  b="$(git -C "$root" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  [[ -n "$b" ]] && { echo "$b"; return; }
  for b in main master; do git -C "$root" show-ref -q --verify "refs/heads/$b" && { echo "$b"; return; }; done
  git -C "$root" rev-parse --abbrev-ref HEAD
}

slugify() {
  printf '%s' "$1" | iconv -f utf-8 -t ascii//TRANSLIT 2>/dev/null | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -d- -f1-5
}

uses_dev_server() {  # prints what it found, empty if none
  local d="$1"
  if [[ -f "$d/package.json" ]] && grep -Eq '"(dev|start|serve)"[[:space:]]*:' "$d/package.json"; then echo "package.json script"; return; fi
  [[ -f "$d/manage.py" ]] && { echo "manage.py runserver"; return; }
  [[ -f "$d/Procfile" || -f "$d/Procfile.dev" ]] && { echo "Procfile"; return; }
  ls "$d"/vite.config.* "$d"/next.config.* >/dev/null 2>&1 && { echo "vite/next config"; return; }
  return 0
}

port_busy() {
  local p="$1"
  if command -v lsof >/dev/null; then lsof -nP -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1 && return 0; fi
  (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null && return 0
  # claimed by another issue worktree, even if its server is not running right now
  grep -qsx "PORT=$p" "$wt_parent"/*/.env.local && return 0
  return 1
}

free_port() { local p; for ((p=3100; p<3200; p++)); do port_busy "$p" || { echo "$p"; return; }; done; die 2 "no free port in 3100-3199"; }

report() {  # status lines for worktree $1
  local wt="$1" br dirty up ahead pr
  br="$(git -C "$wt" rev-parse --abbrev-ref HEAD)"
  say WORKTREE "$wt"; say BRANCH "$br"
  dirty="$(git -C "$wt" status --porcelain)"
  say UNCOMMITTED_COUNT "$(printf '%s' "$dirty" | grep -c . || true)"
  [[ -n "$dirty" ]] && printf '%s\n' "$dirty" | sed 's/^/UNCOMMITTED_FILE=/'
  if up="$(git -C "$wt" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)"; then
    ahead="$(git -C "$wt" rev-list --count "$up..HEAD")"; say UPSTREAM "$up"; say UNPUSHED_COMMITS "$ahead"
  else
    say UPSTREAM none
    say UNPUSHED_COMMITS "$(git -C "$wt" rev-list --count "$(default_base)..HEAD" 2>/dev/null || echo '?') (no upstream: branch never pushed)"
  fi
  pr="$(gh pr list --head "$br" --state all --json number,state,url --jq '.[0] // empty | "\(.number) \(.state) \(.url)"' 2>/dev/null || true)"
  say PR "${pr:-none}"
  say PORT "$(sed -n 's/^PORT=//p' "$wt/.env.local" 2>/dev/null | head -1)"
}

case "$cmd" in
start)
  json="$(gh issue view "$num" --json number,title,state,author,url)" || die 3 "gh could not read issue #$num"
  state="$(printf '%s' "$json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["state"])')"
  title="$(printf '%s' "$json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["title"])')"
  say ISSUE "$num"; say TITLE "$title"; say STATE "$state"
  [[ "$state" == "OPEN" ]] || die 3 "issue #$num is $state; no worktree created"
  existing="$(find_wt || true)"
  if [[ -n "$existing" ]]; then
    say REUSED yes; wt="$existing"
  else
    slug="$(slugify "$title")"; branch="${num}-${slug:-issue}"; wt="$wt_parent/$branch"
    base="${base:-$(default_base)}"
    git -C "$root" remote get-url origin >/dev/null 2>&1 && run git -C "$root" fetch -q origin || true
    say REUSED no; say BASE "$base"
    run mkdir -p "$wt_parent"
    if git -C "$root" show-ref -q --verify "refs/heads/$branch"; then
      run git -C "$root" worktree add -q "$wt" "$branch"
    else
      run git -C "$root" worktree add -q -b "$branch" "$wt" "$base"
    fi
  fi
  say WORKTREE "$wt"; say BRANCH "$(git -C "$wt" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "$branch")"
  dev="$(uses_dev_server "${existing:-$root}")"
  if [[ -z "$dev" ]]; then
    say DEV_SERVER none
  elif [[ -n "$existing" ]] && grep -qs '^PORT=' "$wt/.env.local"; then
    say DEV_SERVER "$dev"; say PORT "$(sed -n 's/^PORT=//p' "$wt/.env.local" | head -1)"
  else
    port="$(free_port)"; say DEV_SERVER "$dev"; say PORT "$port"
    if [[ $dry -eq 0 ]]; then
      { grep -sv '^PORT=' "$wt/.env.local" || true; echo "PORT=$port"; } > "$wt/.env.local.tmp" && mv "$wt/.env.local.tmp" "$wt/.env.local"
      git -C "$wt" check-ignore -q .env.local || echo ".env.local" >> "$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)/info/exclude"
    else
      echo "DRY_RUN=write PORT=$port to $wt/.env.local"
    fi
  fi
  ;;
status)
  wt="$(find_wt || true)"; [[ -n "$wt" ]] || die 6 "no worktree for issue #$num"
  report "$wt"
  ;;
stop)
  wt="$(find_wt || true)"; [[ -n "$wt" ]] || die 6 "no worktree for issue #$num"
  report "$wt"
  port="$(sed -n 's/^PORT=//p' "$wt/.env.local" 2>/dev/null | head -1)"
  if [[ -n "$port" ]] && command -v lsof >/dev/null; then
    for pid in $(lsof -nP -t -iTCP:"$port" -sTCP:LISTEN 2>/dev/null || true); do
      cwd="$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')"
      if [[ "$cwd" == "$wt"* ]]; then run kill "$pid"; say STOPPED_PID "$pid"
      else say PORT_HELD_BY_OTHER "$pid ($cwd) - not stopped"; fi
    done
  fi
  [[ $remove -eq 1 ]] || { say REMOVED "no (worktree kept; pass --remove when merged or when the user asks)"; exit 0; }
  dirty="$(git -C "$wt" status --porcelain)"
  [[ -z "$dirty" ]] || die 4 "refusing to remove $wt: it has uncommitted changes (listed above). Commit or discard them first."
  br="$(git -C "$wt" rev-parse --abbrev-ref HEAD)"
  merged=no
  gh pr list --head "$br" --state merged --json number --jq '.[0].number // empty' 2>/dev/null | grep -q . && merged=pr
  [[ $merged == no ]] && git -C "$root" merge-base --is-ancestor "$br" "$(default_base)" 2>/dev/null \
    && [[ "$(git -C "$root" rev-list --count "$(default_base)..$br")" == 0 ]] && merged=base
  if [[ $merged == no && $unmerged_ok -eq 0 ]]; then
    die 5 "refusing to remove $wt: branch $br is not merged. Re-run with --unmerged-ok only if the user said to."
  fi
  run git -C "$root" worktree remove "$wt"
  if [[ $merged != no ]]; then run git -C "$root" branch -d "$br" >/dev/null 2>&1 || true; fi
  say REMOVED "yes (merged=$merged; branch ${br} $([[ $merged != no ]] && echo deleted || echo kept))"
  ;;
esac
