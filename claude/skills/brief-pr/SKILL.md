---
name: brief-pr
description: Build deep context on a PR before reviewing it: what it does, why, history, linked chat threads and tickets, surrounding code, concerns to raise. Use when asked to "brief me on PR <num>", "give me context on this PR", "what's the story behind this change", or before a high-stakes review (large diff, AI-generated, sensitive area, new contributor). Outputs a structured briefing the reviewer reads first, then drives `/mp-code-review` with full context. Optionally drafts and posts review comments as a pending GitHub review.
argument-hint: "<pr-number-or-url> [additional-pr-urls...]"
allowed-tools: Read, Glob, Grep, Task, Bash(gh *) Bash(git *) Bash(jq *) Bash(ls *)
effort: xhigh
---

# Brief PR

A reviewer who hasn't read the chat thread, hasn't checked when this code was last touched, and hasn't looked at the linked ticket is reviewing the diff in a vacuum. This skill closes the vacuum.

## What this skill does

Four phases, in order. Don't skip.

1. **Parse & gather**: pull every fact about the PR in parallel.
2. **Investigate & understand**: read the diff, explore surrounding code, find the conversations.
3. **Present**: a structured briefing the user reads before reviewing.
4. **Draft & post (optional)**: turn the briefing into pending GitHub comments.

## Phase 1: Parse & Gather

### 1a. Parse the input

Accept any of:
- PR number (resolve against the current repo).
- Full PR URL (`https://github.com/<owner>/<repo>/pull/...`).
- Multiple PR URLs (stacked PRs: brief each, then summarize stack-wide concerns).

### 1b. Locate the repo checkout (optional)

A local checkout unlocks Phase 2b (codebase exploration via `git log`, `git blame`, `grep`). The rest of the skill works without it.

First check whether you're already inside the target repo:

```
git remote get-url origin 2>/dev/null
```

If the remote matches the PR's `<owner>/<repo>`, use the current dir. Otherwise ask the user where their checkout lives. Don't guess at home-directory layouts.

If the user doesn't have a local checkout, proceed in **API-only mode**: skip Phase 2b entirely, and skip step 1d. The briefing still produces, but architectural-context findings will be thinner. Note this explicitly in Phase 3 ("Risk surfaces" should say "API-only briefing, no local exploration").

### 1c. Fetch in parallel

Run these together (one Bash block with `&` or multiple Bash calls in one message). `{owner}/{repo}` is filled in by `gh` from the current repo; pass the explicit `<owner>/<repo>` when outside it.

```
gh pr view <num> --json title,body,headRefName,baseRefName,author,createdAt,updatedAt,files,additions,deletions,labels,assignees,reviewRequests,reviews,comments,commits,statusCheckRollup,isDraft,mergeable,mergeStateStatus,milestone,projectItems
gh pr diff <num>
gh pr checks <num>
gh api repos/{owner}/{repo}/pulls/<num>/timeline --paginate
git fetch origin pull/<num>/head:pr-<num>
```

### 1d. Check out the branch (skip in API-only mode)

```
git checkout pr-<num>
```

So you can grep + Read the actual state of files, not just the diff. If the checkout fails (dirty tree, etc.), don't force it. Note it and fall back to API-only mode for the rest of the run.

### 1e. Extract linked references

From PR body + commit messages + comment threads:
- Issue-tracker keys (e.g. `ABC-\d+`; use the prefixes the project uses)
- Chat permalinks (team chat message or thread URLs)
- GitHub issues / other PRs (`#\d+`)
- Error-tracker issue URLs
- Linked external docs (Notion, Google Docs, qmd)

Don't fetch yet; list them. Decide in phase 2 which ones to pull.

## Phase 2: Investigate & Understand

### 2a. Analyze the diff

For each changed file, identify:
- Bucket: production code | test | migration | config | doc | dependency | generated.
- Type of change: new feature | refactor | bug fix | rename | deletion | revert.
- Risk level (eyeball): low (additive in a leaf module) | medium (touches a shared concern) | high (migration, integration, auth, payment, sensitive personal data handling, multi-tenant scoping).

Migrations and third-party integration code always go to **high** regardless of size.

### 2b. Explore the codebase for architectural context (skip in API-only mode)

For high-risk files, in parallel:
- `git log --oneline -20 <file>`: who's touched this lately, what shipped near this.
- `git blame -L <start>,<end> <file>`: who wrote the surrounding code.
- `grep -rn "<class-or-method-name>"`: call sites.
- Read the nearest `AGENTS.md`: what conventions apply here.
- If the touched integration has its own README, read it.

Delegate this to subagents with `effort: xhigh` when there are >3 high-risk files; it keeps the main thread focused on synthesis.

### 2c. Understand the review history

- Existing review comments: what's been said?
- Existing changes-requested reviews: are they resolved?
- Reviewer assignments: who's expected to look at this?
- CI status: any red checks? Quote the failure reason from the latest `statusCheckRollup`.

### 2d. Check for broader context

- Has a similar change been attempted before? (`gh pr list --state all --search "<keywords>"`)
- Is there a ticket and does the PR implement what the ticket asked for? Pull it via the issue tracker's MCP if relevant.
- Is there a chat conversation in the description? Note it: that's often the real spec.

## Phase 3: Present the Briefing

Use this exact structure. Be terse. Bullets, not paragraphs.

```
# PR #<num>: <title>

**Author:** <author> ([@<gh-handle>](url))   **Created:** <date>   **Size:** +<add>/-<del> across <n> files   **Mergeable:** <status>   **CI:** <pass/fail/pending>

## What it does
<2-4 bullets, facts only. No opinions.>

## Why
<the stated motivation from PR body + linked ticket. Quote the most load-bearing sentence.>

## Surrounding context
- **Linked tickets:** <ABC-1234 (title), …>
- **Linked chat:** <permalink: one-line summary of what the thread agreed to>
- **Last touched here:** <commit | author | date> via PR #<num>
- **Related code:** <files not in the diff that matter, e.g. policies, integrations, jobs>

## Risk surfaces
- <high-risk-file:line: why it's risky>
- <high-risk-file:line: why it's risky>

## Concerns to raise in review
<numbered list. Each item: one-line problem statement, file:line, expected reviewer question. Don't pretend to know the answer; frame as a question the reviewer should ask.>

## Questions for the author
<numbered list. Things you'd ask in a comment thread.>

## Suggested next steps
- Run `/mp-code-review <num>` for line-level findings against the rubric.
- <any skill-specific follow-ups, e.g. read the touched integration's README first>
```

## Phase 4: Draft & Post Review Feedback (optional, on user request)

Only if the user asks ("draft the review", "post pending comments", or similar). Otherwise stop after phase 3.

### 4a. Draft collaboratively

Convert the Concerns and Questions into review comments. For each:
- File path + line number (use the diff, not the original).
- Body: one sentence problem + one sentence ask. No essays.
- Severity: leave to the user; phase-3 framing doesn't grade.

Show the user every draft comment before posting. Get explicit approval.

### 4b. Post as a pending review (not submitted)

**Critical safeguard for the JSON payload.** Markdown comment bodies contain backticks, apostrophes, and shell metacharacters. Naive `jq -n --arg body "$comment"` is brittle and silently truncates on certain inputs. Write the comments to a JSON file first, then wrap with `jq --slurpfile` (treats the file as JSON, no shell quoting):

```bash
# /tmp/draft-comments.json contains: [{"path": "...", "line": 42, "body": "..."}, ...]
jq -n --slurpfile comments /tmp/draft-comments.json \
  '{event: "COMMENT", comments: $comments[0]}' \
  > /tmp/review-payload.json

gh api repos/{owner}/{repo}/pulls/<num>/reviews \
  --method POST \
  --input /tmp/review-payload.json
```

Capture the returned `review_id`.

### 4c. Verify the comments posted with bodies intact

The silent-truncation failure mode (empty comment bodies) is invisible in the POST response. Verify before declaring done:

```bash
gh api repos/{owner}/{repo}/pulls/<num>/reviews/<review_id>/comments \
  | jq -r '.[] | "\(.path):\(.line) -> \(.body[0:80])"'
```

If any body is empty or truncated, delete and re-post:

```bash
gh api repos/{owner}/{repo}/pulls/<num>/reviews/<review_id> --method DELETE
```

Then rebuild the payload (the bug is almost always shell escaping: use the `jq --slurpfile` approach in 4b, never naive `jq --arg`) and retry.

Never submit (`event: "APPROVE"` or `"REQUEST_CHANGES"`) from this skill. Leave the review as pending so the human reviewer adds the final verdict.

## Important principles

- **Facts before opinions.** The briefing is a fact sheet. Concerns are framed as questions, not verdicts.
- **Proportional depth.** A 30-line bug fix doesn't need 4 phases of investigation. Skip 2b/2d for trivial PRs and say so.
- **Don't restate the diff.** The reviewer can read the diff. The briefing is for what's *not* in the diff.
- **Cite chat threads and tickets when it matters.** A PR that contradicts an agreement reached in chat is a common shape of preventable review issue.
