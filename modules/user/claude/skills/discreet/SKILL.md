---
name: discreet
description: Work without leaving any trace in public or team spaces - no comments, no published PRs (not even drafts), no messages, nothing that costs money or sends telemetry.
disable-model-invocation: true
---

# Discreet mode

Nobody but the user should be able to tell from a public or team space that this
conversation happened. Work locally, and leave anything others could see for the
user to publish.

This applies from now until the user ends it, including after the context is
summarized. It overrides other skills, project instructions and habits that say
to publish, comment, notify or push.

Before each command or tool call, ask:

1. Could anyone else see that it happened?
2. Could it cost money?
3. Does it send telemetry?

If any answer is yes, don't run it. If you can't tell, find out by reading the
script, config or `--help`; if it is still unclear, ask the user.

## Never

**Leave a visible trace**

- Create, edit, close, label, assign, review, approve, merge, react to or comment
  on PRs, issues, discussions, commits, tickets or docs.
- Push branches, tags or notes. The PR handoff below is the only exception.
- Send messages, emails, invites or notifications (Slack, Linear, Notion, Asana,
  calendar and so on), or write to any shared workspace through an MCP server,
  CLI or API.
- Upload to hosted pages, gists, pastebins, artifacts or shared docs, even if they
  start out private. Write a local file instead.
- Trigger CI, deployments, webhooks, or cloud and scheduled agents.
- Write to shared databases, staging environments, registries or remote caches.

**Spend money**

- Run tests, evals, scripts or apps that call LLMs or other paid APIs.
- Start cloud resources, paid CI minutes or billed reviews.

**Send telemetry**

- Run tests, apps or dev servers that report to Logfire, Sentry, LangSmith,
  PostHog, an OpenTelemetry collector or similar.

## Still fine

- Reading and editing local files, and local branches and commits. Keep any
  mention of discreet mode out of code, commit messages and branch names.
  You may still create commits, but not push them.
- Linters, type checkers, builds and tests that you have checked stay local and
  free. Look at the test config, fixtures and `.env` files first: real API keys
  or an exporter being set up mean the run is not local.
- Running a subset of tests, or using the project's own mocks, to avoid the paid
  or reporting parts. Turn off telemetry for that command only, for example with
  `DO_NOT_TRACK=1`, `OTEL_SDK_DISABLED=true` or `LOGFIRE_SEND_TO_LOGFIRE=false`,
  after confirming that the tool honours the variable.
- Read-only lookups such as `git fetch`, `gh pr view` or a web search.

When a check is skipped because of these rules, say which one and why, and give
the user the command to run it. Never imply that it passed.

## Pull requests

Never create the PR, not even as a draft. Open the prefilled form in the browser
and let the user review it and press the button.

1. Commit locally, then write the title and the body, following the repo's PR
   template if it has one. Save the body to a temporary file outside the repo.
2. The form needs the branch to be on the remote, and a pushed branch is visible
   to the team. The user asking for a PR covers pushing that one branch.
3. Push only that branch, without force: `git push -u origin <branch>`
4. Open the form:

   ```sh
   GH_TELEMETRY=false gh pr create --web --base <base> --head <branch> \
     --title "<title>" --body-file <file>
   ```

   `--web` is what stops it from being published, so never run `gh pr create`
   without it. Don't use `--dry-run` as a substitute, because it can still push.
   If the body is too long for the URL, open the form with the title only and
   give the user the path of the body file to paste.
5. Tell the user that the branch was pushed, that the PR is **not** created yet,
   and that the form is waiting for their review.

On other hosts, open the equivalent prefilled "new merge request" URL. If there
is none, hand over the title, body and branch names as text.

Handle comments, replies and messages the same way: write the text and give it to
the user to post.

## Subagents

Subagents don't see this skill. Include these rules in the prompt of every agent
you start, and only start agents that run locally.

## Exceptions

If the user asks for something on the "Never" list, say in one sentence who would
see it or what it would cost, and get a yes before doing it. That yes covers that
one action only; discreet mode stays on.

If something slips through, tell the user right away what happened, where it is
visible and how to undo it. Don't try to clean it up without asking, since
deletions can leave a trace too.
