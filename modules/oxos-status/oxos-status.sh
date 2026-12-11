# Daily OXOS work status: gathers git + GitHub facts about mcx-monorepo, then
# has Claude turn them into a short briefing. Read-only against the repo apart
# from `git fetch`; never pushes, comments or edits tickets.
#
# Usage: oxos-status [run|force|show|data]
#   run    (default) build today's report unless one already exists
#   force  rebuild today's report
#   show   print the latest report
#   data   print the latest raw data bundle

set -euo pipefail

repo="${OXOS_STATUS_REPO:-$HOME/dev/mcx-monorepo}"
out_dir="${XDG_STATE_HOME:-$HOME/.local/state}/oxos-status"
prompt_file="${OXOS_STATUS_PROMPT:?OXOS_STATUS_PROMPT not set}"
me="$(gh api user --jq .login 2>/dev/null || echo mathbrook)"
# How far back the team sections look, and how many items each may list.
# Override per run: OXOS_STATUS_TEAM_DAYS=7 oxos-status force
team_days="${OXOS_STATUS_TEAM_DAYS:-3}"
team_max="${OXOS_STATUS_TEAM_MAX:-40}"
team_since="$(date -d "$team_days days ago" --iso-8601=seconds)"

today="$(date +%F)"
report="$out_dir/$today.md"
data="$out_dir/$today.data.md"
mkdir -p "$out_dir"

cmd="${1:-run}"
case "$cmd" in
  show) exec cat "$out_dir/latest.md" ;;
  data) exec cat "$out_dir/latest.data.md" ;;
  run) [ -s "$report" ] && exit 0 ;;
  force) ;;
  *) echo "usage: oxos-status [run|force|show|data]" >&2; exit 2 ;;
esac

prev="$(find "$out_dir" -maxdepth 1 -name '????-??-??.md' ! -name "$today.md" | sort | tail -1)"
since="$(date -d '2 days ago' --iso-8601=seconds)"
if [ -n "$prev" ]; then
  since="$(date -r "$prev" --iso-8601=seconds)"
fi

cd "$repo"

# PR checks rolled up to counts, e.g. "SUCCESS=33 FAILURE=2".
checks_jq='[.statusCheckRollup[]? | (.conclusion // .state // .status)]
  | group_by(.) | map("\(.[0])=\(length)") | join(" ")'

collect() (
  # `| head` closes pipes early; that SIGPIPE is not a failure here.
  set +o pipefail
  echo "# Raw status data, $(date '+%a %F %H:%M')"
  echo
  echo "GitHub user: $me. Previous report: ${prev:-none}. Activity window starts: $since"
  echo

  echo "## Fetch"
  if timeout 90 git fetch --prune --quiet origin 2>&1; then
    echo "git fetch origin: ok"
  else
    echo "git fetch origin: FAILED, remote refs may be stale"
  fi
  echo

  echo "## Current checkout"
  echo "branch: $(git branch --show-current)"
  echo

  echo "## Local branches (committed in the last 45 days)"
  echo "branch | upstream | ahead/behind upstream | commits on no remote branch | nearest local parent (+commits) | last commit | subject"
  local cutoff branches b p n best bestn up unpushed
  cutoff="$(date -d '45 days ago' +%s)"
  branches="$(git for-each-ref --format='%(committerdate:unix) %(refname:short)' refs/heads \
    | awk -v c="$cutoff" '$1 >= c {print $2}')"
  for b in $branches; do
    best="origin/main"
    bestn="$(git rev-list --count "origin/main..$b")"
    for p in $branches; do
      [ "$p" = "$b" ] && continue
      git merge-base --is-ancestor "$p" "$b" 2>/dev/null || continue
      n="$(git rev-list --count "$p..$b")"
      if [ "$n" -gt 0 ] && [ "$n" -lt "$bestn" ]; then best="$p"; bestn="$n"; fi
    done
    up="$(git rev-parse --abbrev-ref "$b@{u}" 2>/dev/null || echo NONE)"
    unpushed="$(git rev-list --count "$b" --not --remotes=origin)"
    echo "$b | $up | $(git for-each-ref --format='%(upstream:track)' "refs/heads/$b") | $unpushed | $best (+$bestn) | $(git log -1 --format='%cs | %s' "$b")"
  done
  echo
  echo "Older local branches (not analysed): $(git for-each-ref --format='%(committerdate:unix) %(refname:short)' refs/heads \
    | awk -v c="$cutoff" '$1 < c {print $2}' | tr '\n' ' ')"
  echo

  echo "## Worktrees with uncommitted changes"
  git worktree list --porcelain | awk '/^worktree /{print $2}' | while read -r w; do
    [ -d "$w" ] || continue
    n="$(git -C "$w" status --porcelain 2>/dev/null | wc -l)"
    [ "$n" -gt 0 ] && echo "$w [$(git -C "$w" branch --show-current)]: $n changed/untracked paths: $(git -C "$w" status --porcelain | head -5 | awk '{print $2}' | tr '\n' ' ')"
  done
  echo "stashes: $(git stash list | wc -l)"
  echo

  echo "## My open PRs"
  gh pr list --author "@me" --state open --limit 50 \
    --json number,title,headRefName,baseRefName,isDraft,reviewDecision,mergeable,statusCheckRollup,updatedAt,reviewRequests \
    | jq -r ".[] | \"#\(.number) \(.headRefName) -> \(.baseRefName) | draft=\(.isDraft) | review=\(if (.reviewDecision // \"\") == \"\" then \"none\" else .reviewDecision end) | mergeable=\(.mergeable) | reviewers requested: \([.reviewRequests[]? | .login // .name] | join(\",\")) | updated \(.updatedAt[:10]) | checks: \($checks_jq) | \(.title)\""
  echo

  echo "## Comments and reviews by others on my open PRs since $since"
  gh pr list --author "@me" --state open --limit 50 --json number --jq '.[].number' | while read -r pr; do
    gh pr view "$pr" --json comments,reviews \
      | jq -r --arg s "$since" --arg me "$me" --arg pr "$pr" '
          [(.comments[]? | {at: .createdAt, who: .author.login, kind: "comment", body}),
           (.reviews[]? | {at: .submittedAt, who: .author.login, kind: .state, body})]
          | map(select(.at > $s and .who != $me))
          | .[] | "#\($pr) \(.at[:16]) \(.who) \(.kind): \(.body | gsub("\\s+"; " ") | .[:300])"'
    gh api "repos/{owner}/{repo}/pulls/$pr/comments" --paginate \
      | jq -r --arg s "$since" --arg me "$me" --arg pr "$pr" '
          .[] | select(.created_at > $s and .user.login != $me)
          | "#\($pr) \(.created_at[:16]) \(.user.login) inline on \(.path): \(.body | gsub("\\s+"; " ") | .[:300])"'
  done
  echo

  echo "## PRs waiting for my review"
  gh pr list --search "review-requested:@me" --state open --limit 30 \
    --json number,title,author,updatedAt,isDraft \
    | jq -r '.[] | "#\(.number) by \(.author.login) | draft=\(.isDraft) | updated \(.updatedAt[:10]) | \(.title)"'
  echo

  echo "## My PRs merged or closed since $since"
  gh pr list --author "@me" --state closed --limit 20 --json number,title,state,closedAt,baseRefName \
    | jq -r --arg s "$since" '.[] | select(.closedAt > $s) | "#\(.number) \(.state) into \(.baseRefName) \(.closedAt[:10]) | \(.title)"'
  echo

  echo "## Team: others' open PRs updated in the last $team_days days (max $team_max, newest first)"
  echo "areas = top-level dirs touched; FW = touches mc2-firmware/mc3-firmware"
  gh pr list --state open --limit 200 \
    --json number,title,author,updatedAt,createdAt,isDraft,reviewDecision,baseRefName,headRefName,files,statusCheckRollup \
    | jq -r --arg s "$team_since" --arg me "$me" --argjson max "$team_max" "
        [.[] | select(.updatedAt > \$s and .author.login != \$me)] | sort_by(.updatedAt) | reverse | .[:\$max] | .[]
        | ([.files[]?.path | split(\"/\")[0]] | unique) as \$areas
        | \"#\(.number) by \(.author.login) | \(.headRefName) -> \(.baseRefName) | draft=\(.isDraft) | review=\(if (.reviewDecision // \"\") == \"\" then \"none\" else .reviewDecision end) | opened \(.createdAt[:10]) updated \(.updatedAt[:10]) | checks: \($checks_jq) | areas: \(\$areas | join(\",\"))\(if any(\$areas[]; test(\"^(mc2|mc3)-firmware\$\")) then \" | FW\" else \"\" end) | \(.title)\""
  echo

  echo "## Team: others' PRs merged in the last $team_days days (max $team_max)"
  gh pr list --state merged --limit 100 --json number,title,author,mergedAt,baseRefName \
    | jq -r --arg s "$team_since" --arg me "$me" --argjson max "$team_max" '
        [.[] | select(.mergedAt > $s and .author.login != $me)] | .[:$max] | .[]
        | "#\(.number) by \(.author.login) into \(.baseRefName) \(.mergedAt[:10]) | \(.title)"'
  echo

  echo "## Team: others' remote branches with commits in the last $team_days days and no open PR (max $team_max)"
  local pr_heads my_email
  pr_heads="$(gh pr list --state open --limit 200 --json headRefName --jq '.[].headRefName')"
  my_email="$(git config user.email || true)"
  git for-each-ref --sort=-committerdate refs/remotes/origin \
    --format='%(committerdate:unix)|%(refname:lstrip=3)|%(authoremail:trim)|%(authorname)|%(committerdate:short)|%(subject)' \
    | awk -F'|' -v c="$(date -d "$team_days days ago" +%s)" -v me="$my_email" '$1 >= c && $2 != "HEAD" && $2 != "main" && $2 !~ /^release\// && $3 != me' \
    | while IFS='|' read -r _ b _ who when subj; do
        grep -qxF "$b" <<<"$pr_heads" && continue
        echo "$b | $who | $when | $subj"
      done | head -"$team_max"
  echo

  echo "## origin/main since $since"
  git log origin/main --since="$since" --format='%h %cs %an: %s' | head -40
  echo "files touched under mc2-firmware/mc3-firmware/.circleci on main in that window:"
  git log origin/main --since="$since" --name-only --format= -- mc2-firmware mc3-firmware .circleci | sort -u | head -30
  echo

  echo "## Release branches and latest daily tags"
  git for-each-ref --sort=-committerdate --count=4 --format='%(refname:short) %(committerdate:short)' refs/remotes/origin/release
  git tag -l "v20*-db" --sort=-v:refname | head -3
)

collect >"$data" 2>&1 || echo "(collection stopped early: exit $?)" >>"$data"
ln -sfn "$data" "$out_dir/latest.data.md"

# Claude may only read files and search Jira; anything else is refused in
# print mode, so the briefing can't push, comment or change tickets.
if claude -p "$(cat "$prompt_file")

Data bundle: $data
Previous report: ${prev:-none}" \
  --allowedTools Read \
  mcp__atlassian__searchJiraIssuesUsingJql \
  mcp__claude_ai_Atlassian_MCP__searchJiraIssuesUsingJql \
  --add-dir "$out_dir" "$HOME/.claude/plans" \
  --no-session-persistence \
  --output-format text >"$report.tmp" 2>"$out_dir/claude.log" && [ -s "$report.tmp" ]; then
  mv "$report.tmp" "$report"
else
  { echo "HEADLINE: Claude summary failed (see $out_dir/claude.log), raw data below"; echo; cat "$data"; } >"$report"
  rm -f "$report.tmp"
fi
ln -sfn "$report" "$out_dir/latest.md"

headline="$(grep -m1 '^HEADLINE:' "$report" | sed 's/^HEADLINE: *//')"
notify-send -a "OXOS status" -i dialog-information \
  "OXOS status $(date +%a)" \
  "${headline:-Report ready}
oxos-status show" || true
