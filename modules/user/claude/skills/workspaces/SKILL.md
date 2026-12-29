---
name: workspaces
description: Summarize the user's open tmux sessions and jj workspaces by project, showing which features are merged, have an open PR, or still have pending work. Use when the user asks what they are working on, what is still open, or which workspaces or sessions can be closed.
---

# Workspace summary

## Restrictions

First read `~/.claude/skills/discreet/SKILL.md` and follow it until the summary is
delivered, or for longer if the user turned discreet mode on themselves. Read it
as a file, since only the user can start that skill. If it is missing, say so and
leave no trace anyone else could see, spend no money and send no telemetry.

This task is also read-only on this machine. Don't fetch, commit, edit files,
close sessions or remove workspaces.

## Collect

```sh
python3 ~/.claude/skills/workspaces/collect.py
```

It prints JSON and takes a few seconds. It already leaves out the notes and
dotfiles sessions, matches sessions to directories and looks up the PRs.

`status` of each workspace:

| Status | Meaning |
|---|---|
| `pending` | Has edits or commits that are in no PR. It can still have a PR: check `prs` |
| `open` | Everything is in a PR that is still open |
| `merged` | Everything is in a merged PR |
| `closed` | Its PR was closed without merging |
| `clean` | No changes compared to trunk |
| `unknown` | The lookup failed: see `error` or `pr_error`. Never report this as "no PR" |

Worth knowing when reading it:

- PRs are squash-merged, so `commits_not_on_trunk` stays above zero after a merge.
  Trust `status`, not that count.
- `unrecorded_edits` are changes on disk that jj has not snapshotted yet, so
  `jj log` and jjui may not show them.
- `same_title_in_merged_pr` on a pending commit usually means it was rebased after
  the merge. Say it is probably merged, not that it certainly is.
- `directory` is set when a workspace is still registered in jj but its folder is
  gone or was reused by another repo.
- `mine: false` marks a PR by someone else. Name the author.
- A `baseRefName` other than the main branch means the PR goes into another
  feature, so merging it did not ship it to main.
- `tmux[].claude` titles show what a session is being used for. A title can be
  about something unrelated to the workspace; `other_directories` helps spot that.

If a pending workspace is unclear from its commit titles and file names, look at
the changes with `git -C <root> diff --stat`. Add `--ignore-working-copy` to any jj
command, because without it jj records a snapshot.

## Report

Start with one or two sentences: which projects are active, judging by the most
recently used sessions, and what needs attention first.

Then one section per project, named after its main clone, most recently active
first. Within a project, group the workspaces in this order and skip empty groups:

1. **Pending work**: what is unfinished, and whether it is unpushed, has no PR, or
   goes beyond an existing PR
2. **PR open**: draft or not, review state, failing checks, conflicts
3. **Merged**: nothing left to do
4. **Other**: `closed`, `clean` and `unknown`

Give each workspace one line: the feature in a few plain words, the directory
name, its tmux session or "no session", the PR as a link, and what is left. Treat
the main clone like the others but label it "main clone", and leave it out when it
is clean and has no session.

When the same feature has workspaces in several projects, such as a backend and an
agents half, say so and compare how far along each one is.

End with **Can be closed**: merged and clean workspaces and their sessions, plus
workspaces whose `directory` is gone or reused. Never list one with pending work,
an unknown status or a main clone's directory. Only suggest it, and offer to do the
cleanup.

Mention anything in `errors`, and list `sessions_without_a_repo` if there are any.
