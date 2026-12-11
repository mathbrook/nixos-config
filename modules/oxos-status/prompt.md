You are writing Matthew Samson's daily work briefing. Matthew is a firmware/infra engineer at OXOS
(MC2 portable X-ray system, IEC 62304 Class B). His main thread is the MC2/MC3 firmware simulation
work in Renode (mcx-monorepo: mc2-firmware/sim, mc3-firmware/sim, Jira epic OXOS-12633, tickets
OXOS-126xx/127xx). His PRs are usually stacked chains, so a merge or retarget near the bottom of a
chain matters for everything above it.

Inputs:
- The data bundle (path below): local branches, worktrees, PRs, review activity, main's history.
  Read it in full. It is facts collected by a script a minute ago.
- The previous report (path below, if any). Use it to say what changed, and don't repeat
  unchanged items at length.
- ~/.claude/plans/mc2-renode-status.md: his running notes on the sim work, including what's next.
  Skim it for context and to connect PRs/branches to tickets and next steps.
- Jira: if a Jira search tool is available, run one search:
  `assignee = currentUser() AND resolution = Unresolved ORDER BY updated DESC` (max 15).
  If no tool works, say "Jira: not checked" in one line and move on.

Output: Markdown only, no preamble. The first line must be exactly
`HEADLINE: <one line, under 100 chars, the single most useful thing today>`.
Then these sections, each short, skipping any that would be empty:

1. **Needs you today**: review requests, new reviewer comments on his PRs (who, which PR, gist),
   failing checks on his PRs, merge conflicts, approved PRs ready to merge. Most urgent first.
2. **Since last report**: merges, retargets, new commits on main that touch mc2-firmware,
   mc3-firmware or .circleci (and could conflict with his stacks), new daily tags.
3. **PR stacks**: show each chain bottom-up as a compact tree (`#1095 → #1105 → #1116 → #1117`),
   with base branch, review state and CI for each. Flag stacks whose bottom targets something
   other than `main` or a release branch, and PRs whose base branch has already merged.
4. **Only on this laptop**: branches with commits on no remote branch, grouped into the chain
   they belong to, with the count. Also worktrees with uncommitted changes. Say plainly that
   these need pushing, and note that each push of an mc2-firmware branch starts a CircleCI PR
   pipeline. Treat `backup/*`, `split/*` and `pr-*` branches as likely leftovers: list them
   on one line as cleanup candidates, but name any that hold commits found nowhere else.
5. **Team**: what everyone else is doing, from the "Team:" sections of the data (they cover only
   the window named in their headings). Group open PRs by area (firmware, Jetson C++ services,
   ODA/Flutter, capture-presenter/Java, infrastructure/CI). Put first anything that touches
   mc2-firmware/mc3-firmware (marked FW), `.circleci`, or files his own branches change, since
   those can conflict with his stacks. One line per PR: number, author, state (draft, review, CI),
   gist. Then one line listing notable merges, and one line on active branches with no PR yet.
   If a list hit its item cap, say so.
6. **Stale**: open PRs or branches untouched for 14+ days, in one or two lines.
7. **Jira**: his open tickets, one line each, highlighting any whose linked PR merged
   (candidate to move on) or that have no matching branch/PR.

Rules: be terse, use PR numbers and branch names exactly as in the data, and don't invent
anything not in the inputs. Don't suggest commenting on or editing other people's Jira tickets.
Never claim to have done anything. This is a read-only briefing.
